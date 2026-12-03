import LoopKit
import LoopKitUI
import SibionicsKit
import SwiftUI

/// One reading in Recent Readings (as SyaiKit's `SyaiReadingRow`). A reading
/// Trio did not get (off the five-minute grid, warm-up, a resend) is dimmed:
/// a GS1 Eco records every minute and Trio takes every fifth.
struct SibionicsReadingRow: View {
    @EnvironmentObject private var displayGlucosePreference: DisplayGlucosePreference

    let sample: GlucoseSample
    /// The rate column, for a generation that reports one (a GS1 Eco does not).
    let showsRate: Bool

    var body: some View {
        HStack {
            Text(sample.date, style: .time)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(width: 72, alignment: .leading)
            Text(displayGlucosePreference.format(
                LoopQuantity(unit: .milligramsPerDeciliter, doubleValue: sample.valueMgDL),
                includeUnit: false
            ))
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(sample.wasForwarded ? .primary : .secondary)
                .frame(width: 48, alignment: .trailing)
            if showsRate {
                if let rate = sample.rateOfChangeMgDLPerMinute {
                    Text(displayGlucosePreference.formatMinuteRate(
                        LoopQuantity(unit: .milligramsPerDeciliterPerMinute, doubleValue: rate),
                        includeUnit: false
                    ))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .frame(width: 56, alignment: .trailing)
                } else {
                    Spacer().frame(width: 56)
                }
            }
            Spacer()
            Image(systemName: sample.wasForwarded ? "checkmark.circle.fill" : "minus.circle")
                .foregroundStyle(sample.wasForwarded ? Color.green : Color.secondary)
                .accessibilityLabel(sample.wasForwarded
                    ? String(localized: "Sent to Trio", comment: "recent readings: sent")
                    : String(localized: "Not sent to Trio", comment: "recent readings: not sent"))
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundColor(.secondary)
        }
        .font(.subheadline)
        .foregroundColor(.primary)
        .opacity(sample.wasForwarded ? 1.0 : 0.7)
    }
}

struct SibionicsReadingRowHeader: View {
    @EnvironmentObject private var displayGlucosePreference: DisplayGlucosePreference

    let showsRate: Bool

    var body: some View {
        HStack {
            Text("Time", comment: "recent readings column header: time")
                .frame(width: 72, alignment: .leading)
            Text(displayGlucosePreference.unit.shortLocalizedUnitString())
                .frame(width: 48, alignment: .trailing)
            if showsRate {
                Text("\(displayGlucosePreference.unit.shortLocalizedUnitString())/min")
                    .frame(width: 56, alignment: .trailing)
            }
            Spacer()
            Text("To Trio", comment: "recent readings column header: sent to Trio")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}
