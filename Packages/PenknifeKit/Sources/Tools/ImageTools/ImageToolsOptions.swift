import Foundation
import PenknifeCore

/// Everything that decides how Image Tools converts, resizes and
/// compresses a batch. One value covers the whole batch.
///
/// Stored as JSON (settings, ``ToolOptions``), so every case is Codable.
/// Decoded values can be out of range; read them through ``sanitized``.
public struct ImageToolsOptions: Sendable, Codable, Hashable {
    /// The format written.
    public enum Format: String, Sendable, Codable, CaseIterable {
        /// The source's own format when ImageIO can write it, otherwise
        /// JPEG.
        case original
        case jpeg
        case heic
        case png
    }

    /// How the output size is chosen. Images are never enlarged.
    public enum Resize: Sendable, Codable, Hashable {
        /// Keep the pixel size.
        case none
        /// Scale so the longer edge is at most this many pixels.
        case longEdge(Int)
        /// Scale both edges to this percentage, 1 to 100.
        case percent(Int)
        /// Scale to fit inside this box, keeping the aspect ratio.
        case fit(width: Int, height: Int)
    }

    /// How hard lossy formats are compressed. PNG is lossless and ignores
    /// both.
    public enum Compression: Sendable, Codable, Hashable {
        /// A fixed encoder quality from 0 (smallest) to 1 (best).
        case quality(Double)
        /// The highest quality whose file is at most this many bytes,
        /// found by binary search (see ``ImageProcessor/maxTargetEncodes``).
        case targetSize(bytes: Int)
    }

    public var format: Format
    public var resize: Resize
    public var compression: Compression
    /// Whether outputs leave out GPS position and place names, as
    /// ``LocationMetadata`` defines them. Checked on read-back with Photo
    /// Privacy's verified stripper.
    public var removeLocation: Bool

    /// The quality used when nothing else is chosen.
    public static let defaultQuality = 0.8

    /// The largest long edge or box side accepted, in pixels. Larger
    /// values are clamped; they would only ever mean "keep the size".
    public static let maxPixels = 16_384

    public init(
        format: Format = .original,
        resize: Resize = .none,
        compression: Compression = .quality(Self.defaultQuality),
        removeLocation: Bool = true
    ) {
        self.format = format
        self.resize = resize
        self.compression = compression
        self.removeLocation = removeLocation
    }

    /// A copy with every number clamped into its valid range, so stored or
    /// hand-built options can never ask for an impossible size or quality.
    public var sanitized: ImageToolsOptions {
        var copy = self
        func pixels(_ value: Int) -> Int { min(max(value, 1), Self.maxPixels) }
        switch resize {
        case .none: break
        case .longEdge(let edge): copy.resize = .longEdge(pixels(edge))
        case .percent(let percent): copy.resize = .percent(min(max(percent, 1), 100))
        case .fit(let width, let height): copy.resize = .fit(width: pixels(width), height: pixels(height))
        }
        switch compression {
        case .quality(let quality):
            copy.compression = .quality(quality.isFinite ? min(max(quality, 0), 1) : Self.defaultQuality)
        case .targetSize(let bytes):
            copy.compression = .targetSize(bytes: max(bytes, 1))
        }
        return copy
    }

    // MARK: - ToolOptions

    /// The ``ToolOptions`` key holding these options as JSON.
    public static let toolOptionsKey = "options"

    /// The options as a string-keyed bag for ``ImageToolsEngine``.
    public var toolOptions: ToolOptions {
        let json = (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) }
        return ToolOptions(json.map { [Self.toolOptionsKey: $0] } ?? [:])
    }

    /// Reads options from a bag; missing or unreadable JSON gives the
    /// defaults. The result is sanitized.
    public init(_ toolOptions: ToolOptions) {
        let decoded = toolOptions[Self.toolOptionsKey]
            .flatMap { $0.data(using: .utf8) }
            .flatMap { try? JSONDecoder().decode(ImageToolsOptions.self, from: $0) }
        self = (decoded ?? ImageToolsOptions()).sanitized
    }
}

/// An image's upright size in pixels.
public struct ImagePixelSize: Sendable, Hashable {
    public let width: Int
    public let height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    public var longEdge: Int { max(width, height) }
}

extension ImageToolsOptions.Resize {
    /// The output's long edge for an image of `size`. Never enlarges.
    func targetLongEdge(for size: ImagePixelSize) -> Int {
        let requested = requestedScale(width: size.width, height: size.height)
        return max(1, min(size.longEdge, Int((Double(size.longEdge) * min(requested, 1)).rounded())))
    }

    /// The pixels in the output for an image of `size`.
    func outputPixelCount(for size: ImagePixelSize) -> Int {
        let scale = Double(targetLongEdge(for: size)) / Double(size.longEdge)
        return Int((Double(size.width) * scale).rounded()) * Int((Double(size.height) * scale).rounded())
    }

    /// The scale this resize asks for, given the upright pixel size. It
    /// can be above 1 (an enlargement), which ``ImageProcessor`` refuses.
    func requestedScale(width: Int, height: Int) -> Double {
        let longEdge = Double(max(width, height))
        switch self {
        case .none:
            return 1
        case .longEdge(let edge):
            return Double(edge) / longEdge
        case .percent(let percent):
            return Double(percent) / 100
        case .fit(let boxWidth, let boxHeight):
            return min(Double(boxWidth) / Double(width), Double(boxHeight) / Double(height))
        }
    }
}
