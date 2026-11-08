import CoreGraphics
import Foundation
import ImageIO
import PenknifeCore

/// Errors from reading an image for sampling.
public enum PixelSamplerError: Error, Equatable, LocalizedError {
    case unreadableFile(name: String)
    case notAnImage(name: String)

    public var errorDescription: String? {
        switch self {
        case .unreadableFile(let name): String(localized: "\"\(name)\" could not be opened.", bundle: .module)
        case .notAnImage(let name): String(localized: "\"\(name)\" is not an image Penknife can read.", bundle: .module)
        }
    }
}

/// An image decoded once into memory so colors can be read from its
/// pixels.
///
/// The bitmap is 8-bit RGBA in the image's own color space when that is
/// sRGB or Display P3, so a sampled pixel is the file's value, unchanged.
/// Other RGB spaces (Adobe RGB, ProPhoto) and gray or CMYK images are
/// converted by Core Graphics into Display P3, which holds sRGB and most
/// photo spaces; ``convertedFrom`` names the original.
///
/// Images larger than ``maxPixels`` are decoded at a power-of-two
/// reduction (1/2, 1/4...) so the bitmap fits; ImageIO decodes those
/// subsampled. ``scale`` says so, and the screen states it, since a
/// reduced pixel averages several original ones.
///
/// Memory: one bitmap is kept. The pixels are read from it, and the
/// full-size image used for the magnifier (``loupeImage(around:pixels:)``)
/// is drawn straight from the same bytes. The image shown on screen,
/// ``displayImage``, is that same image when its long edge is at most
/// ``displayMaxLongEdge``, otherwise a screen-sized copy. Before, the
/// decoded image was kept beside a second full copy of its pixels, which
/// in the share sheet went past the extension's memory limit for a
/// 12 MP camera photo.
public final class PixelSampler: Sendable {
    /// The largest bitmap decoded by the Color Picker engine in the app:
    /// 48 MP at 4 bytes a pixel is 192 MB, too much to keep, so photos
    /// over 24 MP are reduced.
    public static let appMaxPixels = 24_000_000

    /// The engine's limit in the share extension, matching Image Tools'.
    public static let shareExtensionMaxPixels = 16_000_000

    /// The in-app Color Picker screen's limit: a 12 MP iPhone photo
    /// (4032 × 3024, 12.19 MP) is kept at full size, a 48 MP one is halved
    /// to the same size. About 49 MB of pixels plus an about 12 MB display
    /// copy.
    public static let appScreenMaxPixels = 12_500_000

    /// The share sheet's Color Picker screen's limit, far below the app's:
    /// the extension is ended above about 120 MB. 12 and 48 MP photos are
    /// read at a quarter or an eighth of their size, about 3 MP, 12 MB.
    public static let shareSheetMaxPixels = 4_000_000

    /// The longest edge of the image shown on screen; a larger bitmap is
    /// shown from a reduced copy.
    public static let displayMaxLongEdge = 2048

    /// The bitmap's size, upright.
    public let width: Int
    public let height: Int
    /// The original image's size, upright.
    public let originalWidth: Int
    public let originalHeight: Int
    /// The bitmap's space.
    public let space: RGBSpace
    /// The original color space's name when it was converted, e.g.
    /// "Adobe RGB (1998)"; `nil` when pixels are the file's own values.
    public let convertedFrom: String?
    /// The image to show: at most ``displayMaxLongEdge`` on its long edge.
    public let displayImage: CGImage
    /// The full bitmap as an image, drawn from ``storage`` without a copy.
    private let fullImage: CGImage
    /// RGBA bytes, premultiplied, row by row: the one bitmap.
    private let storage: PixelStorage
    private let bytesPerRow: Int

    /// The bytes of bitmap data this sampler keeps: the pixels, plus the
    /// display copy when the bitmap is larger than the screen needs.
    public let bitmapByteCount: Int

    /// The fraction of the original size the bitmap has: 1, 1/2, 1/4...
    public var scale: Double { Double(width) / Double(originalWidth) }

