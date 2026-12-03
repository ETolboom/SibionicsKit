import LoopKitUI
import SibionicsKit
import SwiftUI

/// Reports the GS1 Eco pairing run, laid out like G7SensorKit's
/// `G7PairingView` and `G7PairingSuccessView`: the transmitter centred at the
/// top with rings sweeping while it is looked for, the status from one left
/// edge under it, and the way on pinned to the bottom. Success stays on this
/// screen, so one pairing keeps one face from the search to the finish.
struct SibionicsPairingView: View {
    @ObservedObject var run: SibionicsPairingRun
    var didEditCode: () -> Void
    var didFinish: () -> Void

    @Environment(\.guidanceColors) private var guidanceColors
    @Environment(\.appName) private var appName

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                // Top-aligned: the text changes length as the run goes on, and
                // centring made the whole screen jump on every change.
                VStack(alignment: .leading, spacing: 24) {
                    SibionicsTransmitterHero(isPulsing: run.isWorking, outcome: outcome)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)

                    status
                }
                .padding()
            }

            buttons
                .padding([.horizontal, .bottom])
        }
        .navigationBarBackButtonHidden(run.isWorking || isSucceeded)
        .onAppear { if run.state == .idle { run.start() } }
        .onDisappear { run.cancel() }
    }

    private var isSucceeded: Bool {
        if case .succeeded = run.state { return true }
        return false
    }

    private var outcome: SibionicsTransmitterHero.Outcome? {
        switch run.state {
        case .succeeded: return .succeeded
        case .failed: return .failed
        case .idle, .searching, .pairing: return nil
        }
    }

    private var title: String {
        switch run.state {
        case .idle: return String(localized: "Preparing…")
        case .searching: return String(localized: "Searching for transmitter…")
        case .pairing: return String(localized: "Pairing…")
        case .succeeded: return String(localized: "Transmitter Paired")
        case .failed: return String(localized: "Pairing Failed")
        }
    }

    private var detail: String? {
        switch run.state {
        case .idle:
            return nil
        case .searching:
            return String(
                format: String(localized: "Looking for %@. Keep your phone near it; a transmitter the Sibionics app has just let go of can take a minute to appear."),
                run.transmitterDescription
            )
        case let .pairing(_, stage):
            return stage
        case .succeeded:
            return String(
                format: String(localized: "%@ is now connected to the transmitter directly. Readings arrive every 5 minutes, starting an hour after the sensor was started."),
                appName
            )
        case let .failed(reason):
            return reason
        }
    }

    private var transmitterName: String? {
        switch run.state {
        case let .pairing(name, _), let .succeeded(name): return name
        default: return nil
        }
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.title2)
                .fontWeight(.semibold)

            if let transmitterName {
                Text(transmitterName)
                    .foregroundColor(.secondary)
            }

            if run.isWorking, let startedAt = run.startedAt {
                TimelineView(.periodic(from: startedAt, by: 1)) { context in
                    let elapsed = max(0, Int(context.date.timeIntervalSince(startedAt)))
                    Text(String(format: String(localized: "Looking for %d:%02d"), elapsed / 60, elapsed % 60))
                        .font(.footnote.monospacedDigit())
                        .foregroundColor(.secondary)
                }
            }

            if let detail {
                Text(detail)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if isSucceeded {
                Text("Keep the Sibionics app closed from now on: the transmitter works with only one app at a time.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var buttons: some View {
        switch run.state {
        case .failed:
            VStack(spacing: 10) {
                Button(action: { run.start() }) {
                    Text("Try Again").actionButtonStyle(.primary)
                }
                Button(action: didEditCode) {
                    Text("Change Code").actionButtonStyle(.secondary)
                }
            }
        case .searching:
            Button(action: { run.cancel(); didEditCode() }) {
                Text("Cancel").actionButtonStyle(.secondary)
            }
        case .succeeded:
            Button(action: didFinish) {
                Text("Done").actionButtonStyle(.primary)
            }
        case .idle, .pairing:
            EmptyView()
        }
    }
}

/// The transmitter, with the run's verdict on it: rings sweeping outward while
/// it is looked for, green or red once there is an answer. As G7SensorKit's
/// `G7SensorHero`, with the kit's own artwork.
struct SibionicsTransmitterHero: View {
    enum Outcome {
        case succeeded
        case failed
    }

    var isPulsing = false
    var outcome: Outcome?

    @Environment(\.guidanceColors) private var guidanceColors

    var body: some View {
        ZStack {
            if isPulsing {
                ForEach(0 ..< 2, id: \.self) { ring in
                    PulseRing(delay: Double(ring) * Self.pulseDuration / 2)
                }
            }

            if let color = outcomeColor {
                Circle()
                    .fill(color.opacity(0.15))
                    .frame(width: 176, height: 176)
            }

            Image(imageName: SibionicsSensorGeneration.eco2.imageName)
                .resizable()
                .scaledToFit()
                .frame(height: 118)
                .accessibilityHidden(true)

            if let outcome, let color = outcomeColor {
                Image(systemName: outcome == .succeeded ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.system(size: 36))
                    .foregroundColor(color)
                    .background(Circle().fill(Color(.systemBackground)).padding(5))
                    .offset(x: 54, y: 54)
            }
        }
        .frame(width: 190, height: 190)
    }

    /// Green is a literal: hosts map `guidanceColors.acceptable` to `.primary`
    /// (Trio does), which would leave a success mark black.
    private var outcomeColor: Color? {
        switch outcome {
        case .succeeded?: return .green
        case .failed?: return guidanceColors.critical
        case nil: return nil
        }
    }

    private static let pulseDuration: TimeInterval = 1.8

    /// Its own view with its own state, so the animation starts when the ring
    /// appears rather than when the screen did.
    private struct PulseRing: View {
        let delay: TimeInterval
        @State private var expanded = false

        var body: some View {
            Circle()
                .stroke(Color.accentColor.opacity(0.35), lineWidth: 3)
                .frame(width: 168, height: 168)
                .scaleEffect(expanded ? 1.12 : 0.88)
                .opacity(expanded ? 0 : 0.9)
                .onAppear {
                    withAnimation(
                        .easeOut(duration: SibionicsTransmitterHero.pulseDuration)
                            .repeatForever(autoreverses: false)
                            .delay(delay)
                    ) {
                        expanded = true
                    }
                }
        }
    }
}
