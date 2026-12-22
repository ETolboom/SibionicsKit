import Foundation

/// Sensor lifecycle alerts, raised through LoopKit's alert pipeline.
///
/// Until this existed nothing was ever raised: `acknowledgeAlert` was a no-op
/// and `getSounds()` returned nothing, so a sensor that failed or went quiet did
/// so in silence. For a CGM that is a missing feature, not a detail.
///
/// Interruption levels follow the sibling kits: something that has already
/// stopped the readings is `critical`, something about to is `timeSensitive`.
///
/// Delivery is the *host's* job — Loop routes these through `AlertManager`, Trio
/// through `TrioAlertManager`. Older Trio builds discarded plugin alerts, so an
/// alert issued here is not proof the user saw it.
///
/// The LoopKit `Alert` itself is built in `CGMManager+Alerts.swift`, because
/// everything under `Services/` is excluded from the SwiftPM build and this file
/// has to stay testable without a workspace.
public enum SibionicsAlert: String, CaseIterable, Sendable {
    /// No record has arrived for a while with the sensor still paired.
    case signalLoss
    /// The driver has concluded the sensor is dead (`SibionicsSensorFault`).
    case sensorFailed
    /// 14 days are up.
    case sensorExpired
    /// The transmitter's own battery (GS1 Eco only) has been low for an hour.
    case transmitterBatteryLow

    public var identifier: String { rawValue }

    public var title: String {
        switch self {
        case .signalLoss:
            return LocalizedString("No sensor readings", comment: "Alert title: readings have stopped")
        case .sensorFailed:
            return LocalizedString("Sensor failed", comment: "Alert title: sensor has failed")
        case .sensorExpired:
            return LocalizedString("Sensor session ended", comment: "Alert title: sensor has expired")
        case .transmitterBatteryLow:
            return LocalizedString("Transmitter battery low", comment: "Alert title: transmitter battery low")
        }
    }

    public var body: String {
        switch self {
        case .signalLoss:
            return LocalizedString(
                "No readings have arrived from your Sibionics sensor for 20 minutes. Keep your phone near the sensor. If this continues, check your glucose with a fingerstick meter.",
                comment: "Alert body: readings have stopped"
            )
        case .sensorFailed:
            return LocalizedString(
                "Your Sibionics sensor has stopped producing usable readings. Remove it and start a new one. Check your glucose with a fingerstick meter in the meantime.",
                comment: "Alert body: sensor has failed"
            )
        case .sensorExpired:
            return LocalizedString(
                "Your Sibionics sensor has reached the end of its 14 days, so no new readings will arrive. Start a new sensor when you are ready.",
                comment: "Alert body: sensor has expired"
            )
        case .transmitterBatteryLow:
            return LocalizedString(
                "The battery of your Sibionics transmitter is low. Readings stop when it runs out, so replace the battery soon.",
                comment: "Alert body: transmitter battery low"
            )
        }
    }
}

/// Which alerts should currently be up. Pure, so it can be tested without a
/// sensor, a delegate or a clock.
public enum SibionicsAlertEvaluator {
    /// Long enough that a normal reconnect or a couple of skipped packets does
    /// not fire it; short enough to be useful. Matches the sibling kits.
    public static let signalLossAfter: TimeInterval = 20 * 60
    /// After launch, how long signal loss waits for the first reconnect. The
    /// last reading is old after any long quit, so without this the alert is
    /// raised before the app has tried to connect and withdrawn seconds later.
    /// Two minutes covers a slow connect (one timed out after 79 s).
    public static let launchGrace: TimeInterval = 2 * 60
    /// The transmitter's battery percentage at or below which the alert is up.
    /// The OEM app's own check is `battery < 26` (`BlueteethManager`
    /// `completeReadCharacteristicWithBattery:…`, `cmp #0x1a`), so 25 is the
    /// last level it calls fine.
    public static let batteryLowAt = 25
    /// Once low, the warning stays until reads at or above this have held for
    /// `batteryRecoveryConfirmAfter`. 2A19 swings with the time of day; over 2–10 Dec on one
    /// transmitter no single read rose more than 26 points above an earlier
    /// hour's highest within the next day (51 % at 18:42, 77 % the morning
    /// after). A battery whose hour first held at 25 should so read at most
    /// about 51, under this; a lower cut would warn every evening and
    /// withdraw it every morning.
    public static let batteryRecoveredAt = 60
    /// How long reads must stay at or above `batteryRecoveredAt` before a low
    /// battery counts as replaced. The first read after a reconnect can be a
    /// false 100: on 2026-12-20, with the battery untouched, 25 % was followed
    /// 9 s and 19 s later by 100, and one such read withdrew the warning for
    /// an hour, twice. On 15 Dec a false 100 was gone 2.5 minutes later.
    public static let batteryRecoveryConfirmAfter: TimeInterval = 3 * 60

