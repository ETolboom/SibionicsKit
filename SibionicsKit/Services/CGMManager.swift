import Foundation
import HealthKit
@preconcurrency import LoopKit

public final class SibionicsCGMManager: CGMManager, @unchecked Sendable {
    public static let pluginIdentifier = "SibionicsCGMManager"
    public static let localizedTitle = "Sibionics"
    public static let healthKitStorageDelay: TimeInterval = 0

    public var localizedTitle: String { Self.localizedTitle }
    public var pluginIdentifier: String { Self.pluginIdentifier }
    public func markAsDepedency(_: Bool) {}

    public weak var cgmManagerDelegate: CGMManagerDelegate?
    public var delegateQueue: DispatchQueue!

    /// Written on the main actor, read from anywhere: the host reads `rawState`
    /// on its own queue after `cgmManagerDidUpdateState`, and the status and
    /// display getters are read off the main thread too. Unguarded, a read that
    /// copied the struct while the main actor replaced it freed its storage
    /// twice: the 2026-12-07 08:36 crash in `setState` (`swift_deallocClassInstance`
    /// under `assignWithCopy for CGMManagerState`), which lost ordinal 8512
    /// (`GS1-ECO2-protocol.md` §12).
    public internal(set) var state: CGMManagerState {
        get {
            stateLock.lock()
            defer { stateLock.unlock() }
            return _state
        }
        set {
            stateLock.lock()
            // The old value is released after the unlock, not under the lock.
            let old = _state
            _state = newValue
            stateLock.unlock()
            withExtendedLifetime(old) {}
        }
    }

    private var _state: CGMManagerState
    private let stateLock = NSLock()
    public var rawState: SibionicsCGMManager.RawStateValue { state.rawValue }

    /// The account id, mirrored from the Keychain on init.
    public internal(set) var accountID: String? {
        didSet { notifyStateObservers() }
    }

    /// The Rust engine's host, and the adapter's bookkeeping
    /// (`CGMManager+Engine`).
    var engine: SibionicsRustHost?
    var pendingCommands: [UInt32: CheckedContinuation<FfiOutcome, Error>] = [:]
    var engineDeviceInfo: FfiDeviceInfo?
    /// When the sensor was started, as far as the engine has said so. A GS1-ECO2
    /// reports it only through its sensor state (warm-up end, expiry), never in
    /// its device info.
    var engineActivation: Date?
    /// A new sensor on the same GS1-ECO2 transmitter is being taken over.
    var startingNewSession = false

    /// The GS1 Eco transmitter's battery, percent, and when it was last read.
    public internal(set) var transmitterBatteryPercent: Int? { didSet { notifyStateObservers() } }
    /// High or Low, as the settings row shows it: Low once the level has held
    /// low for an hour, and until confirmed reads at or above `batteryRecoveredAt`
    /// (`CGMManagerState.lowBatteryTransmitter`). `nil` before the first read.
    public var transmitterBatteryLevel: SibionicsTransmitterBattery? {
        if transmitterBatteryLow { return .low }
        return batteryReads.isEmpty ? nil : .high
    }

    /// The paired transmitter's battery is low: the settings warning and the
    /// home screen's "Transmitter Low". Survives a relaunch, unlike the reads.
    public var transmitterBatteryLow: Bool {
        guard state.generation == .eco2, let low = state.lowBatteryTransmitter else { return false }
        return low == state.peripheralID
    }
    var batteryReadAt: Date?
    /// The last two hours of battery reads, for the alert's sustained level
    /// (`SibionicsTransmitterBattery.sustained`). In memory only.
    var batteryReads: [(at: Date, percent: Int)] = []
    var engineConnected = false { didSet { notifyStateObservers() } }

    /// A link to the sensor is up. Read by the UI for the status row.
    public var hasLiveLink: Bool { engineConnected }

    internal let logger = SibionicsLogger(category: "CgmManager")

