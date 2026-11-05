import CoreTransferable
import PenknifeUI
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
            // Sized from the visible container rather than a fixed width:
            // about three quarters of its width, and never taller than
            // about 40% of its height, so it stays on screen in landscape.
            .containerRelativeFrame([.horizontal, .vertical]) { length, axis in
                axis == .horizontal ? length * 0.75 : length * 0.4
            }
            .frame(maxWidth: .infinity)
            // On a folding display, never straddle the fold.
            .keepsClearOfReservedRegions()
            .accessibilityElement()
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel(accessibilityLabel)
    }
}

extension QRPayload {
    /// A short name for the payload type, shown with scan results.
    var typeTitle: LocalizedStringResource {
        switch self {
        case .url: LocalizedStringResource("Link", bundle: .module)
        case .text: LocalizedStringResource("Text", bundle: .module)
        case .wifi: LocalizedStringResource("Wi-Fi Network", bundle: .module)
        case .contact: LocalizedStringResource("Contact", bundle: .module)
        }
    }

    /// What VoiceOver reads for a QR code holding this payload.
    var imageAccessibilityLabel: Text {
        switch self {
        case .url: Text("QR code for a link", bundle: .module)
        case .text: Text("QR code for text", bundle: .module)
        case .wifi: Text("QR code for a Wi-Fi network", bundle: .module)
        case .contact: Text("QR code for a contact", bundle: .module)
        }
    }
}

extension WiFiSecurity {
    /// The name shown in pickers and scan results.
    var title: LocalizedStringResource {
        switch self {
        case .wpa: LocalizedStringResource("WPA/WPA2/WPA3", bundle: .module)
        case .wep: LocalizedStringResource("WEP", bundle: .module)
        case .none: LocalizedStringResource("None", bundle: .module)
        }
    }
}

extension QRErrorCorrection {
    /// The name shown in the error-correction picker.
    var title: LocalizedStringResource {
        switch self {
        case .low: LocalizedStringResource("Low (7%)", bundle: .module)
        case .medium: LocalizedStringResource("Medium (15%)", bundle: .module)
        case .quartile: LocalizedStringResource("Quartile (25%)", bundle: .module)
        case .high: LocalizedStringResource("High (30%)", bundle: .module)
        }
    }
}