    /// - Parameters:
    ///   - sensorPaired: a sensor is stored, so these alerts are meaningful.
    ///   - latestReadingAt: when the last record arrived; nil before the first.
    ///   - reportedFault: the driver's own verdict that the sensor is dead.
    ///   - expired: the wear window is over.
    ///   - launchedAt: when the app started; signal loss waits `launchGrace`
    ///     after it. `nil` applies no grace.
    public static func dueAlerts(
        sensorPaired: Bool,
        latestReadingAt: Date?,
        reportedFault: SibionicsSensorFault.Kind?,
        expired: Bool,
        launchedAt: Date? = nil,
        transmitterBatteryLow: Bool = false,
        now: Date = Date()
    ) -> Set<SibionicsAlert> {
        guard sensorPaired else { return [] }

        var due: Set<SibionicsAlert> = []
        if reportedFault != nil { due.insert(.sensorFailed) }
        if expired { due.insert(.sensorExpired) }

        // Signal loss says nothing useful once the sensor is known to be gone:
        // it would only be a second alert for the same event.
        let settled = launchedAt.map { now.timeIntervalSince($0) >= launchGrace } ?? true
        if due.isEmpty, settled, let last = latestReadingAt, now.timeIntervalSince(last) >= signalLossAfter {
            due.insert(.signalLoss)
        }
        // Independent of the rest: a flat battery is the reason for the others.
        if transmitterBatteryLow {
            due.insert(.transmitterBatteryLow)
        }
        return due
    }
}

/// How the GS1 Eco transmitter's battery reads to the user: High or Low, as in
/// the OEM app, which never shows a percentage and treats below 26 as low
/// (`SibionicsAlertEvaluator`).
public enum SibionicsTransmitterBattery: Equatable, Sendable {
    case high
    case low

    public static func level(percent: Int) -> SibionicsTransmitterBattery {
        percent <= SibionicsAlertEvaluator.batteryLowAt ? .low : .high
    }

    /// What the settings row shows: Low only once the level has held for an
    /// hour (`sustained`), the same rule as the alert. With too few reads to
    /// say, a battery that was read at all shows High; `nil` when none was.
    public static func shown(
        _ reads: [(at: Date, percent: Int)],
        now: Date = Date()
    ) -> SibionicsTransmitterBattery? {
        guard !reads.isEmpty else { return nil }
        return sustained(reads, now: now).map(level(percent:)) ?? .high
    }

    /// The battery level an alert goes by: the highest read in the last
    /// `window`, and only once at least `minimumReads` fall in it. `2A19`
    /// behaves like a cell voltage, not a charge gauge: over 34 h on one
    /// transmitter it moved between 51 and 75 %, about 20 points down over a
    /// day and back overnight (`sibionics-research` §11). So one read at or
    /// below a threshold says little; every read for an hour does. False high
    /// reads (`withoutFalseHighs`) do not count. `nil` means too few reads to
    /// say, and raises nothing.
    public static func sustained(
        _ reads: [(at: Date, percent: Int)],
        now: Date = Date(),
        window: TimeInterval = 60 * 60,
        minimumReads: Int = 3
    ) -> Int? {
        let recent = withoutFalseHighs(reads, now: now).filter { now.timeIntervalSince($0.at) <= window }
        guard recent.count >= minimumReads else { return nil }
        return recent.map(\.percent).max()
    }

