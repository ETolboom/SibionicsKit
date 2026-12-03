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
    var onContinue: () -> Void

    @Environment(\.appName) private var appName

    var body: some View {
        VStack(alignment: .leading) {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        // Shown before the model is chosen, so both are pictured.
                        HStack(spacing: 24) {
                            Spacer()
                            ForEach([SibionicsSensorGeneration.eco2, .gs3], id: \.self) { generation in
                                Image(imageName: generation.imageName)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(height: 120)
                            }
                            Spacer()
                        }
                        .padding(.bottom, 10)
                        .accessibilityHidden(true)
                        Text("Before you begin")
                            .font(.title3)
                            .bold()
                        Text(String(
                            format: String(localized: "Apply your sensor, then pair it here. %@ reads glucose from the sensor directly and takes care of the alarms and alerts, so the Sibionics app is not needed."),
                            appName
                        ))
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            Spacer()

            VStack(spacing: 10) {
                Button(action: onContinue) {
                    Text("Continue")
                }
                .buttonStyle(ActionButtonStyle())
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
    }
}
