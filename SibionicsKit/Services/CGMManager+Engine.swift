import Foundation
@preconcurrency import LoopKit

/// The LoopKit adapter around the Rust `cgm-sibionics` engine (OS-AID
/// guideline 13): commands go in through `run`, events come out through
/// `handle`. `SibionicsRustHost` performs the engine's actions.
extension SibionicsCGMManager {
    /// The variant is the registration key the sensor was sold for.
    static func variant(for registrationKey: Data) -> String {
        switch registrationKey {
        case SibionicsRegistrationKey.russian: return "gs3-ru"
        case SibionicsRegistrationKey.sensing: return "gs3-sensing"
        default: return "gs3"
        }
    }

    /// The engine variant for the manager's generation.
    var engineVariant: String {
        state.generation.engineVariant ?? Self.variant(for: state.activeRegistrationKey)
    }

    @MainActor func engineHost() throws -> SibionicsRustHost {
        if let engine { return engine }
        let host = try SibionicsRustHost(
            variant: engineVariant,
            onEvent: { [weak self] event in
                Task { @MainActor in self?.handle(event) }
            },
            onLinkLost: { [weak self] in
                Task { @MainActor in self?.handleLinkLost() }
            }
        )
        engine = host
        return host
    }

    /// Submits a command and waits for its one `Finished` (E5).
    @MainActor func run(_ command: FfiCommand) async throws -> FfiOutcome {
        let host = try engineHost()
        return try await withCheckedThrowingContinuation { continuation in
            do {
                // Events are delivered on the main actor, which is busy here,
                // so the outcome cannot arrive before it is awaited.
                let id = try host.submit(command)
                logger.debug("command \(id): \(Self.describe(command))")
                pendingCommands[id] = continuation
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    /// A command without its credential.
    static func describe(_ command: FfiCommand) -> String {
        switch command {
        case .status: return "status"
        case let .pair(_, credential, serial, known):
            let start = known.map { "\(Date(timeIntervalSince1970: TimeInterval($0) / 1000))" } ?? "unknown"
            return "pair (credential \(credential == nil ? "new" : "given"), serial check \(serial == nil ? "no" : "yes"), "
                + "start \(start))"
        case .unpair: return "unpair"
        case let .readReadings(after): return "read readings after \(after)"
        case .startSensor: return "start sensor (0x07)"
        case .stopSensor: return "stop sensor (0x10)"
        }
    }

    static func describe(_ state: FfiSensorState) -> String {
        func date(_ ms: UInt64) -> Date { Date(timeIntervalSince1970: TimeInterval(ms) / 1000) }
        switch state {
        case let .warmingUp(until): return "warming up until \(date(until))"
        case let .active(expires): return "active, expires \(date(expires))"
        case .expired: return "expired"
        case let .failed(code): return "failed (code \(code))"
        case let .signalLost(since): return "signal lost since \(date(since))"
        case .unknown: return "unknown"
        }
    }

    static func describe(_ outcome: FfiOutcome) -> String {
        switch outcome {
        case .completed: return "done"
        case .unknown:
            return LocalizedString(
                "The sensor may or may not have been started. Pair again to find out; it will not be started twice.",
                comment: "Pairing: unknown outcome"
            )
        case let .refused(refusal): return "refused: \(refusal)"
        case .failed(.keyRejected):
            return LocalizedString(
                "The sensor refused to connect with this account ID. Please check if the account ID matches the one you started the sensor with.",
                comment: "Pairing: key rejected"
            )
        case .failed(.wrongDevice):
            return LocalizedString(
                "This is not the sensor on the scanned applicator.",
                comment: "Pairing: wrong sensor"
            )
        case .failed(.unsupportedDevice):
            return LocalizedString(
                "This sensor's firmware generation is not supported (V3 only).",
                comment: "Pairing: unsupported"
            )
        case let .failed(failure): return "failed: \(failure)"
        }
    }

    @MainActor func handle(_ event: FfiEvent) {
        switch event {
        case let .finished(id, outcome):
            let summary: String
            if case let .completed(.readings(readings)) = outcome {
                summary = "\(readings.count) reading(s)"
            } else if case .completed = outcome {
                summary = "done"
            } else {
                summary = Self.describe(outcome)
            }
            logger.debug("command \(id) finished: \(summary)")
            pendingCommands.removeValue(forKey: id)?.resume(returning: outcome)
        case let .reading(reading):
            ingest(reading)
        case let .backfillAvailable(after):
            logger.debug("engine: live stream skipped records after \(after); backfilling")
            backfill(after: UInt16(clamping: after))
        case let .sensorStateChanged(sensorState):
            logger.debug("sensor state: \(Self.describe(sensorState))")
            noteActivation(from: sensorState)
            switch sensorState {
            case let .failed(code):
                // Codes from 0x100 are the sensor's own verdict (cgm-sibionics
                // `FAILED_DEVICE + dstate`); below that, the engine's guard.
                markSensorFailed(SibionicsSensorFault(kind: code >= 0x100 ? .sensorReported : .signalImplausible))
            case .signalLost:
                // No reading with a value for six minutes (cgm-sibionics
                // `STALE_MS`): a dead link, or a sensor that streams without
                // values. Drop the link so the reconnect starts afresh and
                // re-reads the sensor, as the official app does.
                if state.accountRefused {
                    logger.debug("no reading for six minutes; not reconnecting: account id refused")
                } else {
                    logger.debug("no reading for six minutes; forcing a reconnect")
                    engine?.disconnect()
                }
            default:
                break
            }
            evaluateAlerts()
        case let .deviceInfo(info):
            logger.debug(
                "device info: serial \(SibionicsRedact.mac(info.serial)) firmware \(info.firmware) "
                    + "model \(info.model ?? "nil") variant \(info.variant) "
                    + "start \(info.activationMs.map { "\(Date(timeIntervalSince1970: TimeInterval($0) / 1000))" } ?? "unknown")"
            )
            engineDeviceInfo = info
            if let ms = info.activationMs {
                persistActivation(Date(timeIntervalSince1970: TimeInterval(ms) / 1000))
            }
        case let .log(level, line):
            switch level {
            case 3...: logger.error("engine: \(line)")
            case 2: logger.warning("engine: \(line)")
            default: logger.debug("engine: \(line)")
            }
        case let .stateChanged(engineState):
            logger.debug("engine state: \(engineState)")
        case .started:
            break
        }
    }

    /// A GS1-ECO2 has no activation time in its device info; the end of its
    /// warm-up and its expiry, each a fixed span from activation, give it.
    @MainActor func noteActivation(from sensorState: FfiSensorState) {
        guard state.generation == .eco2 else { return }
        func date(_ ms: UInt64) -> Date { Date(timeIntervalSince1970: TimeInterval(ms) / 1000) }
        let activation: Date
        switch sensorState {
        case let .warmingUp(until): activation = date(until).addingTimeInterval(-state.warmup)
        case let .active(expires): activation = date(expires).addingTimeInterval(-state.activeDuration)
        default: return
        }
        engineActivation = activation
        // A new sensor on the same transmitter: same address, same key, an
        // activation time that jumps, and an ordinal that restarts at 1
        // (`GS1-ECO2-protocol.md` §9, the pack swap). The old watermark would
        // otherwise hide every reading until the new ordinals overtook it.
        if let existing = state.activatedAt,
           abs(existing.timeIntervalSince(activation)) > Self.newSessionThreshold
        {
            startNewEco2Session(at: activation)
            return
        }
        persistActivation(activation)
    }

    /// The start times of two sessions differ by more than a sensor's clock
    /// could drift.
    static let newSessionThreshold: TimeInterval = 10 * 60

    @MainActor func startNewEco2Session(at activation: Date) {
        guard !startingNewSession, !isDeleted,
              let peripheralID = state.peripheralID, let mac = state.mac else { return }
        startingNewSession = true
        logger.info("a new sensor session started at \(activation); taking it over")
        let ended = PersistedCgmEvent(date: Date(), type: .sensorEnd, deviceIdentifier: mac)
        delegateQueue?.async { [weak self] in
            guard let self else { return }
            self.cgmManagerDelegate?.cgmManager(self, hasNew: [ended])
        }
        cancelReconnect()
        credentialPairings += 1 // keeps the reconnect loop out while this runs
        Task { @MainActor in
            defer {
                self.credentialPairings -= 1
                self.startingNewSession = false
            }
            // Forgets the old ordinal watermark in the engine, then the app's.
            _ = try? await self.run(.unpair)
            var cleared = self.state
            cleared.sensors.discardActive(reason: .replaced)
            cleared.resetSensorSession()
            self.setState(cleared)
            self.pendingBackfillFrom = nil
            self.pendingBackfillSamples = []
            do {
                try await self.pair(peripheralID: peripheralID, expectedSerial: nil, knownActivation: nil, onStage: { _ in })
                self.emitSensorStartEvent(for: self.state)
                self.backfill(after: 0)
            } catch {
                self.logger.error("taking over the new session failed: \(error)")
                self.updateStatusDetail(String(describing: error))
                self.scheduleReconnect()
            }
        }
    }
}
