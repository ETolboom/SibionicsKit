import LoopKitUI
import SibionicsKit
import SwiftUI

/// First screen of onboarding: which Sibionics sensor this is. Laid out as
/// OmnipodKit's `PodTypeSelection`: a line of help, `CheckmarkListItem` rows
/// with the product pictured on the left (as `InsulinTypeChooser` does) and
/// the check on the right, and the confirm button pinned below. The choice is
/// stored on the manager and decides the rest of the flow.
struct SibionicsGenerationSelectionView: View {
    @State private var selection: SibionicsSensorGeneration
    var onConfirm: (SibionicsSensorGeneration) -> Void
    var onCancel: () -> Void

    @Environment(\.appName) private var appName
    @State private var showPlacement = false

    /// GS1 Eco first, then GS3.
    private static let order: [SibionicsSensorGeneration] = [.eco2, .gs3]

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
                    Text(String(
                        format: String(localized: "Select the Sibionics sensor to use with %@."),
                        appName
                    ))
                }
                Section {
                    ForEach(Self.order) { generation in
                        CheckmarkListItem(
                            title: Text(generation.title),
                            description: Text(Self.detail(generation)),
                            isSelected: Binding(
                                get: { selection == generation },
                                set: { isSelected in
                                    if isSelected { withAnimation { selection = generation } }
                                }
                            )
                        ) {
                            Image(imageName: generation.imageName)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 64, height: 64)
                                .padding(.trailing)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .buttonStyle(PlainButtonStyle()) // no row highlight on selection
            }
            .insetGroupedListStyle()

            VStack(spacing: 10) {
                // For the model selected above.
                Button {
                    showPlacement = true
                } label: {
                    Text("Placement Guide")
                        .actionButtonStyle(.secondary)
                }
                Button {
                    onConfirm(selection)
                } label: {
                    Text("Confirm")
                        .actionButtonStyle(.primary)
                }
            }
            .padding()
        }
        .sheet(isPresented: $showPlacement) {
            SibionicsSensorPlacementView(generation: selection)
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("Cancel", action: onCancel)
            }
        }
    }

    static func detail(_ generation: SibionicsSensorGeneration) -> String {
        switch generation {
        case .gs3: return "Paired by tapping the tag on the applicator."
        case .eco2: return "Paired with the code printed on the transmitter."
        }
    }
}

extension SibionicsSensorGeneration {
    /// The kit's artwork for this product line.
    var imageName: String {
        switch self {
        case .gs3: return "sensor"
        case .eco2: return "transmitter-eco"
        }
    }
}
