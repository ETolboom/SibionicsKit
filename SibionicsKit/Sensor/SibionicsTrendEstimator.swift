import Foundation

/// A trend for a generation whose sensor sends none (GS1 Eco).
///
/// The GS1 Eco's record carries no trend, and the official app's own arrow
/// (`Arrow_direction`, ported in `sibionics-research`) cannot be reproduced
/// yet: what the app feeds it is unknown (`eco2-to-confirm.md` item 12). So the
/// kit derives its own, as LibreTransmitter and SyaiKit do, but from the
/// one-minute records rather than two points five minutes apart: a two-point
/// slope steps in 0.1 mmol/L (1.8 mg/dL), which would make the arrow flicker.
///
/// The slope is a least-squares fit over the newest reading and those in the
/// five minutes before it. The cuts are Dexcom's, matched to LoopKit's arrows
/// (`SibionicsGlucoseDisplay.mapTrend`): flat under 1 mg/dL/min, a diagonal
/// arrow from 1, a straight one from 2.
public enum SibionicsTrendEstimator {
    /// How far back a reading may lie. Five minutes, plus slack for jitter in
    /// the record times.
    public static let window: TimeInterval = 5 * 60 + 30
    /// Fewest readings, the newest included, to fit a slope on.
    public static let minimumPoints = 4
    /// Shortest time between the oldest and newest reading used.
    public static let minimumSpan: TimeInterval = 3 * 60

    public struct Estimate: Equatable, Sendable {
        public let trend: GlucoseSample.Trend
        /// mg/dL per minute, rounded to 0.1.
        public let rateMgDLPerMinute: Double
    }

    /// `nil` when too few readings fall in the window: no arrow, rather than
    /// one from a gap.
    public static func estimate(
        newest: (date: Date, mgdl: Double),
        earlier: [(date: Date, mgdl: Double)]
    ) -> Estimate? {
        var seen: Set<Date> = [newest.date]
        var points = [newest]
        for point in earlier {
            let age = newest.date.timeIntervalSince(point.date)
            guard age > 0, age <= window, seen.insert(point.date).inserted else { continue }
            points.append(point)
        }
        guard points.count >= minimumPoints,
              let oldest = points.map(\.date).min(),
              newest.date.timeIntervalSince(oldest) >= minimumSpan
        else { return nil }

        // Minutes before the newest, so the numbers stay small.
        let xs = points.map { $0.date.timeIntervalSince(newest.date) / 60 }
        let ys = points.map(\.mgdl)
        let n = Double(points.count)
        let meanX = xs.reduce(0, +) / n
        let meanY = ys.reduce(0, +) / n
        var sxy = 0.0, sxx = 0.0
        for (x, y) in zip(xs, ys) {
            sxy += (x - meanX) * (y - meanY)
            sxx += (x - meanX) * (x - meanX)
        }
        guard sxx > 0 else { return nil }
        let rate = (sxy / sxx * 10).rounded() / 10
        return Estimate(trend: classify(rate: rate), rateMgDLPerMinute: rate)
    }

    public static func classify(rate: Double) -> GlucoseSample.Trend {
        if rate <= -2 { return .fallingQuickly }
        if rate <= -1 { return .falling }
        if rate < 1 { return .stable }
        if rate < 2 { return .rising }
        return .risingQuickly
    }
}
