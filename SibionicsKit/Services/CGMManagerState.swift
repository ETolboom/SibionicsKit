import Foundation

public struct CGMManagerState: RawRepresentable, Equatable {
    public typealias RawValue = [String: Any]

    public var sensors = SibionicsSensorStore()

    /// The account id string. The *encoded* 12 bytes are derived from it on
    /// demand; this is the only place the raw value is kept, and it is
    /// duplicated to the Keychain (see `SibionicsKeychain`).
    public var accountID: String?

    public var latestReadingTimestamp: Date?
    /// Newest record index actually ingested. Backfill watermark and the
    /// duplicate guard both key off it.
    public var lastIngestedSequence: UInt16?
    public var latestSample: GlucoseSample?
    public var recentSamples: [GlucoseSample] = []
    public static let recentSamplesPersistenceCap = 12
    /// Indices of the readings handed to Trio, newest last, for a day. A
    /// GS1-ECO2's backfill can resend readings older than the 12 kept in
    /// `recentSamples`; on 2026-12-03 11:37 four were forwarded twice that way.
    public var forwardedSequences: [UInt16] = []
    public static let forwardedSequencesCap = 288

    /// The transmitter whose battery last held low for an hour
    /// (`SibionicsTransmitterBattery.sustained`). Kept across launches, since
    /// the battery reads are not, and tied to the transmitter, so a new one
    /// does not inherit the warning. Cleared by confirmed reads at or
    /// above `SibionicsAlertEvaluator.batteryRecoveredAt` (a battery swap keeps the
    /// transmitter's identifier, so only the level can show it).
    public var lowBatteryTransmitter: UUID?

    /// The alerts currently issued to the host (`SibionicsCGMManager.raisedAlerts`).
    public var raisedAlerts: Set<SibionicsAlert> = []

    public var sensorFault: SibionicsSensorFault.Kind?
    /// GS1 Eco: the latest records at 0.1 mmol/L. Kept across launches, so a
    /// relaunch does not start the count again.
    public var emptySensorRun = SibionicsEmptySensorRun()
    /// The sensor refused the account id. Kept across restarts so the app does
    /// not quietly log in with an older session; cleared when the id changes
    /// or a pairing succeeds.
    public var accountRefused = false
    public var sensorNeedsReplacement: Bool { sensorFault != nil }
    /// GS1 Eco: the transmitter said no session runs (`F0 02` = `ff`, reported
    /// as `NotRunning`). Nothing is recorded until "Start New Sensor" starts
    /// one (`GS1-ECO2-protocol.md` §13). Cleared by any reading.
    public var noSession = false

    /// Warmup and wear. Assumed defaults until confirmed on hardware; the user
    /// can override them in Settings, and they only ever gate *forwarding*.
    public var warmup: TimeInterval = SibionicsDeviceInfo.defaultWarmup
    public var activeDuration: TimeInterval = SibionicsDeviceInfo.defaultActiveDuration

    /// Which registration-key constant goes into the auth frame. A per-*app*
    /// identity, not per-sensor; exposed because a sensor activated by a
    /// different Sibionics app build may expect a different one.
    public var registrationKey: Data = SibionicsRegistrationKey.default

    /// Which product line the manager is set up for. Chosen at the start of
    /// onboarding and kept for the life of the pairing.
    public var generation: SibionicsSensorGeneration = .gs3

    public var mac: String? { sensors.active?.deviceInfo.mac }
    public var peripheralID: UUID? { sensors.active?.peripheralID }
    public var activatedAt: Date? { sensors.active?.activatedAt }
    /// The key the active sensor was paired with, if any.
    public var activeRegistrationKey: Data { sensors.active?.registrationKey ?? registrationKey }

    public mutating func resetSensorSession() {
        latestReadingTimestamp = nil
        lastIngestedSequence = nil
        latestSample = nil
        recentSamples = []
        forwardedSequences = []
        sensorFault = nil
        emptySensorRun = SibionicsEmptySensorRun()
    }

    /// Notes a reading as handed to Trio.
    public mutating func noteForwarded(_ sequence: UInt16) {
        guard !forwardedSequences.contains(sequence) else { return }
        forwardedSequences.append(sequence)
        if forwardedSequences.count > Self.forwardedSequencesCap {
            forwardedSequences.removeFirst(forwardedSequences.count - Self.forwardedSequencesCap)
        }
    }

    public init() {}