    public internal(set) var connectedAt: Date? { didSet { notifyStateObservers() } }
    var reconnectAttempt: Task<Void, Never>?
    /// The re-pair after an account id change. While it runs, the reconnect
    /// loop stays out: its `Status` would log in with the old session and hide
    /// a refusal of the new id.
    var credentialPairings = 0
    /// Counts link losses, so a session change can wait for the drop that
    /// makes a `0x10` take effect.
    var linkDrops = 0
    /// GS1 Eco history records older than `historyHorizon` dropped since launch.
    var olderHistorySkipped = 0
    /// For the signal-loss grace after launch (`SibionicsAlertEvaluator.launchGrace`).
    let launchedAt = Date()
    private(set) var isDeleted = false

    /// Alert bookkeeping for `CGMManager+Alerts`: which alerts are up. Kept in
    /// the persisted state, so a relaunch does not issue them again. In memory
    /// only, every launch of an expired GS3 raised "Sensor expired" anew
    /// (OPEN-ITEMS). Written straight to `state`, not through `setState`, which
    /// evaluates alerts itself; the host is told to save it.
    var raisedAlerts: Set<SibionicsAlert> {
        get { state.raisedAlerts }
        set {
            guard newValue != state.raisedAlerts else { return }
            state.raisedAlerts = newValue
            delegateQueue?.async { [weak self] in
                guard let self else { return }
                self.cgmManagerDelegate?.cgmManagerDidUpdateState(self)
            }
        }
    }
    var alertTicker: Task<Void, Never>?

    var pendingBackfillFrom: UInt16?
    var pendingBackfillSamples: [NewGlucoseSample] = []

    public var latestSample: GlucoseSample? { state.latestSample }

    public private(set) var recentSamples: [GlucoseSample] {
        get {
            recentSamplesLock.lock()
            defer { recentSamplesLock.unlock() }
            return _recentSamples
        }
        set {
            recentSamplesLock.lock()
            _recentSamples = newValue
            recentSamplesLock.unlock()
        }
    }

    private var _recentSamples: [GlucoseSample] = []
    private let recentSamplesLock = NSLock()
    private static let recentSamplesCap = 100

    let stateObservers = SibionicsWeakObserverSet<SibionicsStateObserver>()

    public internal(set) var statusDetail: String? { didSet { notifyStateObservers() } }
    public func updateStatusDetail(_ text: String?) {
        if Thread.isMainThread { statusDetail = text }
        else { DispatchQueue.main.async { [weak self] in self?.statusDetail = text } }
    }

    public internal(set) var isReconnecting = false { didSet { notifyStateObservers() } }

    // MARK: - DeviceManager / CGMManager surface

    public let isOnboarded = true
    public var appURL: URL? { nil }
    public var providesBLEHeartbeat: Bool { true }
    public var shouldSyncToRemoteService: Bool { true }
    public var managedDataInterval: TimeInterval? { nil }

    public var inSignalLoss: Bool {
        guard state.mac != nil else { return false }
        return !hasLiveLink
    }

    public var isInoperable: Bool { state.sensorNeedsReplacement }

    /// Why the app cannot talk to the sensor, in full, for the settings screen;
    /// the home screen shows only "Communication Error". `nil` when nothing is
    /// known to be wrong (an out-of-range sensor is signal loss, not this).
    public var communicationError: String? {
        guard state.mac != nil, state.accountRefused else { return nil }
        return String(describing: PairingError.accountRefused)
    }

    public var inSensorWarmup: Bool {
        if case .warmup = sensorLifecycle { return true }
        return false
    }

    public var sensorExpirationDate: Date? {
        guard let activatedAt = state.activatedAt else { return nil }
        return activatedAt.addingTimeInterval(state.activeDuration)
    }

    /// End of the warmup window, for the home screen's "warming up until" row.
    public var sensorWarmupEndDate: Date? {
        guard let activatedAt = state.activatedAt else { return nil }
        return activatedAt.addingTimeInterval(state.warmup)
    }

    public var sensorAge: TimeInterval? {
        SibionicsSensorLifecycle.age(activatedAt: state.activatedAt, sensorAge: nil)
    }

    public var sensorLifecycle: SibionicsSensorLifecycle {
        SibionicsSensorLifecycle.compute(
            // A GS1 Eco transmitter with no session has no sensor to speak of.
            sensorPaired: state.mac != nil && !state.noSession,
            activatedAt: state.activatedAt,
            latestReadingAt: state.latestReadingTimestamp,
            hasLiveMonitor: hasLiveLink,
            reportedFault: state.sensorFault,
            activeDuration: state.activeDuration,
            warmupDuration: state.warmup
        )
    }

