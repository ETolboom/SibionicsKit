import LoopKitUI
import SibionicsKit
import SwiftUI

/// First screen of onboarding: which Sibionics sensor this is. Laid out like
/// the insulin type picker (OmnipodKit's `InsulinTypeConfirmation`, LoopKit's
/// `InsulinTypeChooser`): `CheckmarkListItem` rows with the check on the right.
/// The choice is stored on the manager and decides the rest of the flow (NFC
/// and account id for a GS3, the printed connection code for a GS1 Eco).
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
        VStack {
            List {
                Section {
                    Text("Select the Sibionics sensor you are using. Pick the right one, or Trio will not be able to connect to it.")
                        .fixedSize(horizontal: false, vertical: true)
                }
                Section {
                    ForEach(SibionicsSensorGeneration.allCases) { generation in
                        CheckmarkListItem(
                            title: Text(generation.title),
                            description: Text(Self.detail(generation)),
                            isSelected: Binding(
                                get: { selection == generation },
                                set: { isSelected in
                                    if isSelected { withAnimation { selection = generation } }
                                }
                            )
                        )
                    }
                }
                .buttonStyle(PlainButtonStyle()) // no row highlight on selection
            }
            .insetGroupedListStyle()

            Button {
                onConfirm(selection)
            } label: {
                Text("Continue")
                    .actionButtonStyle(.primary)
                    .padding()
            }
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
        case .eco2: return "Identified by the code printed on the transmitter (starts with P). The trend arrow is calculated by Trio."
        }
    }
}
