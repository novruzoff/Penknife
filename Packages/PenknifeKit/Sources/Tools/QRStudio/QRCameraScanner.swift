import SwiftUI
import VisionKit

/// VisionKit's live data scanner, limited to QR codes.
///
/// Calls `onScan` once with the text of the first QR code it recognizes.
/// Check ``isSupported`` and ``isAvailable`` before showing it: it needs supported
/// hardware and camera access, and is never supported in the Simulator.
@MainActor
struct QRCameraScanner: UIViewControllerRepresentable {
    let onScan: (String) -> Void

    /// Whether this device has scanner hardware.
    static var isSupported: Bool { DataScannerViewController.isSupported }

    /// Whether the scanner can run now; `false` when camera access is
    /// denied or restricted.
    static var isAvailable: Bool { DataScannerViewController.isAvailable }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        // Scanning can only start once the view is on screen.
        if !scanner.isScanning {
            try? scanner.startScanning()
        }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onScan: onScan)
    }

    /// Forwards the first recognized QR payload, then ignores the rest.
    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        private let onScan: (String) -> Void
        private var hasScanned = false

        init(onScan: @escaping (String) -> Void) {
            self.onScan = onScan
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in addedItems {
                guard !hasScanned, case .barcode(let barcode) = item, let payload = barcode.payloadStringValue else { continue }
                hasScanned = true
                onScan(payload)
            }
        }
    }
}