    public var glucoseDisplay: GlucoseDisplayable? {
        guard let sample = state.latestSample else { return nil }
        guard abs(Date().timeIntervalSince(sample.date)) <= SibionicsSensorLifecycle.signalLostThreshold else {
            return nil
        }
        return SibionicsGlucoseDisplay(sample: sample)
    }

    public var cgmManagerStatus: CGMManagerStatus {
        CGMManagerStatus(
            hasValidSensorSession: state.mac != nil && !state.sensorNeedsReplacement && !state.noSession,
            inSensorWarmup: inSensorWarmup,
            isInoperable: isInoperable,
            lastCommunicationDate: state.latestReadingTimestamp,
            device: device
        )
    }

    public var device: HKDevice? {
        HKDevice(
            name: state.generation.title,
            manufacturer: "Sibionics",
            model: state.generation == .eco2 ? "GS1 Eco" : "GS3",
            hardwareVersion: nil,
            firmwareVersion: state.sensors.active?.deviceInfo.softwareRevision,
            softwareVersion: nil,
            localIdentifier: state.mac,
            udiDeviceIdentifier: nil
        )
    }

    public var debugDescription: String {
        """
        ## SibionicsCGMManager
        \(state.debugDescription)
        * hasLiveLink: \(hasLiveLink)
        """
    }

    // MARK: - Init

    public convenience init() {
        self.init(initialState: CGMManagerState())
    }

    public required convenience init?(rawState: SibionicsCGMManager.RawStateValue) {
        self.init(initialState: CGMManagerState(rawValue: rawState) ?? CGMManagerState())
    }

    private init(initialState: CGMManagerState) {
        _state = initialState
        recentSamples = initialState.recentSamples
        accountID = initialState.accountID ?? SibionicsKeychain.loadAccountID()
        if state.mac != nil {
            Task { @MainActor in
                // The clock runs from launch, not from the first link: signal
                // loss must still be raised when no link ever comes (out of
                // range, a refused account id), and once the launch grace ends.
                self.startAlertTicker()
                self.scheduleReconnect()
            }
        }
    }

    // MARK: - CGMManager

