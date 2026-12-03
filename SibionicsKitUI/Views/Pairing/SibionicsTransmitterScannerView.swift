import SibionicsKit
import SwiftUI
import VisionKit

/// Reads the code printed on a GS1 Eco transmitter, or on its box, with the
/// camera. The transmitter's QR carries the full connection code
/// (`P42607MZR1`), which is also the name it advertises, so a scan names the
/// transmitter exactly. Modelled on G7SensorKit's `G7PackageScannerView`.
struct SibionicsTransmitterScannerView: UIViewControllerRepresentable {
    var didScan: (_ connectionCode: String) -> Void

    /// Whether scanning can be offered at all: the hardware, and a host app
    /// that declares camera use (asking without `NSCameraUsageDescription`
    /// terminates the app). Holds for as long as the app runs.
    static var isSupported: Bool {
        DataScannerViewController.isSupported
            && Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") != nil
    }

    /// Whether the scanner can start right now (not while the camera is busy
    /// or the device too hot). Only worth asking at the moment of scanning.
    static var isAvailable: Bool {
        isSupported && DataScannerViewController.isAvailable
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            // The QR is what the transmitter carries; the box's code is not
            // known yet, so the other common 2D codes are read too.
            recognizedDataTypes: [.barcode(symbologies: [.qr, .dataMatrix, .aztec, .pdf417, .code128])],
            qualityLevel: .accurate,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context _: Context) {
        if !scanner.isScanning {
            try? scanner.startScanning()
        }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator _: Coordinator) {
        scanner.stopScanning()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(didScan: didScan)
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        private let didScan: (String) -> Void
        private var handled = false

        init(didScan: @escaping (String) -> Void) {
            self.didScan = didScan
        }

        /// Anything without a connection code in it is passed over in silence
        /// and scanning goes on; the way out is Cancel and typing the code.
        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems _: [RecognizedItem]) {
            guard !handled else { return }
            for item in addedItems {
                guard case let .barcode(barcode) = item,
                      let payload = barcode.payloadStringValue,
                      let code = SibionicsSensorGeneration.eco2ConnectionCode(inScanned: payload)
                else { continue }
                handled = true
                scanner.stopScanning()
                didScan(code)
                return
            }
        }
    }
}
