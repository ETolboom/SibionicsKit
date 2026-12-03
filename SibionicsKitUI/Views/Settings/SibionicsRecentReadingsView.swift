import LoopKitUI
import SibionicsKit
import SwiftUI

/// Every reading the manager keeps in memory (up to 100), newest first: for a
/// GS1 Eco that is the last 100 minutes, one record a minute. Observes the
/// model, so it fills in as records arrive.
struct SibionicsRecentReadingsView: View {
    @ObservedObject var model: SibionicsCGMState
    let onSelect: (GlucoseSample) -> Void

    var body: some View {
        let samples = model.recentSamples
        let showsRate = samples.contains { $0.rateOfChangeMgDLPerMinute != nil }
        List {
            if samples.isEmpty {
                Section {
                    Text("No readings yet.", comment: "empty recent readings")
                        .foregroundColor(.secondary)
                }
            } else {
                Section {
                    SibionicsReadingRowHeader(showsRate: showsRate)
                    ForEach(samples.indices, id: \.self) { index in
                        Button(action: { onSelect(samples[index]) }) {
                            SibionicsReadingRow(sample: samples[index], showsRate: showsRate)
                        }
                    }
                } footer: {
                    Text(
                        "Dimmed readings were recorded but not sent to Trio, which takes one reading every five minutes.",
                        comment: "recent readings footer"
                    )
                }
            }
        }
        .listStyle(InsetGroupedListStyle())
    }
}
