import LoopKitUI
import SibionicsKit
import SwiftUI

/// How to apply a sensor, in the official app's own steps for the model:
/// six for a GS3, four for a GS1 Eco.
///
/// **GS1 Eco:** the wording is the GS1 Eco app's, from its `pair_sensor_step2…5`
/// strings (the steps after scanning, with the app's "Step n:" prefix left
/// off, since its step 1 is a scan this flow does elsewhere) and
/// `pair_transmitter_desc_battery_note`. The drawings are that app's
/// `ic_clean_skin`, `ic_prepare_your_sensor`, `ic_apply_your_sensor` and
/// `ic_snap_onto_transmitter`, copied as `eco_placement_step1…4`; they carry
/// no text. Same rule as below: verbatim, not paraphrased.
///
/// **GS3:**
///
/// **The wording is the manufacturer's, copied verbatim** from the official
/// app's localisation table — the `step_N_*` titles and their `step_N_guide_*`
/// tips and notices, plus `wipe_upper_arm_with_alcohol_and_dry` and
/// `gently_pull_sensor_applicator`. Where that table has a typo ("Unsrew") it is
/// reproduced rather than corrected, so the guide says what the vendor's guide
/// says. Keep it that way when editing: these are instructions for a medical
/// device, and paraphrasing them invents risk.
///
/// The illustrations are the official app's own `img_apply_sensor1…6`, copied
/// into this kit's asset catalog as `placement_step1…6`. They are the
/// manufacturer's drawings of its own product, not artwork authored here.
///
/// Structure follows `SyaiSensorPlacementView`: one card per step in a pager,
/// dot indicators, Back/Next/Done pinned in the footer.
struct SibionicsSensorPlacementView: View {
    var generation: SibionicsSensorGeneration = .gs3

    @Environment(\.dismiss) private var dismiss

    @State private var step = 0
    private var stepCount: Int { generation == .eco2 ? 4 : 6 }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TabView(selection: $step) {
                    ForEach(0 ..< stepCount, id: \.self) { index in
                        ScrollView {
                            if generation == .eco2 {
                                ecoStepView(index + 1).padding()
                            } else {
                                stepView(index + 1).padding()
                            }
                        }
                        .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                footer
            }
            .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Placement Guide")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder private func stepView(_ number: Int) -> some View {
        switch number {
        case 1:
            stepCard(
                number,
                Text("Step 1 Choose Sensor Site"),
                image: "placement_step1"
            ) {
                Text("Find this location on the back of your upper arm.")
                callout(.note, Text("Note")) {
                    bullet(Text("Avoid areas with wounds or skin irritation."))
                    bullet(Text("Note: Avoid areas with wounds or insulin injection site."))
                }
            }

        case 2:
            stepCard(
                number,
                Text("Step 2 Clean and Dry Site"),
                image: "placement_step2"
            ) {
                Text("Clean location with alcohol wipe and wait for skin to dry.")
                callout(.note, Text("Note")) {
                    bullet(Text("Wait for skin to dry completely so sensor will adhere properly."))
                }
            }

        case 3:
            stepCard(
                number,
                Text("Step 3 Unscrew Cap"),
                image: "placement_step3"
            ) {
                Text("Unsrew cap from Sensor Applicator.")
                callout(.caution, Text("Caution")) {
                    bullet(Text("Do not try to put cap back on as it may damage the sensor."))
                    bullet(Text("Do not touch inside as there is a needle."))
                }
            }

        case 4:
            stepCard(
                number,
                Text("Step 4 Use Applicator to Apply"),
                image: "placement_step4"
            ) {
                Text(
                    "Place Sensor Applicator over location site. Push down the button on top of the Applicator to release the sensor."
                )
                callout(.caution, Text("Caution")) {
                    bullet(
                        Text(
                            "Do NOT push down on the button before the Applicator is placed over the location site, or the sensor will be released early."
                        )
                    )
                }
            }

        case 5:
            stepCard(
                number,
                Text("Step 5 Remove Applicator"),
                image: "placement_step5"
            ) {
                Text("Gently pull the Sensor Applicator away from your body.")
            }

        default:
            stepCard(
                number,
                Text("Step 6 Rub Patch"),
                image: "placement_step6"
            ) {}
        }
    }

