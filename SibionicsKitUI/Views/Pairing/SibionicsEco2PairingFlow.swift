import SibionicsKit
import SwiftUI

/// GS1 Eco pairing after the app warning, as G7SensorKit's: scan the
/// transmitter's code (or type its last four characters), then a screen that
/// searches for that transmitter and pairs with it.
///
/// The steps switch inside one view, as the rest of this kit's onboarding
/// does, so the back button is this view's own.
struct SibionicsEco2PairingFlow: View {
    @ObservedObject var model: SibionicsCGMState
    /// Back to the step before (the app warning).
    var onBack: () -> Void
    var onFinish: () -> Void

    private enum Step: Equatable {
        case scan
        case enterCode
        case pairing
    }

    @State private var step: Step = Self.firstCodeStep
    /// Where "Change Code" returns to.
    @State private var entryStep: Step = Self.firstCodeStep

    /// Without a camera to scan with, the typed code is the only way.
    private static var firstCodeStep: Step {
        SibionicsTransmitterScannerView.isSupported ? .scan : .enterCode
    }
    @State private var run: SibionicsPairingRun?

    var body: some View {
        Group {
            switch step {
            case .scan:
                SibionicsScanCodeView(
                    didScanCode: { startPairing(code: $0, from: .scan) },
                    didChooseManualEntry: { withAnimation { step = .enterCode } }
                )
            case .enterCode:
                SibionicsEnterCodeView { startPairing(code: $0, from: .enterCode) }
            case .pairing:
                if let run {
                    SibionicsPairingView(
                        run: run,
                        didEditCode: { withAnimation { step = entryStep } },
                        didFinish: onFinish
                    )
                }
            }
        }
        .toolbar {
            // The search has its own Cancel and Change Code; a back button
            // there would leave a run going or a pairing half-reported.
            if step != .pairing {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(action: back) {
                        Image(systemName: "chevron.backward")
                            .fontWeight(.semibold)
                    }
                    .accessibilityLabel("Back")
                }
            }
        }
    }

    private func back() {
        withAnimation {
            if step == .enterCode, Self.firstCodeStep == .scan {
                step = .scan
            } else {
                onBack()
            }
        }
    }

    private func startPairing(code: String, from entry: Step) {
        entryStep = entry
        run = SibionicsPairingRun(code: code, model: model)
        withAnimation { step = .pairing }
    }
}
