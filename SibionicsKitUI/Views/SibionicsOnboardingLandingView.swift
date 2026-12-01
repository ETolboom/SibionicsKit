import LoopKitUI
import SibionicsKit
import SwiftUI

/// First screen of onboarding: what this is, the sensor, and the two things you
/// might want to do next.
///
/// Laid out like `SyaiOnboardingView`: the artwork and a short introduction in a
/// list, then the primary actions pinned to the bottom, secondary first and
/// primary last, with `ActionButtonStyle` supplying both.
struct SibionicsOnboardingLandingView: View {
    var generation: SibionicsSensorGeneration = .gs3
    var onShowPlacement: () -> Void
    var onContinue: () -> Void

    var body: some View {
        VStack(alignment: .leading) {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Spacer()
                            Image(imageName: "sensor")
                                .resizable()
                                .scaledToFit()
                                .frame(height: 150)
                                .padding(.bottom, 10)
                            Spacer()
                        }
                        Text("Before you begin")
                            .font(.title3)
                            .bold()
                        Text(Self.introduction(generation))
                            .fixedSize(horizontal: false, vertical: true)
                        if generation == .eco2 {
                            Text("Force-quit the Sibionics app first")
                                .font(.headline)
                            Text(
                                "A GS1 Eco talks to one app at a time. While the Sibionics app is open, even in the background, it keeps the connection and Trio cannot find the transmitter. Swipe the Sibionics app away in the app switcher before you continue."
                            )
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            Spacer()

            VStack(spacing: 10) {
                if generation == .gs3 {
                    Button(action: onShowPlacement) {
                        Text("Placement Guide")
                    }
                    .buttonStyle(ActionButtonStyle(.secondary))
                }

                Button(action: onContinue) {
                    Text("Continue")
                }
                .buttonStyle(ActionButtonStyle())
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
    }

    static func introduction(_ generation: SibionicsSensorGeneration) -> String {
        switch generation {
        case .gs3:
            return "Apply the sensor first, then connect to it here. A GS3 can connect to more than one device, but the official app may interfere with Trio, so we recommend keeping it closed while Trio is using it."
        case .eco2:
            return "Apply the sensor and start it with the Sibionics app first, then connect to the transmitter here. A GS1 Eco sends a glucose value only, with no trend arrow, and readings begin an hour after the sensor is started."
        }
    }
}