    public init?(rawValue: RawValue) {
        if let sensorsRaw = rawValue["sensors"] as? [String: Any],
           let sensors = SibionicsSensorStore(rawValue: sensorsRaw)
        {
            self.sensors = sensors
        }
        accountID = rawValue["accountID"] as? String
        latestReadingTimestamp = rawValue["latestReadingTimestamp"] as? Date
        lastIngestedSequence = (rawValue["lastIngestedSequence"] as? Int).map { UInt16(clamping: $0) }
        if let latestRaw = rawValue["latestSample"] as? [String: Any] {
            latestSample = GlucoseSample(rawValue: latestRaw)
        }
        if let recentRaw = rawValue["recentSamples"] as? [[String: Any]] {
            recentSamples = recentRaw.compactMap(GlucoseSample.init(rawValue:))
        }
        if let forwarded = rawValue["forwardedSequences"] as? [Int] {
            forwardedSequences = forwarded.map { UInt16(clamping: $0) }
        }
        lowBatteryTransmitter = (rawValue["lowBatteryTransmitter"] as? String).flatMap(UUID.init(uuidString:))
        raisedAlerts = Set((rawValue["raisedAlerts"] as? [String] ?? []).compactMap(SibionicsAlert.init(rawValue:)))
        switch rawValue["sensorFault"] as? String {
        case "implausible": sensorFault = .signalImplausible
        case "sensorReported": sensorFault = .sensorReported
        default: break
        }
        if let empty = rawValue["emptySensorRun"] as? [Int] {
            emptySensorRun = SibionicsEmptySensorRun(sequences: empty.map { UInt16(clamping: $0) })
        }
        accountRefused = rawValue["accountRefused"] as? Bool ?? false
        noSession = rawValue["noSession"] as? Bool ?? false
        warmup = rawValue["warmup"] as? Double ?? SibionicsDeviceInfo.defaultWarmup
        activeDuration = rawValue["activeDuration"] as? Double ?? SibionicsDeviceInfo.defaultActiveDuration
        if let key = rawValue["registrationKey"] as? Data, key.count == 16 {
            registrationKey = key
        }
        generation = (rawValue["generation"] as? String).flatMap(SibionicsSensorGeneration.init(rawValue:)) ?? .gs3
    }

    public var rawValue: RawValue {
        var raw: RawValue = [
            "sensors": sensors.rawValue,
            "warmup": warmup,
            "activeDuration": activeDuration,
            "registrationKey": registrationKey,
            "generation": generation.rawValue
        ]
        // The raw account id is deliberately *not* written here; the Keychain
        // copy is authoritative and `rawState` is world-readable to the host.
        raw["latestReadingTimestamp"] = latestReadingTimestamp
        raw["lastIngestedSequence"] = lastIngestedSequence.map { Int($0) }
        raw["latestSample"] = latestSample?.rawValue
        if !recentSamples.isEmpty {
            raw["recentSamples"] = recentSamples.prefix(Self.recentSamplesPersistenceCap).map(\.rawValue)
        }
        if !forwardedSequences.isEmpty {
            raw["forwardedSequences"] = forwardedSequences.map { Int($0) }
        }
        raw["lowBatteryTransmitter"] = lowBatteryTransmitter?.uuidString
        if !raisedAlerts.isEmpty {
            raw["raisedAlerts"] = raisedAlerts.map(\.rawValue).sorted()
        }
        switch sensorFault {
        case .signalImplausible: raw["sensorFault"] = "implausible"
        case .sensorReported: raw["sensorFault"] = "sensorReported"
        case nil: break
        }
        if !emptySensorRun.sequences.isEmpty {
            raw["emptySensorRun"] = emptySensorRun.sequences.map { Int($0) }
        }
        if accountRefused { raw["accountRefused"] = true }
        if noSession { raw["noSession"] = true }
        return raw
    }

    public var debugDescription: String {
        [
            "* mac: \(SibionicsRedact.mac(mac))",
            "* peripheralID: \(peripheralID?.uuidString ?? "nil")",
            "* activatedAt: \(activatedAt.map { "\($0)" } ?? "nil")",
            "* lastIngestedSequence: \(lastIngestedSequence.map(String.init) ?? "nil")",
            "* latestReadingTimestamp: \(latestReadingTimestamp.map { "\($0)" } ?? "nil")",
            "* sensorFault: \(sensorFault.map { "\($0)" } ?? "nil")"
        ].joined(separator: "\n")
    }
}
