@preconcurrency import AVFoundation
import Foundation
import PenknifeCore
import Synchronization
import VideoToolbox

/// What compressing one video made.
public struct VideoResult: Sendable, Equatable {
    public enum Flag: String, Sendable, CaseIterable {
        /// The source was HDR and the output is HDR (HEVC, 10-bit).
        case hdrKept
        /// The source was HDR and the output is standard range (H.264).
        case hdrNotKept
        /// Location and other personal metadata were removed.
        case personalMetadataRemoved
        /// The output came out no smaller than the source.
        case notSmaller
    }

    public let url: URL
    public let byteSize: Int
    public let originalByteSize: Int
    /// In seconds.
    public let duration: Double
    /// The size as shown, upright.
    public let displaySize: CGSize
    public let hasAudio: Bool
    public let flags: Set<Flag>
}

/// Re-encodes videos with `AVAssetReader` and `AVAssetWriter`.
///
/// Chosen over `AVAssetExportSession`, whose presets offer no bit rate
/// control (AVAssetExportSession.h has only `fileLengthLimit`), so it
/// could not give three quality levels or an honest size estimate. The
/// writer takes `AVVideoAverageBitRateKey` and scales frames itself
/// (`AVVideoScalingModeKey`, AVVideoSettings.h), and the track's rotation
/// is kept as its transform, so frames are never turned.
///
/// - HDR: an HDR source compressed with HEVC is decoded and written as
///   10-bit with BT.2020 primaries and its own transfer function (HLG or
///   PQ), so it stays HDR; Dolby Vision's extra metadata is not carried
///   over. H.264 cannot hold HDR, so such a source is converted to
///   standard range by a video composition with BT.709 color properties.
/// - Metadata: with ``VideoOptions/removePersonalMetadata`` the source's
///   metadata goes through `AVMetadataItemFilter.forSharing()`
///   (AVMetadataItem.h), which removes location and other user-identifying
///   items; otherwise it is copied as it is.
/// - Audio is copied unchanged when it is AAC, otherwise encoded as AAC.
/// - Output is a QuickTime movie, which keeps all of these.
public enum VideoCompressor {
    /// Compresses `input` into `directory` as "<name>-compressed.mov".
    ///
    /// The file is written under a hidden name and renamed when complete;
    /// on failure or cancellation (`Task.cancel`) it is deleted.
    public static func compress(_ input: URL, options: VideoOptions, into directory: URL, progress: EngineProgress? = nil) async throws -> VideoResult {
        let info = try await VideoInfo.load(input)
        let name = input.lastPathComponent
        let asset = AVURLAsset(url: input)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw VideoCompressorError.notAVideo(name: name)
        }
        let audioTrack = options.keepAudio ? try await asset.loadTracks(withMediaType: .audio).first : nil
        let transform = try await videoTrack.load(.preferredTransform)
        let formats = try await videoTrack.load(.formatDescriptions)
        let metadata = try await asset.load(.metadata)

        // Encoded (unrotated) size: the display size turned back.
        let display = options.outputSize(for: info.displaySize)
        let turned = abs(transform.b) == 1 && abs(transform.c) == 1
        let encoded = turned ? CGSize(width: display.height, height: display.width) : display
        let keepsHDR = info.isHDR && options.codec == .hevc
        let transfer = formats.first.flatMap { CMFormatDescriptionGetExtension($0, extensionKey: kCMFormatDescriptionExtension_TransferFunction) as? String }

