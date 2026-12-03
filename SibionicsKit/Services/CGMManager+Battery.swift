import Foundation

/// The GS1 Eco transmitter reports its battery through the standard Battery
/// service (`180F`/`2A19`), which the Rust engine does not read. The manager
/// reads it beside the engine: on every connect, then every quarter hour.
extension SibionicsCGMManager {
    static let batteryReadInterval: TimeInterval = 15 * 60

    @MainActor func refreshTransmitterBattery(force: Bool = false) {
        guard state.generation == .eco2, hasLiveLink, let engine else { return }
        if !force, let last = batteryReadAt, Date().timeIntervalSince(last) < Self.batteryReadInterval { return }
        batteryReadAt = Date()
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard let percent = await engine.readBatteryLevel() else {
                self.logger.debug("transmitter battery: not read")
                self.batteryReadAt = nil // try again on the next tick
                return
            }
            self.logger.debug("transmitter battery: \(percent)%")
            // The reads first: setting the percent notifies the UI, which shows
            // the level worked out from them.
            let now = Date()
            self.batteryReads.append((at: now, percent: percent))
            self.batteryReads.removeAll { now.timeIntervalSince($0.at) > 2 * 60 * 60 }
            self.updateLowBatteryTransmitter(now: now)
            self.transmitterBatteryPercent = percent
            self.evaluateAlerts()
        }
    }

    /// Sets or clears the persisted low flag once an hour of reads says which
    /// (`SibionicsTransmitterBattery.sustained`); with too few reads, after a
    /// relaunch, it keeps what it was.
    @MainActor func updateLowBatteryTransmitter(now: Date = Date()) {
        guard let sustained = SibionicsTransmitterBattery.sustained(batteryReads, now: now) else { return }
        let low = SibionicsTransmitterBattery.level(percent: sustained) == .low
        let transmitter = low ? state.peripheralID : nil
        guard transmitter != state.lowBatteryTransmitter else { return }
        logger.info("transmitter battery \(low ? "low" : "no longer low") (highest of the last hour: \(sustained)%)")
        var updated = state
        updated.lowBatteryTransmitter = transmitter
        setState(updated)
    }
}
