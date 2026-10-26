import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

/// A QR code that can be shared with `ShareLink` as a PNG file.
struct QRCodePNG: Transferable {
    let string: String
    let correction: QRErrorCorrection

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { code in
            try QRCodeRenderer.pngData(for: code.string, correction: code.correction, moduleScale: 12)
        }
        .suggestedFileName("QR Code.png")
    }
}

/// A rendered QR code: a one-pixel-per-module image for display and a
/// high-resolution image for copying.
struct RenderedQRCode {
    let preview: CGImage
    let copyImage: UIImage

    /// Renders `string`; throws ``QRCodeRendererError``.
    init(string: String, correction: QRErrorCorrection) throws {
        preview = try QRCodeRenderer.cgImage(for: string, correction: correction, moduleScale: 1)
        copyImage = UIImage(cgImage: try QRCodeRenderer.cgImage(for: string, correction: correction, moduleScale: 12))
    }
}

/// Shows a QR code large and crisp: the one-pixel-per-module image is
/// scaled up without interpolation.
struct QRCodeImageView: View {
    let image: CGImage
    let accessibilityLabel: Text

    var body: some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .interpolation(.none)
            .scaledToFit()
            .frame(maxWidth: 280, maxHeight: 280)
            .frame(maxWidth: .infinity)
            .accessibilityElement()
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel(accessibilityLabel)
    }
}

extension QRPayload {
    /// A short name for the payload type, shown with scan results.
    var typeTitle: LocalizedStringKey {
        switch self {
        case .url: "Link"
        case .text: "Text"
        case .wifi: "Wi-Fi Network"
        case .contact: "Contact"
        }
    }

    /// What VoiceOver reads for a QR code holding this payload.
    var imageAccessibilityLabel: Text {
        switch self {
        case .url: Text("QR code for a link")
        case .text: Text("QR code for text")
        case .wifi: Text("QR code for a Wi-Fi network")
        case .contact: Text("QR code for a contact")
        }
    }
}

extension WiFiSecurity {
    /// The name shown in pickers and scan results.
    var title: LocalizedStringKey {
        switch self {
        case .wpa: "WPA/WPA2/WPA3"
        case .wep: "WEP"
        case .none: "None"
        }
    }
}

extension QRErrorCorrection {
    /// The name shown in the error-correction picker.
    var title: LocalizedStringKey {
        switch self {
        case .low: "Low (7%)"
        case .medium: "Medium (15%)"
        case .quartile: "Quartile (25%)"
        case .high: "High (30%)"
        }
    }
}