        let staging = directory.appending(path: ".video-\(UUID().uuidString).mov")
        do {
            let reader = try AVAssetReader(asset: asset)
            let writer = try AVAssetWriter(outputURL: staging, fileType: .mov)
            writer.shouldOptimizeForNetworkUse = true
            writer.metadata = options.removePersonalMetadata
                ? AVMetadataItem.metadataItems(from: metadata, filteredBy: .forSharing())
                : metadata

            // Video.
            let pixelFormat = keepsHDR ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
            let videoOutput: AVAssetReaderOutput
            if info.isHDR && !keepsHDR {
                // HDR to standard range: the composition converts frames
                // into its BT.709 color space. AVVideoComposition.Configuration
                // (iOS 26) replaces AVMutableVideoComposition.
                var configuration = try await AVVideoComposition.Configuration(for: asset)
                configuration.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
                configuration.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
                configuration.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
                let output = AVAssetReaderVideoCompositionOutput(videoTracks: [videoTrack], videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: pixelFormat])
                output.videoComposition = AVVideoComposition(configuration: configuration)
                videoOutput = output
            } else {
                videoOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: pixelFormat])
            }
            videoOutput.alwaysCopiesSampleData = false
            guard reader.canAdd(videoOutput) else { throw VideoCompressorError.notAVideo(name: name) }
            reader.add(videoOutput)

            // The same rate the size estimate is based on.
            let bitRate = options.targetVideoBitRate(for: info)
            var compression: [String: Any] = [
                AVVideoAverageBitRateKey: bitRate,
                AVVideoExpectedSourceFrameRateKey: info.frameRate > 0 ? info.frameRate : 30,
            ]
            var videoSettings: [String: Any] = [
                AVVideoWidthKey: encoded.width,
                AVVideoHeightKey: encoded.height,
                AVVideoScalingModeKey: AVVideoScalingModeResizeAspect,
            ]
            switch (options.codec, keepsHDR) {
            case (.hevc, true):
                videoSettings[AVVideoCodecKey] = AVVideoCodecType.hevc
                compression[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main10_AutoLevel as String
                videoSettings[AVVideoColorPropertiesKey] = [
                    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
                    AVVideoTransferFunctionKey: transfer == (kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ as String)
                        ? AVVideoTransferFunction_SMPTE_ST_2084_PQ : AVVideoTransferFunction_ITU_R_2100_HLG,
                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020,
                ]
            case (.hevc, false):
                videoSettings[AVVideoCodecKey] = AVVideoCodecType.hevc
            case (.h264, _):
                videoSettings[AVVideoCodecKey] = AVVideoCodecType.h264
                compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel
            }
            if !keepsHDR {
                videoSettings[AVVideoColorPropertiesKey] = [
                    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                    AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
                ]
            }
            videoSettings[AVVideoCompressionPropertiesKey] = compression
            let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
            videoInput.transform = transform
            videoInput.expectsMediaDataInRealTime = false
            guard writer.canAdd(videoInput) else { throw VideoCompressorError.couldNotWrite(name: name) }
            writer.add(videoInput)

            // Audio.
            var audio: (AVAssetReaderOutput, AVAssetWriterInput)?
            if let audioTrack {
                let format = try await audioTrack.load(.formatDescriptions).first
                let subtype = format.map { CMFormatDescriptionGetMediaSubType($0) }
                let output: AVAssetReaderTrackOutput
                let input: AVAssetWriterInput
                if subtype == kAudioFormatMPEG4AAC {
                    output = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: nil)
                    input = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: format)
                } else {
                    let basic = format.flatMap { CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee }
                    output = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
                    input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                        AVFormatIDKey: kAudioFormatMPEG4AAC,
                        AVSampleRateKey: basic?.mSampleRate ?? 44_100,
                        AVNumberOfChannelsKey: min(Int(basic?.mChannelsPerFrame ?? 2), 2),
                        AVEncoderBitRateKey: VideoOptions.encodedAudioBitRate,
                    ])
                }
                output.alwaysCopiesSampleData = false
                input.expectsMediaDataInRealTime = false
                if reader.canAdd(output), writer.canAdd(input) {
                    reader.add(output)
                    writer.add(input)
                    audio = (output, input)
                }
            }

            let pipeline = Pipeline(reader: reader, writer: writer, video: (videoOutput, videoInput), audio: audio, duration: info.duration, progress: progress)
            try await withTaskCancellationHandler {
                try await pipeline.run()
            } onCancel: {
                pipeline.cancel()
            }
        } catch {
            try? FileManager.default.removeItem(at: staging)
            if error is CancellationError || Task.isCancelled { throw CancellationError() }
            throw error
        }

        let url: URL
        do {
            url = try moveIntoPlace(staging, named: input.deletingPathExtension().lastPathComponent + "-compressed", into: directory)
        } catch {
            try? FileManager.default.removeItem(at: staging)
            throw VideoCompressorError.couldNotWrite(name: name)
        }
        let output = try await VideoInfo.load(url)
        var flags: Set<VideoResult.Flag> = []
        if info.isHDR { flags.insert(keepsHDR ? .hdrKept : .hdrNotKept) }
        if options.removePersonalMetadata { flags.insert(.personalMetadataRemoved) }
        if output.byteSize >= info.byteSize { flags.insert(.notSmaller) }
        progress?(1)
        return VideoResult(url: url, byteSize: output.byteSize, originalByteSize: info.byteSize, duration: output.duration, displaySize: output.displaySize, hasAudio: output.hasAudio, flags: flags)
    }

    /// Moves `staged` to "<name>.mov", adding "-2", "-3"... when taken.
    static func moveIntoPlace(_ staged: URL, named name: String, into directory: URL) throws -> URL {
        for number in 1...1000 {
            let destination = directory.appending(path: (number == 1 ? name : "\(name)-\(number)") + ".mov")
            do {
                try FileManager.default.moveItem(at: staged, to: destination)
                return destination
            } catch CocoaError.fileWriteFileExists {
                continue
            }
        }
        throw CocoaError(.fileWriteFileExists)
    }
}