    public func fetchNewDataIfNeeded(_ completion: @escaping (CGMReadingResult) -> Void) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            // The sensor pushes on its own; there is nothing to poll. A tick
            // while the link is down is a good moment to retry it.
            if !self.hasLiveLink, self.state.mac != nil {
                self.scheduleReconnect()
            }
        }
        completion(.noData)
    }

    public func acknowledgeAlert(alertIdentifier _: Alert.AlertIdentifier) async throws {}
    public func getSoundBaseURL() -> URL? { nil }
    public func getSounds() -> [Alert.Sound] { [] }

    private let statusObservers = WeakSynchronizedSet<CGMManagerStatusObserver>()
    public func addStatusObserver(_ observer: CGMManagerStatusObserver, queue: DispatchQueue) {
        statusObservers.insert(observer, queue: queue)
    }

    public func removeStatusObserver(_ observer: CGMManagerStatusObserver) {
        statusObservers.removeElement(observer)
    }

    private func notifyStatusObservers() {
        let status = cgmManagerStatus
        statusObservers.forEach { $0.cgmManager(self, didUpdate: status) }
    }

    @MainActor public func delete() async {
        isDeleted = true
        cancelReconnect()
        logger.info("cgm delete: releasing BLE link")
        stopAlertTicker()
        dropLink()
        await cgmManagerDelegate?.cgmManagerWantsDeletion(self)
    }

    @MainActor public func discardSensor() {
        cancelReconnect()
        logger.info("discard sensor: releasing BLE link (mac=\(SibionicsRedact.mac(state.mac)))")
        isReconnecting = false
        engineConnected = false
        connectedAt = nil
        // The engine forgets the sensor (and disconnects); the sensor itself
        // keeps running its own wear.
        if let engine {
            _ = try? engine.submit(.unpair)
        }
        stopAlertTicker()
        transmitterBatteryPercent = nil
        batteryReadAt = nil
        batteryReads = []
        recentSamples = []
        pendingBackfillFrom = nil
        pendingBackfillSamples = []

        if let mac = state.mac {
            let event = PersistedCgmEvent(date: Date(), type: .sensorEnd, deviceIdentifier: mac)
            delegateQueue?.async { [weak self] in
                guard let self else { return }
                self.cgmManagerDelegate?.cgmManager(self, hasNew: [event])
            }
        }
        clearState()
    }

    @MainActor private func clearState() {
        var blank = state
        let reason: SibionicsSensorRecord.EndReason
        if state.sensorFault != nil {
            reason = .failed
        } else if let expires = sensorExpirationDate, expires <= Date() {
            reason = .sessionEnded
        } else {
            reason = .ended
        }
        blank.sensors.discardActive(reason: reason)
        blank.resetSensorSession()
        blank.noSession = false
        setState(blank)
    }

    @MainActor func setState(_ newState: CGMManagerState) {
        // The raised alerts belong to the alert reconciler alone; a copy of
        // the state taken before it last ran must not bring back an old set.
        let raised = state.raisedAlerts
        state = newState
        state.raisedAlerts = raised
        // `state` keeps only the newest 12 (`recentSamplesPersistenceCap`), a
        // prefix of the in-memory list of up to 100. Copying them back here on
        // every write cut the list to 12, so only an emptied list (a session
        // reset) is taken from the state; the rest is the list's own.
        if newState.recentSamples.isEmpty { recentSamples = [] }
        delegateQueue?.async { [weak self] in
            guard let self else { return }
            self.cgmManagerDelegate?.cgmManagerDidUpdateState(self)
        }
        notifyStateObservers()
        notifyStatusObservers()
        evaluateAlerts()
    }

    @MainActor func recordSample(_ sample: GlucoseSample) {
        recentSamplesLock.lock()
        // One sample per record: a reconnect asks a few ordinals below the
        // watermark again (`eco2ResumeOverlap`), so a record may come twice.
        _recentSamples.removeAll { $0.sequence == sample.sequence && $0.date == sample.date }
        // Newest-first by the reading's own timestamp: a backfilled record
        // always arrives after the live record that triggered the request.
        let index = _recentSamples.firstIndex { $0.date <= sample.date } ?? _recentSamples.count
        _recentSamples.insert(sample, at: index)
        if _recentSamples.count > Self.recentSamplesCap {
            _recentSamples.removeLast(_recentSamples.count - Self.recentSamplesCap)
        }
        let persisted = Array(_recentSamples.prefix(CGMManagerState.recentSamplesPersistenceCap))
        recentSamplesLock.unlock()
        var updated = state
        updated.recentSamples = persisted
        setState(updated)
    }

    @MainActor func recordForwardingOutcome(forSequence sequence: UInt16, wasForwarded: Bool, skipReason: String?) {
        recentSamplesLock.lock()
        guard let index = _recentSamples.firstIndex(where: { $0.sequence == sequence }) else {
            recentSamplesLock.unlock()
            return
        }
        _recentSamples[index] = _recentSamples[index].withForwardingOutcome(
            wasForwarded: wasForwarded, skipReason: skipReason
        )
        let persisted = Array(_recentSamples.prefix(CGMManagerState.recentSamplesPersistenceCap))
        recentSamplesLock.unlock()
        var updated = state
        updated.recentSamples = persisted
        setState(updated)
    }

    // MARK: - Account

    /// The account id is the only per-user secret in the protocol. It is set
    /// from pairing (or by hand in Settings) and validated by re-encoding it.
    ///
    /// This is the escape hatch for moving a sensor that the official app
    /// activated: the sensor compares this value and nothing else, so entering
    /// the id that app used is all that "moving" it requires. Nothing is written
    /// to the sensor either way — see `reauthenticateAfterCredentialChange`.
    @MainActor public func setAccountID(_ id: String?) throws {
        let trimmed = id?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            SibionicsKeychain.deleteAccountID()
            accountID = nil
            var updated = state
            updated.accountID = nil
            setState(updated)
        } else {
            try SibionicsAccount.validate(trimmed)
            SibionicsKeychain.saveAccountID(trimmed)
            accountID = trimmed
            var updated = state
            updated.accountID = trimmed
            setState(updated)
        }
        reauthenticateAfterCredentialChange()
    }

    /// Credentials changed, so the live link is authenticating with the wrong
    /// ones. Dropping it makes the normal reconnect loop try again; nothing is
    /// written to the sensor by doing so.
    @MainActor func setAccountRefused(_ refused: Bool) {
        guard state.accountRefused != refused else { return }
        var updated = state
        updated.accountRefused = refused
        setState(updated)
    }

    @MainActor func reauthenticateAfterCredentialChange() {
        guard state.mac != nil, let peripheralID = state.peripheralID else { return }
        // The engine authenticates with the account id in its own session, so
        // a new id needs a new `Pair`. It never starts a started sensor, and
        // the known start time skips the question.
        logger.info("credentials changed; pairing again to re-authenticate")
        setAccountRefused(false)
        credentialPairings += 1
        dropLink()
        Task { @MainActor in
            var failure: Error?
            do {
                try await self.pair(
                    peripheralID: peripheralID, expectedSerial: nil,
                    knownActivation: self.state.activatedAt, onStage: { _ in }
                )
            } catch {
                failure = error
            }
            self.credentialPairings -= 1
            guard let failure else { return }
            if case .accountRefused? = failure as? PairingError {
                self.setAccountRefused(true)
                self.startAlertTicker()
                self.logger.info("account id refused; not reconnecting until it changes")
            } else {
                self.scheduleReconnect()
            }
            self.updateStatusDetail(String(describing: failure))
        }
    }
}

