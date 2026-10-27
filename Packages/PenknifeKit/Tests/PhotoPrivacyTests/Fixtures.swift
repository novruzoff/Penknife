import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

/// Builds test images in code with ImageIO. No binary fixtures or real
/// photos are used; every value below is made up.
enum Fixture {
    /// The image formats fixtures are written in.
    enum Format: String, CaseIterable, CustomTestStringConvertible, Sendable {
        case jpeg
        case png
        case heic

        var type: UTType {
            switch self {
            case .jpeg: .jpeg
            case .png: .png
            case .heic: .heic
            }
        }

        var fileExtension: String {
            switch self {
            case .jpeg: "jpg"
            case .png: "png"
            case .heic: "heic"
            }
        }

        var testDescription: String { rawValue }
    }

    // The fake metadata. The longitude is west, so the coordinate's sign
    // is checked too.
    static let latitude = 40.6892
    static let longitude = -74.0445
    static let make = "FakeCam"
    static let model = "Model X"
    static let lens = "FakeLens 50mm"
    static let date = "2024:05:01 10:00:00"
    static let software = "FakeEdit 1.0"
    static let orientation = 6
    static let profileName = "Display P3"

    /// Whether this runtime can write HEIC files. Some Simulator runtimes
    /// have no HEIC encoder.
    static let canEncodeHEIC: Bool = {
        let url = FileManager.default.temporaryDirectory.appending(path: "heic-probe-\(UUID().uuidString).heic")
        defer { try? FileManager.default.removeItem(at: url) }
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil) else {
            return false
        }
        CGImageDestinationAddImage(destination, makeImage(), nil)
        return CGImageDestinationFinalize(destination)
    }()

    /// A small Display P3 image with a gradient, so lossy encoders have
    /// real detail to work with.
    static func makeImage(width: Int = 48, height: Int = 32) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.displayP3)!
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        for x in 0..<width {
            for y in 0..<height {
                context.setFillColor(CGColor(
                    colorSpace: space,
                    components: [CGFloat(x) / CGFloat(width), CGFloat(y) / CGFloat(height), 0.5, 1]
                )!)
                context.fill(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
        return context.makeImage()!
    }

    /// Properties carrying every kind of metadata Photo Privacy handles.
    static var fullProperties: [CFString: Any] {
        [
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: abs(latitude),
                kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: abs(longitude),
                kCGImagePropertyGPSLongitudeRef: "W",
            ],
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFOrientation: orientation,
                kCGImagePropertyTIFFMake: make,
                kCGImagePropertyTIFFModel: model,
                kCGImagePropertyTIFFSoftware: software,
                kCGImagePropertyTIFFDateTime: date,
            ],
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifLensMake: "FakeLensCo",
                kCGImagePropertyExifLensModel: lens,
                kCGImagePropertyExifDateTimeOriginal: date,
                kCGImagePropertyExifUserComment: "A made-up comment",
            ],
            kCGImagePropertyIPTCDictionary: [
                kCGImagePropertyIPTCKeywords: ["made-up keyword"],
            ],
            kCGImagePropertyMakerAppleDictionary: [
                "8": [0.1, 0.2, 0.3],
            ],
            kCGImageDestinationLossyCompressionQuality: 0.9,
        ]
    }

    /// Writes a fixture in `format` to `directory` and returns its URL.
    ///
    /// - Parameter properties: The metadata to write; defaults to
    ///   ``fullProperties``.
    static func write(
        _ format: Format,
        named name: String = "Fixture",
        in directory: URL,
        properties: [CFString: Any] = fullProperties
    ) throws -> URL {
        let url = directory.appending(path: name).appendingPathExtension(format.fileExtension)
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, format.type.identifier as CFString, 1, nil) else {
            throw FixtureError.cannotEncode(format)
        }
        CGImageDestinationAddImage(destination, makeImage(), properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw FixtureError.cannotEncode(format)
        }
        return url
    }

    /// The property dictionary of the primary image in a file.
    static func properties(of url: URL) -> [CFString: Any] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return [:] }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        return CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
    }

    /// The paths of every XMP tag in the primary image of a file.
    static func xmpPaths(of url: URL) -> [String] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let metadata = CGImageSourceCopyMetadataAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), nil)
        else { return [] }
        var paths: [String] = []
        CGImageMetadataEnumerateTagsUsingBlock(metadata, nil, nil) { path, _ in
            paths.append(path as String)
            return true
        }
        return paths
    }

    /// The decoded pixels of the primary image of a file, exactly as the
    /// decoder produced them, with the bitmap layout that describes them.
    static func decodedPixels(of url: URL) -> (data: Data, bytesPerRow: Int, bitmapInfo: UInt32)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), nil),
              let data = image.dataProvider?.data
        else { return nil }
        return (data as Data, image.bytesPerRow, image.bitmapInfo.rawValue)
    }
}

enum FixtureError: Error {
    case cannotEncode(Fixture.Format)
}

/// Creates a fresh temporary directory, runs `body` with it and removes
/// it afterwards.
func withTemporaryDirectory<T>(_ body: (URL) async throws -> T) async throws -> T {
    let directory = FileManager.default.temporaryDirectory.appending(path: "PhotoPrivacyTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    return try await body(directory)
}
