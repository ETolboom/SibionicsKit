import LoopKitUI
import SibionicsKit
import SwiftUI

/// First screen of onboarding: which Sibionics sensor this is. Modelled on
/// OmnipodKit's pod-type selection: the choice is stored on the manager and
/// decides the rest of the flow (NFC and account id for a GS3, the printed
/// connection code for a GS1 Eco).
struct SibionicsGenerationSelectionView: View {
    @State private var selection: SibionicsSensorGeneration
    var onConfirm: (SibionicsSensorGeneration) -> Void
    var onCancel: () -> Void

    init(
        initialValue: SibionicsSensorGeneration,
        onConfirm: @escaping (SibionicsSensorGeneration) -> Void,
        onCancel: @escaping () -> Void
    ) {
        _selection = State(initialValue: initialValue)
        self.onConfirm = onConfirm
        self.onCancel = onCancel
    }

    var body: some View {
        VStack(alignment: .leading) {
            List {
                Section {
                    Text("Select the Sibionics sensor you are using. Pick the right one, or Trio will not be able to connect to it.")
                        .fixedSize(horizontal: false, vertical: true)
                }
                Section {
                    ForEach(SibionicsSensorGeneration.allCases) { generation in
                        Button {
                            selection = generation
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(generation.title).foregroundColor(.primary)
                                    Text(Self.detail(generation))
                                        .font(.footnote)
                                        .foregroundColor(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer()
                                if selection == generation {
                                    Image(systemName: "checkmark").foregroundColor(.accentColor)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Button {
                onConfirm(selection)
            } label: {
                Text("Continue")
            }
            .buttonStyle(ActionButtonStyle())
            .padding()
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button("Cancel", action: onCancel)
            }
        }
    }

    static func detail(_ generation: SibionicsSensorGeneration) -> String {
        switch generation {
        case .gs3: return "Started with the applicator tag. Reports a trend arrow."
        case .eco2: return "Identified by the connection code printed on the transmitter (starts with P). Reports a value only: no trend arrow."
        }
    }
}