    /// Decodes the image at `url`, upright.
    ///
    /// - Parameter maxPixels: The largest bitmap to decode.
    /// - Throws: ``PixelSamplerError``.
    public init(contentsOf url: URL, maxPixels: Int = PixelSampler.appMaxPixels) throws {
        let name = url.lastPathComponent
        switch InputFileCheck.problem(at: url) {
        case .unreadable: throw PixelSamplerError.unreadableFile(name: name)
        case .empty: throw PixelSamplerError.notAnImage(name: name)
        case nil: break
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0
        else { throw PixelSamplerError.notAnImage(name: name) }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
        guard let rawWidth = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let rawHeight = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              rawWidth > 0, rawHeight > 0
        else { throw PixelSamplerError.notAnImage(name: name) }
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        let rotated = (5...8).contains(orientation)
        let fullWidth = rotated ? rawHeight : rawWidth
        let fullHeight = rotated ? rawWidth : rawHeight

        // The smallest power-of-two reduction that fits the budget.
        var divisor = 1
        while (fullWidth / divisor) * (fullHeight / divisor) > maxPixels, divisor < 64 { divisor *= 2 }
        let longEdge = max(1, max(fullWidth, fullHeight) / divisor)

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longEdge,
            kCGImageSourceShouldCache: false,
        ]
        guard let decoded = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else {
            throw PixelSamplerError.notAnImage(name: name)
        }

        let sourceSpace = decoded.colorSpace
        let sourceName = sourceSpace?.name as String?
        let space: RGBSpace
        let target: CGColorSpace
        if sourceName == CGColorSpace.sRGB as String {
            space = .sRGB
            target = CGColorSpace(name: CGColorSpace.sRGB)!
        } else {
            // Display P3, or converted into it.
            space = .displayP3
            target = CGColorSpace(name: CGColorSpace.displayP3)!
        }
        let converted = sourceName != CGColorSpace.sRGB as String && sourceName != CGColorSpace.displayP3 as String

        let width = decoded.width, height = decoded.height
        let bytesPerRow = width * 4
        let storage = PixelStorage(byteCount: bytesPerRow * height)
        guard let context = CGContext(
            data: storage.bytes, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: bytesPerRow, space: target,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw PixelSamplerError.notAnImage(name: name) }
        // No interpolation: the bitmap has the decode's exact size.
        context.interpolationQuality = .none
        context.draw(decoded, in: CGRect(x: 0, y: 0, width: width, height: height))

        // The same bytes as an image; the decoded one is released here.
        guard let fullImage = storage.image(width: width, height: height, bytesPerRow: bytesPerRow, space: target) else {
            throw PixelSamplerError.notAnImage(name: name)
        }
        let displayImage = Self.reduced(fullImage, longEdge: Self.displayMaxLongEdge, space: target) ?? fullImage

        self.width = width
        self.height = height
        self.originalWidth = fullWidth
        self.originalHeight = fullHeight
        self.space = space
        self.convertedFrom = converted ? Self.displayName(of: sourceSpace) : nil
        self.fullImage = fullImage
        self.displayImage = displayImage
        self.storage = storage
        self.bytesPerRow = bytesPerRow
        self.bitmapByteCount = storage.byteCount + (displayImage === fullImage ? 0 : displayImage.bytesPerRow * displayImage.height)
    }

