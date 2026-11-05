@preconcurrency import AVFoundation
import Foundation
import PenknifeCore

/// Errors from Video Compressor.
public enum VideoCompressorError: Error, Equatable, LocalizedError {
    case unreadableFile(name: String)
    case notAVideo(name: String)
    case couldNotWrite(name: String)
    case failed(String)
    case wrongInputs

    public var errorDescription: String? {
        switch self {
        case .unreadableFile(let name): String(localized: "\"\(name)\" could not be opened.", bundle: .module)
        case .notAVideo(let name): String(localized: "\"\(name)\" is not a video Penknife can read.", bundle: .module)
        case .couldNotWrite(let name): String(localized: "The compressed copy of \"\(name)\" could not be saved.", bundle: .module)
        case .failed(let detail): detail
        case .wrongInputs: String(localized: "Video Compressor needs one video.", bundle: .module)
        }
    }
}

/// What a video holds, read before compressing it.
public struct VideoInfo: Sendable, Equatable {
    public let url: URL
    /// In seconds.
    public let duration: Double
    /// The size as shown, after the track's rotation.
    public let displaySize: CGSize
    public let frameRate: Double
    /// Bits per second, as the file reports them.
    public let videoBitRate: Double?
    public let audioBitRate: Double?
    public let hasAudio: Bool
    /// HDR (HLG or PQ) video.
    public let isHDR: Bool
    public let byteSize: Int

    /// Reads `url`.
    ///
    /// - Throws: ``VideoCompressorError``.
    public static func load(_ url: URL) async throws -> VideoInfo {
        let name = url.lastPathComponent
        switch InputFileCheck.problem(at: url) {
        case .unreadable: throw VideoCompressorError.unreadableFile(name: name)
        case .empty: throw VideoCompressorError.notAVideo(name: name)
        case nil: break
        }
        let asset = AVURLAsset(url: url)
        let video: AVAssetTrack
        do {
            guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw VideoCompressorError.notAVideo(name: name) }
            video = track
        } catch let error as VideoCompressorError {
            throw error
        } catch {
            throw VideoCompressorError.notAVideo(name: name)
        }
        let audio = try? await asset.loadTracks(withMediaType: .audio).first
        let (duration, natural, transform, frameRate, videoRate, characteristics) = try await (
            asset.load(.duration), video.load(.naturalSize), video.load(.preferredTransform),
            video.load(.nominalFrameRate), video.load(.estimatedDataRate), video.load(.mediaCharacteristics)
        )
        let audioRate = try await audio?.load(.estimatedDataRate)
        let shown = natural.applying(transform)
        return VideoInfo(
            url: url,
            duration: max(0, duration.seconds),
            displaySize: CGSize(width: abs(shown.width), height: abs(shown.height)),
            frameRate: Double(frameRate),
            videoBitRate: videoRate > 0 ? Double(videoRate) : nil,
            audioBitRate: audioRate.flatMap { $0 > 0 ? Double($0) : nil },
            hasAudio: audio != nil,
            isHDR: characteristics.contains(.containsHDRVideo),
            byteSize: (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        )
    }
}
