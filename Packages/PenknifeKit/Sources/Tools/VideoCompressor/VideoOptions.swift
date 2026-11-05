import CoreGraphics
import Foundation
import PenknifeCore

/// Everything that decides how a video is compressed. Stored as JSON in
/// settings and in a job's options.
public struct VideoOptions: Sendable, Codable, Hashable {
    public enum Quality: String, Sendable, Codable, CaseIterable {
        case high, balanced, small

        /// Bits per pixel per frame for HEVC; H.264 needs about half as
        /// much again for the same look.
        var bitsPerPixel: Double {
            switch self {
            case .high: 0.08
            case .balanced: 0.05
            case .small: 0.03
            }
        }
    }

    public enum Resolution: String, Sendable, Codable, CaseIterable {
        case original, p1080, p720, p480

        /// The largest frame, landscape; portrait videos use it turned.
        var box: CGSize? {
            switch self {
            case .original: nil
            case .p1080: CGSize(width: 1920, height: 1080)
            case .p720: CGSize(width: 1280, height: 720)
            case .p480: CGSize(width: 854, height: 480)
            }
        }
    }

    public enum Codec: String, Sendable, Codable, CaseIterable {
        /// Smaller files; plays on Apple devices and most recent ones.
        case hevc
        /// Plays almost everywhere; larger files; no HDR.
        case h264
    }

    public var quality: Quality
    public var resolution: Resolution
    public var codec: Codec
    public var keepAudio: Bool
    /// Location and other personal details are removed unless this is
    /// turned off.
    public var removePersonalMetadata: Bool

    public init(quality: Quality = .balanced, resolution: Resolution = .p1080, codec: Codec = .hevc, keepAudio: Bool = true, removePersonalMetadata: Bool = true) {
        self.quality = quality
        self.resolution = resolution
        self.codec = codec
        self.keepAudio = keepAudio
        self.removePersonalMetadata = removePersonalMetadata
    }

    // MARK: - Sizes and bit rates

    /// The output frame for a video shown at `display` (upright): fitted
    /// in the resolution's box, never larger than the source, with even
    /// sides as encoders need.
    public func outputSize(for display: CGSize) -> CGSize {
        guard display.width > 0, display.height > 0 else { return display }
        var scale = 1.0
        if var box = resolution.box {
            if display.height > display.width { box = CGSize(width: box.height, height: box.width) }
            scale = min(1, box.width / display.width, box.height / display.height)
        }
        // Rounded down to even, so the result is never larger than the
        // source, even by a pixel.
        func even(_ value: CGFloat) -> CGFloat { max(2, (value / 2).rounded(.down) * 2) }
        return CGSize(width: even(display.width * scale), height: even(display.height * scale))
    }

    /// The video bit rate for `size` at `frameRate`, never above the
    /// source's own rate (re-encoding at a higher rate only adds bytes).
    public func videoBitRate(for size: CGSize, frameRate: Double, sourceBitRate: Double?) -> Double {
        let fps = frameRate > 0 ? min(frameRate, 120) : 30
        let factor = codec == .h264 ? 1.5 : 1
        var rate = quality.bitsPerPixel * factor * size.width * size.height * fps
        if let sourceBitRate, sourceBitRate > 0 { rate = min(rate, sourceBitRate) }
        return max(rate, 100_000)
    }

    /// The expected output size in bytes, from the bit rates and duration
    /// plus about 2% for the container. A guide, not a promise: encoders
    /// spend fewer bits on still scenes and more on busy ones.
    public func estimatedBytes(for info: VideoInfo) -> Int {
        let size = outputSize(for: info.displaySize)
        let video = videoBitRate(for: size, frameRate: info.frameRate, sourceBitRate: info.videoBitRate)
        let audio = keepAudio && info.hasAudio ? (info.audioBitRate ?? 128_000) : 0
        return Int((video + audio) * info.duration / 8 * 1.02)
    }

    // MARK: - ToolOptions

    public static let toolOptionsKey = "video"

    public var toolOptions: ToolOptions {
        let json = (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) }
        return ToolOptions(json.map { [Self.toolOptionsKey: $0] } ?? [:])
    }

    public init(_ toolOptions: ToolOptions) {
        self = toolOptions[Self.toolOptionsKey]
            .flatMap { $0.data(using: .utf8) }
            .flatMap { try? JSONDecoder().decode(VideoOptions.self, from: $0) } ?? VideoOptions()
    }
}

/// Video Compressor's stored settings.
public enum VideoCompressorSettings {
    public static let optionsKey = SettingKey<VideoOptions>("penknife.videoCompressor.options", default: VideoOptions())
}
