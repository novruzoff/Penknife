import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// How much of a QR code can be damaged and still scan. Higher levels
/// make the code denser for the same content.
public enum QRErrorCorrection: String, Sendable, Hashable, CaseIterable {
    /// Recovers about 7% of the code.
    case low
    /// Recovers about 15% of the code.
    case medium
    /// Recovers about 25% of the code.
    case quartile
    /// Recovers about 30% of the code.
    case high

    /// The value Core Image's QR generator expects.
    var coreImageLevel: String {
        switch self {
        case .low: "L"
        case .medium: "M"
        case .quartile: "Q"
        case .high: "H"
        }
    }
}

/// Errors thrown by ``QRCodeRenderer``.
public enum QRCodeRendererError: Error, Equatable, LocalizedError {
    /// The content does not fit in a QR code at the chosen error correction.
    case payloadTooLong
    /// The module scale was less than 1.
    case invalidModuleScale(Int)
    /// Core Image or ImageIO could not produce the image.
    case renderingFailed

    public var errorDescription: String? {
        switch self {
        case .payloadTooLong:
            "This content is too long for a QR code. Shorten it or lower the error correction."
        case .invalidModuleScale(let scale):
            "The module scale must be at least 1, but was \(scale)."
        case .renderingFailed:
            "The QR code could not be drawn."
        }
    }
}

/// Draws QR codes as black-on-white images with crisp square modules.
public enum QRCodeRenderer {
    /// White modules added on each side, on top of Core Image's own margin,
    /// so the code keeps a quiet zone when placed on dark backgrounds.
    private static let extraQuietZone = 3

    /// Renders `string` as a QR code.
    ///
    /// The string is encoded as UTF-8. Each module is drawn as a
    /// `moduleScale` by `moduleScale` pixel square, scaled with
    /// nearest-neighbor sampling so edges stay sharp.
    ///
    /// - Throws: ``QRCodeRendererError``.
    public static func cgImage(
        for string: String,
        correction: QRErrorCorrection = .medium,
        moduleScale: Int = 10
    ) throws -> CGImage {
        guard moduleScale >= 1 else { throw QRCodeRendererError.invalidModuleScale(moduleScale) }

        // Generate the code at one pixel per module. Core Image returns no
        // image when the content is over the QR capacity.
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = correction.coreImageLevel
        guard let output = filter.outputImage else { throw QRCodeRendererError.payloadTooLong }

        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let modules = context.createCGImage(output, from: output.extent) else {
            throw QRCodeRendererError.renderingFailed
        }

        // Scale up into a white square canvas with interpolation turned
        // off, so every module stays a sharp block.
        let side = (modules.width + extraQuietZone * 2) * moduleScale
        guard let canvas = CGContext(
            data: nil,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { throw QRCodeRendererError.renderingFailed }

        canvas.interpolationQuality = .none
        canvas.setFillColor(gray: 1, alpha: 1)
        canvas.fill(CGRect(x: 0, y: 0, width: side, height: side))
        let inset = CGFloat(extraQuietZone * moduleScale)
        let codeSide = CGFloat(modules.width * moduleScale)
        canvas.draw(modules, in: CGRect(x: inset, y: inset, width: codeSide, height: codeSide))

        guard let image = canvas.makeImage() else { throw QRCodeRendererError.renderingFailed }
        return image
    }

    /// Renders `string` as a QR code and encodes it as PNG, for sharing and
    /// writing to files.
    ///
    /// - Throws: ``QRCodeRendererError``.
    public static func pngData(
        for string: String,
        correction: QRErrorCorrection = .medium,
        moduleScale: Int = 10
    ) throws -> Data {
        let image = try cgImage(for: string, correction: correction, moduleScale: moduleScale)
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw QRCodeRendererError.renderingFailed
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw QRCodeRendererError.renderingFailed }
        return data as Data
    }
}