    @ViewBuilder private func ecoStepView(_ number: Int) -> some View {
        switch number {
        case 1:
            stepCard(number, Text("Clean the skin"), image: "eco_placement_step1") {
                Text("Find a soft, fleshy area on the back of your upper arm. Clean the application site with an alcohol pad and let it air dry.")
                callout(.caution, Text("Caution")) {
                    bullet(Text("For easier transmitter installation, the product must be inserted in a visible position."))
                }
            }

        case 2:
            stepCard(number, Text("Unpack your sensor"), image: "eco_placement_step2") {
                Text("Tear open the packaging to remove the applicator component pouch, and remove the base cap of the applicator component pouch downwards.")
            }

        case 3:
            stepCard(number, Text("Apply your sensor"), image: "eco_placement_step3") {
                Text("1. Remove the safety lock, position it vertically against your arm, and press the trigger button firmly. (*Keep the safety lock after removal to use it for battery extraction later.)")
                Text("2. Remove the applicator. The sensor is now applied. Press down on the edges of the adhesive to ensure it stays in place. (*Dispose of the applicator as medical waste.)")
            }

        default:
            stepCard(number, Text("Assemble with the paired transmitter"), image: "eco_placement_step4") {
                Text("1. Align the three-contact points of the sensor with those of the transmitter, ensuring the installation direction is correct.")
                Text("2. Insert the battery end of the transmitter into the sensor slot and press the other end of the transmitter to snap it into place. Check the transmitter; if it is securely fitted, the installation is successful. (*Ensure the transmitter is fully snapped into the sensor.)")
                callout(.note, Text("Note")) {
                    bullet(Text("*A brand-new battery must be used every time you replace the disposable sensor."))
                }
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                ForEach(0 ..< stepCount, id: \.self) { i in
                    Circle()
                        .fill(i == step ? Color.accentColor : Color.secondary.opacity(0.3))
                        .frame(width: 7, height: 7)
                }
            }

            HStack(spacing: 12) {
                if step > 0 {
                    Button {
                        withAnimation { step -= 1 }
                    } label: {
                        Text("Back")
                    }
                    .buttonStyle(ActionButtonStyle(.secondary))
                }

                if step < stepCount - 1 {
                    Button {
                        withAnimation { step += 1 }
                    } label: {
                        Text("Next")
                    }
                    .buttonStyle(ActionButtonStyle())
                } else {
                    Button {
                        dismiss()
                    } label: {
                        Text("Done")
                    }
                    .buttonStyle(ActionButtonStyle())
                }
            }
        }
        .padding(.horizontal)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private func stepCard<Content: View>(
        _ number: Int,
        _ title: Text,
        image: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Text(verbatim: "\(number)")
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.accentColor))
                title
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Image(imageName: image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity)
                .frame(maxHeight: 200)
                .background(Color(UIColor.systemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            content()
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private enum CalloutKind {
        case note
        case caution

        var systemImage: String {
            switch self {
            case .note: return "info.circle.fill"
            case .caution: return "exclamationmark.triangle.fill"
            }
        }

        var color: Color {
            switch self {
            case .note: return .accentColor
            case .caution: return .orange
            }
        }
    }

    private func callout<Content: View>(
        _ kind: CalloutKind,
        _ title: Text,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                title.font(.subheadline.weight(.semibold))
            } icon: {
                Image(systemName: kind.systemImage)
            }
            .foregroundColor(kind.color)

            VStack(alignment: .leading, spacing: 6) {
                content()
            }
            .font(.footnote)
            .foregroundColor(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(kind.color.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func bullet(_ text: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: "•")
            text
            Spacer(minLength: 0)
        }
    }
}
