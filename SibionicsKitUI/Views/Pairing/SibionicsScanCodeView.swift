import AVFoundation
import LoopKitUI
import SibionicsKit
import SwiftUI

/// Asks how to give the transmitter's code, leading with the scan, as
/// G7SensorKit's `G7ScanCodeView` does for the applicator. A scan reads the
/// whole code, which names the transmitter exactly; typing its last four
/// characters is one tap away and arrives at the same search.
///
/// Both ways out sit at the bottom, within reach of a thumb.
struct SibionicsScanCodeView: View {
    var didScanCode: (_ connectionCode: String) -> Void
    var didChooseManualEntry: () -> Void

    @State private var showingScanner = false
    @State private var showingCameraDenied = false
    @State private var showingCameraBusy = false
    /// One scan is all this screen gives; a second would start a second search.
    @State private var hasScanned = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Image(systemName: "qrcode.viewfinder")
                        .font(.system(size: 76))
                        .foregroundColor(.accentColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)

                    Text("Scan the Transmitter")
                        .font(.title2)
                        .fontWeight(.semibold)

                    Text("The QR code on the transmitter, or on the box it came in, holds the transmitter's code.")
                        .fixedSize(horizontal: false, vertical: true)

                    Text("With the code, pairing looks for your transmitter and passes over every other one in range.")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding()
            }

            VStack(spacing: 10) {
                Button(action: scanTapped) {
                    Label("Scan Transmitter", systemImage: "qrcode.viewfinder")
                        .actionButtonStyle(.primary)
                }
                .disabled(hasScanned)

                Button(action: didChooseManualEntry) {
                    Text("Enter Code by Hand")
                        .actionButtonStyle(.secondary)
                }
            }
            .padding([.horizontal, .bottom])
        }
        // Coming back from the search ("Change Code", or Back) lands here again.
        .onAppear { hasScanned = false }
        .sheet(isPresented: $showingScanner) {
            NavigationView {
                SibionicsTransmitterScannerView { code in
                    showingScanner = false
                    guard !hasScanned else { return }
                    hasScanned = true
                    didScanCode(code)
                }
                .ignoresSafeArea()
                .navigationBarTitle(Text("Scan Transmitter"), displayMode: .inline)
                .navigationBarItems(trailing: Button("Cancel") { showingScanner = false })
            }
        }
        .alert("Camera Access Is Off", isPresented: $showingCameraDenied) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Allow camera access in Settings to scan the code on the transmitter, or type its last four characters instead.")
        }
        .alert("Camera Is Busy", isPresented: $showingCameraBusy) {} message: {
            Text("Another app is using the camera, or the phone needs a moment. Try again shortly, or enter the code by hand.")
        }
    }

    /// The scanner shows a blank view without camera access, so ask first.
    private func scanTapped() {
        guard !hasScanned else { return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            presentScanner()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if granted { presentScanner() } else { showingCameraDenied = true }
                }
            }
        default:
            showingCameraDenied = true
        }
    }

    private func presentScanner() {
        if SibionicsTransmitterScannerView.isAvailable {
            showingScanner = true
        } else {
            showingCameraBusy = true
        }
    }
}
