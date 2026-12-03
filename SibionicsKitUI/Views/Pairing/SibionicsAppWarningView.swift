import LoopKitUI
import SibionicsKit
import SwiftUI

/// Shown before pairing, laid out as G7SensorKit's
/// `G7DexcomAppWarningView`: what to do first, each way of doing it in its own
/// block, and why last.
///
/// A GS1 Eco transmitter holds one connection at a time and stops advertising
/// while the Sibionics app has it (`eco2-to-confirm.md` item 9), so the app
/// has to let go before Trio can find the transmitter. Unlike G7's screen this
/// one cannot check: whether another app is running is not something iOS
/// tells an app, so the button takes the user's word for it, and the search
/// that follows says so if the transmitter does not appear.
///
/// Required for a GS1 Eco. A GS3 accepts more than one connection, so for it
/// the screen is a recommendation with a way past it.
struct SibionicsAppWarningView: View {
    var generation: SibionicsSensorGeneration
    var didContinue: () -> Void

    private var isRequired: Bool { generation == .eco2 }

    @Environment(\.appName) private var appName
    @Environment(\.guidanceColors) private var guidanceColors

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.largeTitle)
                            .foregroundColor(guidanceColors.warning)
                        Text("Close the Sibionics App")
                            .font(.title2)
                            .fontWeight(.semibold)
                    }

                    Text(isRequired
                        ? String(
                            format: String(localized: "A GS1 Eco transmitter works with only one app at a time. While the Sibionics app is open, even in the background, it keeps the connection and %@ cannot find the transmitter."),
                            appName
                        )
                        : String(
                            format: String(localized: "A GS3 can be connected to more than one app, but the Sibionics app may interfere with %@. Closing it is recommended."),
                            appName
                        ))
                    .fixedSize(horizontal: false, vertical: true)

                    Text("Do one of these:")
                        .font(.headline)
                        .padding(.top, 2)

                    option(
                        number: 1,
                        symbol: "xmark.app",
                        title: String(localized: "Force-quit the app"),
                        detail: String(localized: "Swipe up from the bottom of the screen and pause to open the app switcher, then swipe the Sibionics app up and away.")
                    )
                    orSeparator
                    option(
                        number: 2,
                        symbol: "trash",
                        title: String(localized: "Delete or offload the app"),
                        detail: String(localized: "Touch and hold its icon, then Remove App. Offloading, in Settings › General › iPhone Storage, keeps its data.")
                    )

                    if isRequired {
                        Text(String(
                            format: String(localized: "Opening the Sibionics app again later takes the transmitter away from %@ until the app is closed."),
                            appName
                        ))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                    }
                }
                .padding()
            }

            VStack(spacing: 10) {
                Button(action: didContinue) {
                    Text("I've Closed It")
                        .actionButtonStyle(.primary)
                }
                if !isRequired {
                    Button(action: didContinue) {
                        Text("Continue Without Closing")
                            .actionButtonStyle(.secondary)
                    }
                }
            }
            .padding([.horizontal, .bottom])
        }
    }

    private var orSeparator: some View {
        Text("OR")
            .font(.footnote.weight(.semibold))
            .foregroundColor(.secondary)
            .frame(maxWidth: .infinity)
    }

    private func option(number: Int, symbol: String, title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .foregroundColor(.accentColor)
                Text(String(format: String(localized: "OPTION %d"), number))
                    .font(.caption.weight(.bold))
                    .foregroundColor(.accentColor)
            }
            Text(title)
                .font(.headline)
            Text(detail)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }
}
