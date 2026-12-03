import LoopKit
import LoopKitUI
import SibionicsKit
import SwiftUI

/// Everything known about one reading, pushed from Recent Readings (as SyaiKit's
/// `SyaiSampleDetailView`).
struct SibionicsSampleDetailView: View {
    let sample: GlucoseSample
    @EnvironmentObject private var displayGlucosePreference: DisplayGlucosePreference

    var body: some View {
        List {
            Section {
                row(String(localized: "Value", comment: "sample detail: glucose value"), value: format(sample.valueMgDL))
                row(
                    String(localized: "Time", comment: "sample detail: time"),
                    value: sample.date.formatted(date: .abbreviated, time: .standard)
                )
                row(String(localized: "Time (relative)", comment: "sample detail: relative time")) {
                    Text(sample.date, style: .relative).foregroundStyle(.secondary)
                }
                row(String(localized: "Trend", comment: "sample detail: trend"), value: trendLabel)
                row(
                    String(localized: "Rate of change", comment: "sample detail: rate of change"),
                    value: sample.rateOfChangeMgDLPerMinute.map {
                        displayGlucosePreference.formatMinuteRate(
                            LoopQuantity(unit: .milligramsPerDeciliterPerMinute, doubleValue: $0)
                        )
                    } ?? "—"
                )
            } header: {
                Text("Reading", comment: "sample detail section: reading")
            }

            if sample.condition != nil || sample.hasBlockingIssue {
                Section {
                    if let condition = sample.condition {
                        row(
                            String(localized: "Range", comment: "sample detail: range condition"),
                            value: condition == .belowRange
                                ? String(localized: "Below display range (LO)", comment: "sample detail: below range")
                                : String(localized: "Above display range (HI)", comment: "sample detail: above range")
                        )
                    }
                    if sample.hasBlockingIssue {
                        row(
                            String(localized: "Issue", comment: "sample detail: quality issue"),
                            value: String(localized: "Sensor reported a fault", comment: "sample detail: sensor fault")
                        )
                    }
                } header: {
                    Text("Quality", comment: "sample detail section: quality")
                }
            }

            Section {
                row(String(localized: "Sent", comment: "sample detail: sent to Trio")) {
                    HStack(spacing: 6) {
                        Image(systemName: sample.wasForwarded ? "checkmark.circle.fill" : "minus.circle")
                            .foregroundStyle(sample.wasForwarded ? Color.green : Color.secondary)
                        Text(sample.wasForwarded
                            ? String(localized: "Yes", comment: "sample detail: sent to Trio")
                            : String(localized: "No", comment: "sample detail: not sent to Trio"))
                    }
                }
                if let reason = sample.forwardSkipReason, !sample.wasForwarded {
                    row(String(localized: "Reason", comment: "sample detail: not-sent reason"), value: reason)
                }
            } header: {
                Text("Forwarding to Trio", comment: "sample detail section: forwarding")
            }

            Section {
                row(String(localized: "Path", comment: "sample detail: source path"), value: sourceLabel)
                row(String(localized: "Sequence", comment: "sample detail: record sequence"), value: "\(sample.sequence)")
                if let elapsed = sample.elapsedSeconds, elapsed >= 0 {
                    row(String(localized: "Sensor age", comment: "sample detail: time since activation"), value: age(elapsed))
                }
                if abs(sample.rawDisplayMgDL - sample.valueMgDL) > 0.5 {
                    row(String(localized: "Raw value", comment: "sample detail: raw value"), value: format(sample.rawDisplayMgDL))
                }
            } header: {
                Text("Source", comment: "sample detail section: source")
            }
        }
        .listStyle(InsetGroupedListStyle())
    }

    private func format(_ mgdl: Double) -> String {
        displayGlucosePreference.format(LoopQuantity(unit: .milligramsPerDeciliter, doubleValue: mgdl))
    }

    private func age(_ seconds: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.day, .hour, .minute]
        formatter.unitsStyle = .abbreviated
        return formatter.string(from: seconds) ?? "—"
    }

    /// A plain title/value row: `LabeledContent` needs iOS 16.
    @ViewBuilder private func row(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
    }

    @ViewBuilder private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(title)
            Spacer()
            content()
        }
    }

    private var trendLabel: String {
        switch sample.trend {
        case .notDetermined: return "—"
        case .risingQuickly: return String(localized: "Rising quickly ⇈", comment: "trend: rising quickly")
        case .rising: return String(localized: "Rising ↗", comment: "trend: rising")
        case .stable: return String(localized: "Stable →", comment: "trend: stable")
        case .falling: return String(localized: "Falling ↘", comment: "trend: falling")
        case .fallingQuickly: return String(localized: "Falling quickly ⇊", comment: "trend: falling quickly")
        }
    }

    private var sourceLabel: String {
        switch sample.source {
        case .realtime: return String(localized: "Live", comment: "sample source: live")
        case .historicalBackfill: return String(localized: "Backfill", comment: "sample source: backfill")
        }
    }
}
