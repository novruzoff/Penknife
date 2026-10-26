import CoreGraphics
import CoreImage
import Foundation
import ImageIO

/// Reads QR codes from still images with Core Image's QR detector.
public enum QRDecoder {
    /// Returns the text of every QR code found in `image`, in reading
    /// order: top to bottom, then left to right. Returns `[]` when the
    /// image contains no QR code.
    ///
    /// Codes whose content is not text are skipped.
    ///
    /// - Throws: ``QRDecoderError/detectorUnavailable`` when Core Image
    ///   cannot create the detector.
    public static func decode(_ image: CGImage) async throws -> [String] {
        guard let detector = CIDetector(
            ofType: CIDetectorTypeQRCode,
            context: nil,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh, CIDetectorMaxFeatureCount: 256]
        ) else { throw QRDecoderError.detectorUnavailable }

        let features = detector.features(in: CIImage(cgImage: image)).compactMap { $0 as? CIQRCodeFeature }

        // Core Image coordinates start at the bottom left, so a larger
        // maxY is higher in the image.
        return features
            .sorted { lhs, rhs in
                if abs(lhs.bounds.maxY - rhs.bounds.maxY) > 1 { return lhs.bounds.maxY > rhs.bounds.maxY }
                return lhs.bounds.minX < rhs.bounds.minX
            }
            .compactMap(\.messageString)
    }

    /// Decodes an image file's data (PNG, JPEG, HEIC and so on).
    ///
    /// - Throws: ``QRDecoderError/unreadableImage`` when the data is not an
    ///   image, or ``QRDecoderError/detectorUnavailable``.
    public static func decode(imageData data: Data) async throws -> [String] {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw QRDecoderError.unreadableImage }
        return try await decode(image)
    }
}

/// Errors thrown by ``QRDecoder``.
public enum QRDecoderError: Error, Equatable, LocalizedError {
    /// The data could not be read as an image.
    case unreadableImage
    /// Core Image could not create its QR detector.
    case detectorUnavailable

    public var errorDescription: String? {
        switch self {
        case .unreadableImage: "The image could not be read."
        case .detectorUnavailable: "QR code detection is not available on this device."
        }
    }
}