    /// A copy of `image` whose long edge is `longEdge`, or `nil` when the
    /// image is no larger than that.
    private static func reduced(_ image: CGImage, longEdge: Int, space: CGColorSpace) -> CGImage? {
        let long = max(image.width, image.height)
        guard long > longEdge else { return nil }
        let scale = Double(longEdge) / Double(long)
        let width = max(1, Int((Double(image.width) * scale).rounded()))
        let height = max(1, Int((Double(image.height) * scale).rounded()))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// The `pixels` × `pixels` square of the full bitmap around the point,
    /// for the magnifier; drawn from the bitmap without copying it.
    public func loupeImage(around point: CGPoint, pixels: Int) -> CGImage? {
        let (x, y) = pixelCoordinate(atFraction: point)
        let half = pixels / 2
        return fullImage.cropping(to: CGRect(x: x - half, y: y - half, width: pixels, height: pixels))
    }

    private static func displayName(of space: CGColorSpace?) -> String {
        guard let space else { return String(localized: "an unknown color space", bundle: .module) }
        if let name = space.name { return String(name).replacingOccurrences(of: "kCGColorSpace", with: "") }
        switch space.model {
        case .monochrome: return String(localized: "Grayscale", bundle: .module)
        case .cmyk: return String(localized: "CMYK", bundle: .module)
        default: return String(localized: "an embedded color profile", bundle: .module)
        }
    }

    /// The color of the pixel at (`x`, `y`) of the bitmap, counted from the
    /// top left; coordinates outside are clamped to the edge.
    ///
    /// - Parameter averaging: When true, the mean of the 3 × 3 pixels
    ///   around it (fewer at an edge), averaged in linear light so a mix
    ///   of light and dark pixels gives the color the eye sees.
    public func color(x: Int, y: Int, averaging: Bool = false) -> ColorValue {
        let cx = min(max(x, 0), width - 1), cy = min(max(y, 0), height - 1)
        guard averaging else { return pixel(cx, cy) }
        var sums = (0.0, 0.0, 0.0, 0.0)
        var count = 0.0
        for dy in -1...1 {
            for dx in -1...1 {
                let px = cx + dx, py = cy + dy
                guard (0..<width).contains(px), (0..<height).contains(py) else { continue }
                let value = pixel(px, py)
                sums.0 += ColorConversion.linearize(value.red)
                sums.1 += ColorConversion.linearize(value.green)
                sums.2 += ColorConversion.linearize(value.blue)
                sums.3 += value.alpha
                count += 1
            }
        }
        return ColorValue(
            space,
            red: ColorConversion.encode(sums.0 / count),
            green: ColorConversion.encode(sums.1 / count),
            blue: ColorConversion.encode(sums.2 / count),
            alpha: sums.3 / count
        )
    }

    /// The color at a point given as fractions (0...1) of the width and
    /// height, as a tap on the scaled image gives it.
    public func color(atFraction point: CGPoint, averaging: Bool = false) -> ColorValue {
        color(x: Int(point.x * Double(width)), y: Int(point.y * Double(height)), averaging: averaging)
    }

    /// The bitmap pixel at a fractional point.
    public func pixelCoordinate(atFraction point: CGPoint) -> (x: Int, y: Int) {
        (min(max(Int(point.x * Double(width)), 0), width - 1), min(max(Int(point.y * Double(height)), 0), height - 1))
    }

    private func pixel(_ x: Int, _ y: Int) -> ColorValue {
        let offset = y * bytesPerRow + x * 4
        return storage.withBytes { bytes in
            let r = Double(bytes[offset]), g = Double(bytes[offset + 1]), b = Double(bytes[offset + 2]), a = Double(bytes[offset + 3])
            // Undo premultiplication; a fully transparent pixel has no color.
            guard a > 0 else { return ColorValue(space, red: 0, green: 0, blue: 0, alpha: 0) }
            return ColorValue(space, red: min(r / a, 1), green: min(g / a, 1), blue: min(b / a, 1), alpha: a / 255)
        }
    }
}

/// The one bitmap of a ``PixelSampler``: memory it owns, read as pixels and
/// shown as an image without copying. Written once, while the sampler is
/// made, and only read after that.
private final class PixelStorage: @unchecked Sendable {
    let bytes: UnsafeMutableRawPointer
    let byteCount: Int

    init(byteCount: Int) {
        self.byteCount = byteCount
        bytes = UnsafeMutableRawPointer.allocate(byteCount: max(byteCount, 1), alignment: 16)
        bytes.initializeMemory(as: UInt8.self, repeating: 0, count: byteCount)
    }

    deinit {
        bytes.deallocate()
    }

    func withBytes<T>(_ body: (UnsafeRawBufferPointer) -> T) -> T {
        body(UnsafeRawBufferPointer(start: bytes, count: byteCount))
    }

    /// An image over these bytes. The image keeps the storage alive, so it
    /// can outlive the sampler, e.g. while a view still shows it.
    func image(width: Int, height: Int, bytesPerRow: Int, space: CGColorSpace) -> CGImage? {
        let owner = Unmanaged.passRetained(self).toOpaque()
        guard let provider = CGDataProvider(dataInfo: owner, data: bytes, size: byteCount, releaseData: { info, _, _ in
            if let info { Unmanaged<PixelStorage>.fromOpaque(info).release() }
        }) else {
            Unmanaged<PixelStorage>.fromOpaque(owner).release()
            return nil
        }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bytesPerRow,
            space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )
    }
}
