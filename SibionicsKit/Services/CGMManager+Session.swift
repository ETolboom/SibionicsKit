import Foundation
@preconcurrency import LoopKit

/// GS1 Eco sessions live in the transmitter, not in the pack
/// (`GS1-ECO2-protocol.md` §13). The official app ends one with `0x10` and
/// starts the next with `0x07 <now>`. Nothing else does: not the 14 days, not a
/// new pack, not a battery pull. "Start New Sensor" does the same two steps.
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
            "No sensor session. Apply a new sensor, then tap Start New Sensor.",
            comment: "Status: GS1 Eco transmitter has no session"
        ))
    }

    /// Ends the transmitter's session, if one runs, and starts a new one now:
    /// `0x10`, the link drop that makes it take effect, then `0x07`. The old
    /// sensor becomes the previous one and the new session is read from
    /// ordinal 1, through a 60-minute warm-up.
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
        // Keep the reconnect loop out: it would race the session change.
        credentialPairings += 1
        defer { credentialPairings -= 1 }
        cancelReconnect()
        let host = try engineHost()
        host.register(peripheralID)

        logger.info("start new sensor: ending the transmitter's session (0x10)")
        let dropsBefore = linkDrops
        let stop = try await run(.stopSensor)
        switch stop {
        case .completed:
            // The stop takes effect once the link is down; the engine drops it.
            let deadline = Date().addingTimeInterval(20)
            while linkDrops == dropsBefore, Date() < deadline {
                try await Task.sleep(nanoseconds: 250_000_000)
            }
            try await Task.sleep(nanoseconds: 2_000_000_000)
        case .refused(.notRunning):
            logger.info("start new sensor: no session was running")
        default:
            throw PairingError.driver("Ending the old session failed: \(Self.describe(stop))")
        }

        logger.info("start new sensor: starting a session (0x07)")
        let start = try await run(.startSensor)
        guard case .completed = start else {
            if case .refused(.busy) = start {
                throw PairingError.driver("The transmitter still has a session running. Try again in a minute.")
            }
            throw PairingError.driver("Starting the session failed: \(Self.describe(start))")
        }

        let now = Date()
        let expired = sensorExpirationDate.map { $0 <= now } ?? false
        var updated = state
        if let mac = state.mac {
            let event = PersistedCgmEvent(date: now, type: .sensorEnd, deviceIdentifier: mac)
            delegateQueue?.async { [weak self] in
                guard let self else { return }
                self.cgmManagerDelegate?.cgmManager(self, hasNew: [event])
            }
        }
        updated.sensors.discardActive(reason: expired ? .sessionEnded : .ended, at: now)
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
