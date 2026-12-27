import Foundation
@preconcurrency import LoopKit

/// GS1 Eco sessions live in the transmitter, not in the pack
/// (`GS1-ECO2-protocol.md` §13). The official app ends one with `0x10` and
/// starts the next with `0x07 <now>`. Nothing else does: not the 14 days, not a
/// new pack, not a battery pull. Here they are two actions, one after the other:
/// "End Sensor" while a session runs, "Pair New Sensor" once none does.
extension SibionicsCGMManager {
    /// Records whether the transmitter has a session, from a `NotRunning`
    /// answer or from a reading arriving.
    @MainActor func noteSession(running: Bool) {
        guard state.noSession == running else { return }
        logger.info(running ? "the transmitter has a session again" : "the transmitter has no session")
        var updated = state
        updated.noSession = !running
        setState(updated)
        updateStatusDetail(running ? nil : LocalizedString(
            "No sensor session. Apply a new sensor, then tap Pair New Sensor in Sibionics settings.",
            comment: "Status: GS1 Eco transmitter has no session"
        ))
    }

    /// "End Sensor": ends the transmitter's session for good (`0x10`), waits for
    /// the link drop that makes it take effect, and leaves the transmitter
    /// paired with no session. The sensor record stays until "Pair New
    /// Sensor" files it as the previous one.
    @MainActor public func endSensorSession() async throws {
        guard state.generation == .eco2,
              let record = state.sensors.active,
              let peripheralID = record.peripheralID
        else {
            throw PairingError.driver("No GS1 Eco transmitter is paired.")
        }
        credentialPairings += 1
        cancelReconnect()
        defer {
            credentialPairings -= 1
            // Back on the link, so the transmitter's state stays known.
            scheduleReconnect()
        }
        let host = try engineHost()
        host.register(peripheralID)

        logger.info("end sensor: ending the transmitter's session (0x10)")
        let stop = try await run(.stopSensor)
        switch stop {
        case .completed:
            try await waitForSessionEnd { SibionicsBLECentral.shared.isDisconnected(peripheralID: peripheralID) }
        case .refused(.notRunning):
            logger.info("end sensor: no session was running")
        default:
            throw PairingError.driver("Ending the session failed: \(Self.describe(stop))")
        }
        if let mac = state.mac {
            let event = PersistedCgmEvent(date: Date(), type: .sensorEnd, deviceIdentifier: mac)
            delegateQueue?.async { [weak self] in
                guard let self else { return }
                self.cgmManagerDelegate?.cgmManager(self, hasNew: [event])
            }
        }
        noteSession(running: false)
    }

    /// A `0x10` takes effect once the link is down. The engine drops it, and
    /// that is not reported as a link loss (`handleLinkLost`), so this asks
    /// until it is down and then notes it. Without that the kit goes on counting
    /// the link as up, and `scheduleReconnect` never checks the transmitter.
    @MainActor func waitForSessionEnd(
        timeout: TimeInterval = 20,
        settle: TimeInterval = 2,
        isLinkDown: () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !isLinkDown(), Date() < deadline {
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        if !isLinkDown() { logger.error("end sensor: the link is still up after \(Int(timeout)) s") }
        engineConnected = false
        connectedAt = nil
        // Leaves the transmitter a moment before the reconnect asks it.
        try await Task.sleep(nanoseconds: UInt64(settle * 1_000_000_000))
    }

    /// "Pair New Sensor": starts a session now (`0x07`) on a transmitter that
    /// has none. It never ends one: while a session runs this throws, and
    /// `endSensorSession` comes first. The old sensor becomes the previous one
    /// and the new session is read from ordinal 1, through a 60-minute warm-up.
    ///
    /// The transmitter does not check that a sensor is snapped in: `0x07`
    /// starts a session on nothing (§13), so the caller must have the user
    /// apply the sensor and snap the transmitter on first.
    @MainActor public func startNewSensor() async throws {
        guard state.generation == .eco2,
              let record = state.sensors.active,
              let peripheralID = record.peripheralID
        else {
            throw PairingError.driver("No GS1 Eco transmitter is paired.")
        }
        guard state.noSession else {
            throw PairingError.driver("The current sensor has not been ended. End it first, then pair a new one.")
        }
        // Keep the reconnect loop out: it would race the session change.
        credentialPairings += 1
        defer { credentialPairings -= 1 }
        cancelReconnect()
        let host = try engineHost()
        host.register(peripheralID)

        logger.info("start new sensor: starting a session (0x07)")
        let start = try await run(.startSensor)
        guard case .completed = start else {
            if case .refused(.busy) = start {
                // One runs after all: back to End Sensor.
                noteSession(running: true)
                throw PairingError.driver("The transmitter still has a session running. End it first, then pair a new one.")
            }
            throw PairingError.driver("Starting the session failed: \(Self.describe(start))")
        }

        let now = Date()
        let expired = sensorExpirationDate.map { $0 <= now } ?? false
        var updated = state
        updated.sensors.discardActive(
            reason: state.sensorNeedsReplacement ? .failed : expired ? .sessionEnded : .ended,
            at: now
        )
        updated.resetSensorSession()
        updated.noSession = false
        updated.sensors.adopt(
            SibionicsSensorRecord(
                deviceInfo: record.deviceInfo,
                peripheralID: peripheralID,
                activatedAt: now,
                serial: nil,
                registrationKey: record.registrationKey,
                pairedAt: record.pairedAt ?? now
            ),
            at: now
        )
        pendingBackfillFrom = nil
        pendingBackfillSamples = []
        engineActivation = now
        setState(updated)
        logger.info("start new sensor: a new session started at \(now)")
        emitSensorStartEvent(for: updated)
        linkUp()
        updateStatusDetail(nil)
    }
}