/// Moves samples from the reader to the writer.
///
/// AVFoundation's reader and writer objects are not `Sendable`; this
/// class owns them and touches them only on its serial `queue` (and
/// before `run` starts), which is why it is `@unchecked Sendable`.
private final class Pipeline: @unchecked Sendable {
    private let queue = DispatchQueue(label: "penknife.video")
    private let reader: AVAssetReader
    private let writer: AVAssetWriter
    private let video: (AVAssetReaderOutput, AVAssetWriterInput)
    private let audio: (AVAssetReaderOutput, AVAssetWriterInput)?
    private let duration: Double
    private let progress: EngineProgress?
    private let cancelled = Mutex(false)

    init(reader: AVAssetReader, writer: AVAssetWriter, video: (AVAssetReaderOutput, AVAssetWriterInput), audio: (AVAssetReaderOutput, AVAssetWriterInput)?, duration: Double, progress: EngineProgress?) {
        self.reader = reader
        self.writer = writer
        self.video = video
        self.audio = audio
        self.duration = duration
        self.progress = progress
    }

    var isCancelled: Bool { cancelled.withLock { $0 } }

    /// Marks the run cancelled; the copy loops stop at their next sample.
    func cancel() {
        cancelled.withLock { $0 = true }
    }

    func run() async throws {
        guard reader.startReading() else { throw reader.error ?? VideoCompressorError.failed(String(localized: "The video could not be read.", bundle: .module)) }
        guard writer.startWriting() else { throw writer.error ?? VideoCompressorError.failed(String(localized: "The compressed video could not be started.", bundle: .module)) }
        writer.startSession(atSourceTime: .zero)

        async let videoDone = copy(.video)
        async let audioDone = copy(.audio)
        let succeeded = await (videoDone, audioDone)

        if isCancelled {
            reader.cancelReading()
            writer.cancelWriting()
            throw CancellationError()
        }
        guard succeeded.0, succeeded.1, reader.status == .completed else {
            let error = writer.error ?? reader.error
            writer.cancelWriting()
            throw error ?? VideoCompressorError.failed(String(localized: "The video could not be compressed.", bundle: .module))
        }
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw writer.error ?? VideoCompressorError.failed(String(localized: "The compressed video could not be finished.", bundle: .module))
        }
    }

    private enum Track: Sendable { case video, audio }

    private func pair(_ track: Track) -> (AVAssetReaderOutput, AVAssetWriterInput)? {
        track == .video ? video : audio
    }

    /// Copies every sample of one track; returns whether all were written.
    /// A track that is not there counts as done.
    private func copy(_ track: Track) async -> Bool {
        guard let (_, input) = pair(track) else { return true }
        return await withCheckedContinuation { continuation in
            let state = CopyState(continuation)
            input.requestMediaDataWhenReady(on: queue) { [self] in
                drain(track, state)
            }
        }
    }

    /// Appends samples while the input takes them; runs on `queue`.
    private func drain(_ track: Track, _ state: CopyState) {
        guard let (output, input) = pair(track) else { return }
        func finish(_ result: Bool) {
            guard state.markFinished() else { return }
            input.markAsFinished()
            state.continuation.resume(returning: result)
        }
        while input.isReadyForMoreMediaData {
            if isCancelled { return finish(false) }
            guard let sample = output.copyNextSampleBuffer() else { return finish(true) }
            guard input.append(sample) else { return finish(false) }
            if track == .video, duration > 0 {
                let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                if time.isFinite { progress?(min(time / duration, 0.99)) }
            }
        }
    }
}

/// One track's copy: its continuation, resumed exactly once.
private final class CopyState: Sendable {
    let continuation: CheckedContinuation<Bool, Never>
    private let finished = Mutex(false)

    init(_ continuation: CheckedContinuation<Bool, Never>) {
        self.continuation = continuation
    }

    /// Returns whether this is the first finish.
    func markFinished() -> Bool {
        finished.withLock { done in
            defer { done = true }
            return !done
        }
    }
}
