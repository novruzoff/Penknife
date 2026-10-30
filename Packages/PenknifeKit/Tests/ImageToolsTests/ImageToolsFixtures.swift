import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

/// Builds test images in code with ImageIO; every value is made up.
enum ImageFixture {
    static let make = "FakeCam"
    static let latitude = 40.6892
    static let city = "Faketown"

    /// Whether this runtime can write HEIC; some Simulator runtimes cannot.
    static let canEncodeHEIC: Bool = {
        let url = FileManager.default.temporaryDirectory.appending(path: "heic-probe-\(UUID().uuidString).heic")
        defer { try? FileManager.default.removeItem(at: url) }
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil) else {
            return false
        }
        CGImageDestinationAddImage(destination, image(width: 16, height: 16), nil)
        return CGImageDestinationFinalize(destination)
    }()

    /// A Display P3 image with detail everywhere (a two-axis gradient and
    /// a pattern), so lossy encoders have something to compress. The left
    /// eighth is pure blue, so tests can find where it ends up.
    static func image(width: Int, height: Int, alpha: Bool = false) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.displayP3)!
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        for x in 0..<width {
            for y in 0..<height {
                let pattern = CGFloat((x * 7 + y * 13) % 17) / 17
                context.setFillColor(CGColor(
                    colorSpace: space,
                    components: [CGFloat(x) / CGFloat(width), CGFloat(y) / CGFloat(height), pattern, 1]
                )!)
                context.fill(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
        context.setFillColor(CGColor(colorSpace: space, components: [0, 0, 1, 1])!)
        context.fill(CGRect(x: 0, y: 0, width: max(1, width / 8), height: height))
        if alpha {
            // The right half is fully transparent.
            context.clear(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        }
        return context.makeImage()!
    }

    /// GPS, camera, IPTC place and maker-note metadata.
    static var richProperties: [CFString: Any] {
        [
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: latitude,
                kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 74.0445,
                kCGImagePropertyGPSLongitudeRef: "W",
            ],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: make, kCGImagePropertyTIFFModel: "Model X"],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2024:05:01 10:00:00"],
            kCGImagePropertyIPTCDictionary: [kCGImagePropertyIPTCCity: city, kCGImagePropertyIPTCKeywords: ["made-up"]],
            kCGImagePropertyMakerAppleDictionary: ["8": [0.1, 0.2, 0.3]],
        ]
    }

    /// Writes an image and returns its URL.
    static func write(
        _ type: UTType,
        named name: String = "Photo",
        width: Int = 400,
        height: Int = 200,
        alpha: Bool = false,
        properties: [CFString: Any] = [:],
        depthWithGPS: Bool = false,
        in directory: URL
    ) throws -> URL {
        let fileExtension = type == .jpeg ? "jpg" : (type.preferredFilenameExtension ?? "img")
        let url = directory.appending(path: name).appendingPathExtension(fileExtension)
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
            throw FixtureError.cannotEncode
        }
        var options = properties
        options[kCGImageDestinationLossyCompressionQuality] = 0.9
        CGImageDestinationAddImage(destination, image(width: width, height: height, alpha: alpha), options as CFDictionary)
        if depthWithGPS {
            // A Float32 depth map whose own metadata records a position.
            let metadata = CGImageMetadataCreateMutable()
            CGImageMetadataSetValueWithPath(metadata, nil, "exif:GPSLatitude" as CFString, "40.6892" as CFString)
            let data = [Float32](repeating: 1.5, count: 16 * 12).withUnsafeBytes { Data($0) }
            CGImageDestinationAddAuxiliaryDataInfo(destination, kCGImageAuxiliaryDataTypeDepth, [
                kCGImageAuxiliaryDataInfoData: data,
                kCGImageAuxiliaryDataInfoDataDescription: [
                    kCGImagePropertyWidth: 16, kCGImagePropertyHeight: 12,
                    kCGImagePropertyBytesPerRow: 64, kCGImagePropertyPixelFormat: 0x6664_6570, // 'fdep'
                ],
                kCGImageAuxiliaryDataInfoMetadata: metadata,
            ] as CFDictionary)
        }
        guard CGImageDestinationFinalize(destination) else { throw FixtureError.cannotEncode }
        return url
    }

    /// The primary image's properties.
    static func properties(of url: URL) -> [CFString: Any] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return [:] }
        return CGImageSourceCopyPropertiesAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), nil) as? [CFString: Any] ?? [:]
    }

    /// The RGBA bytes of the primary image, top row first, in sRGB.
    static func pixels(of url: URL) -> (width: Int, height: Int, bytes: [UInt8])? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), nil)
        else { return nil }
        let width = image.width, height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? (width, height, bytes) : nil
    }
}

enum FixtureError: Error {
    case cannotEncode
}

let heicTrait = ConditionTrait.enabled(
    if: ImageFixture.canEncodeHEIC,
    "This Simulator runtime cannot encode HEIC, so HEIC fixtures cannot be built."
)

/// Creates a fresh temporary directory, runs `body` with it and removes it.
func withTemporaryDirectory<T>(_ body: (URL) async throws -> T) async throws -> T {
    let directory = FileManager.default.temporaryDirectory.appending(path: "ImageToolsTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    return try await body(directory)
}
