import LoopKitUI
import SibionicsKit
import SwiftUI

/// Collects the last four characters of the transmitter's code by typing, as
/// G7SensorKit's `G7EnterCodeView` does for its pairing code. The official app
/// asks for the same four characters; they are printed under the QR code.
struct SibionicsEnterCodeView: View {
    var didEnterCode: (_ code: String) -> Void

    @State private var code = ""

    private var isValid: Bool { SibionicsSensorGeneration.isValidEco2CodeSuffix(code) }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Enter the last four characters of the code on the transmitter. They are printed under its QR code, for example MZR1.")
                .fixedSize(horizontal: false, vertical: true)
                .foregroundColor(.secondary)

            SibionicsConnectionCodeField(code: $code) { didEnterCode($0) }

            Spacer()

            Button(action: { didEnterCode(code) }) {
                Text("Continue")
                    .actionButtonStyle(.primary)
            }
            .disabled(!isValid)
        }
        .padding()
    }
}