// MARK: - Display

struct SibionicsGlucoseDisplay: GlucoseDisplayable {
    let sample: GlucoseSample

    var isStateValid: Bool { !sample.hasBlockingIssue }
    var isLocal: Bool { true }
    var glucoseRangeCategory: GlucoseRangeCategory? { nil }
    var trendType: GlucoseTrend? { Self.mapTrend(sample.trend) }

    static func mapTrend(_ trend: GlucoseSample.Trend) -> GlucoseTrend? {
        switch trend {
        case .notDetermined: return nil
        case .fallingQuickly: return .downDown
        case .falling: return .down
        case .stable: return .flat
        case .rising: return .up
        case .risingQuickly: return .upUp
        }
    }

    var trendRate: LoopQuantity? {
        sample.rateOfChangeMgDLPerMinute.map {
            LoopQuantity(unit: .milligramsPerDeciliterPerMinute, doubleValue: $0)
        }
    }
}

// MARK: - Observers

public protocol SibionicsStateObserver: AnyObject {
    func sibionicsCGMManager(
        _ manager: SibionicsCGMManager,
        didUpdate state: CGMManagerState,
        latestSample: GlucoseSample?
    )
}

public extension SibionicsCGMManager {
    func addStateObserver(_ observer: SibionicsStateObserver) { stateObservers.add(observer) }
    func removeStateObserver(_ observer: SibionicsStateObserver) { stateObservers.remove(observer) }

    internal func notifyStateObservers() {
        let manager = self
        stateObservers.notify { observer in
            observer.sibionicsCGMManager(manager, didUpdate: manager.state, latestSample: manager.latestSample)
        }
    }
}

final class SibionicsWeakObserverSet<Observer> {
    private let lock = NSLock()
    private var observers: [WeakBox] = []
    private struct WeakBox { weak var ref: AnyObject? }

    func add(_ observer: Observer) {
        let ref = observer as AnyObject
        lock.lock()
        observers.removeAll { $0.ref === ref || $0.ref == nil }
        observers.append(WeakBox(ref: ref))
        lock.unlock()
    }

    func remove(_ observer: Observer) {
        let ref = observer as AnyObject
        lock.lock()
        observers.removeAll { $0.ref === ref || $0.ref == nil }
        lock.unlock()
    }

    func notify(_ body: @escaping (Observer) -> Void) {
        lock.lock()
        let snapshot = observers.compactMap { $0.ref as? Observer }
        observers.removeAll { $0.ref == nil }
        lock.unlock()
        DispatchQueue.main.async { for observer in snapshot { body(observer) } }
    }
}
