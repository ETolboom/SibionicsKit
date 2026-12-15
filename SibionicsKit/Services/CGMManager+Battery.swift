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

    /// Sets or clears the persisted low flag (`SibionicsTransmitterBattery.latched`):
    /// set by an hour of reads at or below the cut, then held until one read
    /// at or above `batteryRecoveredAt` (a new battery), so the daily swing of
    /// 2A19 does not raise and withdraw it every day. The reads are read on
    /// every connect, and a battery swap always reconnects, so the first read
    /// of a new battery clears it.
    @MainActor func updateLowBatteryTransmitter(now: Date = Date()) {
        let wasLow = transmitterBatteryLow
        guard let low = SibionicsTransmitterBattery.latched(wasLow: wasLow, batteryReads, now: now),
              low != wasLow else { return }
        let percents = batteryReads.filter { now.timeIntervalSince($0.at) <= 60 * 60 }.map(\.percent)
        logger.info("transmitter battery \(low ? "low" : "no longer low") (last hour: \(percents.map(String.init).joined(separator: ", "))%)")
        var updated = state
        updated.lowBatteryTransmitter = low ? state.peripheralID : nil
        setState(updated)
    }
}
