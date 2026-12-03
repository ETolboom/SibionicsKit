import SibionicsKit
import SwiftUI

/// The last four characters of a GS1 Eco transmitter's printed connection code
/// (`MZR1` of `P42607MZR1`), typed into four boxes as G7SensorKit's
/// `G7EnterCodeView` does for its pairing code. The official app asks for the
/// same four characters to find the transmitter.
///
/// A hidden text field takes the typing; the boxes only show it. A complete,
/// valid code submits itself, since with the boxes full there is nothing left
/// to enter.
struct SibionicsConnectionCodeField: View {
    @Binding var code: String
    var onComplete: (String) -> Void

    @FocusState private var focused: Bool

    private static let boxSize: CGFloat = 60
    /// Outlasts the push onto this screen, so the keyboard is not laid out
    /// against a container with no width yet (the G7 view's lesson).
    private static let focusDelay: TimeInterval = 0.45

    var body: some View {
        ZStack {
            TextField("", text: $code)
                .focused($focused)
                .keyboardType(.asciiCapable)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .textContentType(.oneTimeCode)
                .foregroundColor(.clear)
                .accentColor(.clear)
                .opacity(0.02)
                .onChange(of: code) { _, newValue in
                    // Sanitising re-enters this handler; act on the second pass.
                    let sanitized = SibionicsSensorGeneration.normalizedEco2CodeSuffix(newValue)
                    guard sanitized == newValue else {
                        code = sanitized
                        return
                    }
                    submitIfComplete()
                }

            HStack(spacing: 12) {
                ForEach(0 ..< SibionicsSensorGeneration.eco2CodeSuffixLength, id: \.self) { index in
                    let characters = Array(code)
                    let character = index < characters.count ? String(characters[index]) : ""
                    let isActive = focused && index == characters.count

                    Text(character)
                        .font(.title.weight(.semibold).monospaced())
                        .frame(width: Self.boxSize, height: Self.boxSize)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.primary.opacity(0.12))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Color.accentColor, lineWidth: isActive ? 2 : 0)
                        )
                }
            }
            .frame(maxWidth: .infinity)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Connection code")
            .accessibilityValue(code.isEmpty ? "Empty" : code.map(String.init).joined(separator: " "))
        }
        .frame(height: Self.boxSize)
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .onAppear {
            guard code.isEmpty else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.focusDelay) { focused = true }
        }
    }

    private func submitIfComplete() {
        guard SibionicsSensorGeneration.isValidEco2CodeSuffix(code), focused else { return }
        focused = false
        let submitted = code
        // Lets the last box fill and the keyboard leave before the scan starts.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            guard code == submitted else { return }
            onComplete(submitted)
        }
    }
}