    /// The low flag after these reads: set by an hour held at or below
    /// `batteryLowAt` (`sustained`), and once set, cleared only when the reads
    /// have been at or above `batteryRecoveredAt` for
    /// `batteryRecoveryConfirmAfter`: one high read may be false. `nil` leaves
    /// it as it is: too few reads, or nothing to change.
    public static func latched(
        wasLow: Bool,
        _ reads: [(at: Date, percent: Int)],
        now: Date = Date(),
        window: TimeInterval = 60 * 60,
        minimumReads: Int = 3
    ) -> Bool? {
        if wasLow {
            guard let run = recoveryRun(reads, now: now),
                  run.last.timeIntervalSince(run.first) >= SibionicsAlertEvaluator.batteryRecoveryConfirmAfter
            else { return nil }
            return false
        }
        let level = sustained(reads, now: now, window: window, minimumReads: minimumReads)
        return level.map { self.level(percent: $0) == .low } == true ? true : nil
    }

    /// A high read is waiting to be confirmed, and it is time to read again
    /// rather than wait for the next quarter hour. Asked for once per run of
    /// high reads: the read it causes makes the run long enough.
    public static func recoveryCheckDue(
        _ reads: [(at: Date, percent: Int)],
        now: Date = Date()
    ) -> Bool {
        guard let run = recoveryRun(reads, now: now),
              run.last.timeIntervalSince(run.first) < SibionicsAlertEvaluator.batteryRecoveryConfirmAfter
        else { return false }
        return now.timeIntervalSince(run.first) >= SibionicsAlertEvaluator.batteryRecoveryConfirmAfter
    }

    /// The reads up to `now`, oldest first, without the false highs: a run of
    /// reads at or above `batteryRecoveredAt` that spans less than
    /// `batteryRecoveryConfirmAfter` and ends in a lower read. A run that is
    /// still the newest is kept, since it may be a new battery.
    private static func withoutFalseHighs(
        _ reads: [(at: Date, percent: Int)],
        now: Date
    ) -> [(at: Date, percent: Int)] {
        var kept: [(at: Date, percent: Int)] = []
        var run: [(at: Date, percent: Int)] = []
        for read in reads.filter({ $0.at <= now }).sorted(by: { $0.at < $1.at }) {
            if read.percent >= SibionicsAlertEvaluator.batteryRecoveredAt {
                run.append(read)
                continue
            }
            if let first = run.first, let last = run.last,
               last.at.timeIntervalSince(first.at) >= SibionicsAlertEvaluator.batteryRecoveryConfirmAfter {
                kept += run
            }
            run = []
            kept.append(read)
        }
        return kept + run
    }

    /// The first and last time of the unbroken run of reads at or above
    /// `batteryRecoveredAt` that ends with the newest read; `nil` when the
    /// newest read is below it.
    private static func recoveryRun(
        _ reads: [(at: Date, percent: Int)],
        now: Date
    ) -> (first: Date, last: Date)? {
        let run = reads.filter { $0.at <= now }
            .sorted { $0.at > $1.at }
            .prefix { $0.percent >= SibionicsAlertEvaluator.batteryRecoveredAt }
        guard let newest = run.first, let oldest = run.last else { return nil }
        return (first: oldest.at, last: newest.at)
    }

    public var title: String {
        switch self {
        case .high: return LocalizedString("High", comment: "Transmitter battery: fine")
        case .low: return LocalizedString("Low", comment: "Transmitter battery: low")
        }
    }
}
