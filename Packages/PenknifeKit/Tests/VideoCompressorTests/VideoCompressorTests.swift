@preconcurrency import AVFoundation
import Foundation
import PenknifeCore
import Synchronization
import Testing
@testable import VideoCompressor

// Compressing generated movies: duration, size, scaling, audio, location
// metadata, file size and cancellation.

private func output(_ folder: URL) throws -> URL {
    let out = folder.appending(path: "Out", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    return out
}

@Test func compressingKeepsDurationScalesDownAndShrinks() async throws {
    try await withFolder { folder in
        let source = try await VideoFixture.write(in: folder)
        let before = try await VideoInfo.load(source)
        #expect(before.displaySize == CGSize(width: 1280, height: 720))

        let result = try await VideoCompressor.compress(source, options: VideoOptions(quality: .small, resolution: .p480), into: try output(folder))
        #expect(result.url.lastPathComponent == "Clip-compressed.mov")
        #expect(abs(result.duration - before.duration) < 0.1)
        #expect(result.displaySize == CGSize(width: 852, height: 480))
        #expect(result.byteSize < result.originalByteSize)
        #expect(!result.flags.contains(.notSmaller))
        #expect(result.hasAudio)
        // Only the result is in the folder.
        #expect(try FileManager.default.contentsOfDirectory(atPath: result.url.deletingLastPathComponent().path(percentEncoded: false)) == ["Clip-compressed.mov"])
    }
}

@Test func videosAreNeverUpscaled() async throws {
    try await withFolder { folder in
        let source = try await VideoFixture.write(width: 640, height: 360, frames: 6, audio: false, withLocation: false, in: folder)
        let result = try await VideoCompressor.compress(source, options: VideoOptions(resolution: .p1080), into: try output(folder))
        #expect(result.displaySize == CGSize(width: 640, height: 360))
    }
}

@Test func rotatedVideosKeepTheirOrientation() async throws {
    try await withFolder { folder in
        // Encoded landscape, shown portrait, as iPhone videos are.
        let portrait = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 720, ty: 0)
        let source = try await VideoFixture.write(frames: 6, audio: false, withLocation: false, transform: portrait, in: folder)
        #expect(try await VideoInfo.load(source).displaySize == CGSize(width: 720, height: 1280))
        let result = try await VideoCompressor.compress(source, options: VideoOptions(resolution: .p720), into: try output(folder))
        #expect(result.displaySize == CGSize(width: 720, height: 1280))
        let smaller = try await VideoCompressor.compress(source, options: VideoOptions(resolution: .p480), into: try output(folder))
        #expect(smaller.displaySize == CGSize(width: 480, height: 852))
    }
}

@Test(arguments: [true, false])
func audioIsKeptOrRemovedAsChosen(keep: Bool) async throws {
    try await withFolder { folder in
        let source = try await VideoFixture.write(frames: 8, in: folder)
        let result = try await VideoCompressor.compress(source, options: VideoOptions(quality: .small, resolution: .p480, keepAudio: keep), into: try output(folder))
        #expect(result.hasAudio == keep)
        let tracks = try await AVURLAsset(url: result.url).loadTracks(withMediaType: .audio)
        #expect(tracks.isEmpty == !keep)
    }
}

@Test func locationIsRemovedByDefaultAndKeptWhenAsked() async throws {
    try await withFolder { folder in
        let source = try await VideoFixture.write(frames: 6, audio: false, in: folder)
        #expect(try await VideoFixture.hasLocation(source))

        let cleaned = try await VideoCompressor.compress(source, options: VideoOptions(resolution: .p480), into: try output(folder))
        #expect(try await !VideoFixture.hasLocation(cleaned.url))
        #expect(cleaned.flags.contains(.personalMetadataRemoved))

        let kept = try await VideoCompressor.compress(source, options: VideoOptions(resolution: .p480, removePersonalMetadata: false), into: try output(folder))
        #expect(try await VideoFixture.hasLocation(kept.url))
        #expect(!kept.flags.contains(.personalMetadataRemoved))
    }
}

@Test(arguments: [VideoOptions.Codec.hevc, .h264])
func bothCodecsAreWritten(codec: VideoOptions.Codec) async throws {
    try await withFolder { folder in
        let source = try await VideoFixture.write(width: 640, height: 360, frames: 6, audio: false, withLocation: false, in: folder)
        let result = try await VideoCompressor.compress(source, options: VideoOptions(codec: codec), into: try output(folder))
        let track = try #require(try await AVURLAsset(url: result.url).loadTracks(withMediaType: .video).first)
        let format = try #require(try await track.load(.formatDescriptions).first)
        #expect(CMFormatDescriptionGetMediaSubType(format) == (codec == .hevc ? kCMVideoCodecType_HEVC : kCMVideoCodecType_H264))
        // A standard-range source has no HDR flag either way.
        #expect(!result.flags.contains(.hdrKept) && !result.flags.contains(.hdrNotKept))
    }
}

@Test func cancellingMidwayDeletesThePartialOutput() async throws {
    try await withFolder { folder in
        let source = try await VideoFixture.write(frames: 30, audio: false, withLocation: false, in: folder)
        let out = try output(folder)
        let holder = Mutex<Task<VideoResult, any Error>?>(nil)
        let started = AsyncStream<Void>.makeStream()
        let progress = EngineProgress { _ in
            started.continuation.yield()
            holder.withLock { $0?.cancel() }
        }
        let task = Task {
            // Wait until the holder is set, so the first report can cancel.
            for await _ in started.stream { break }
            return try await VideoCompressor.compress(source, options: VideoOptions(), into: out, progress: progress)
        }
        holder.withLock { $0 = task }
        started.continuation.yield()
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        #expect(try FileManager.default.contentsOfDirectory(atPath: out.path(percentEncoded: false)).isEmpty)
    }
}

// MARK: - Options and estimate

@Test(arguments: [
    (CGSize(width: 3840, height: 2160), VideoOptions.Resolution.p1080, CGSize(width: 1920, height: 1080)),
    (CGSize(width: 2160, height: 3840), .p1080, CGSize(width: 1080, height: 1920)),
    (CGSize(width: 1920, height: 1080), .p720, CGSize(width: 1280, height: 720)),
    (CGSize(width: 1280, height: 720), .p480, CGSize(width: 852, height: 480)),
    (CGSize(width: 640, height: 360), .p1080, CGSize(width: 640, height: 360)),
    (CGSize(width: 1441, height: 1081), .original, CGSize(width: 1440, height: 1080)),
] as [(CGSize, VideoOptions.Resolution, CGSize)])
func outputSizesFitNeverUpscaleAndAreEven(source: CGSize, resolution: VideoOptions.Resolution, expected: CGSize) {
    let size = VideoOptions(resolution: resolution).outputSize(for: source)
    #expect(size == expected)
    #expect(size.width <= source.width && size.height <= source.height)
    #expect(Int(size.width) % 2 == 0 && Int(size.height) % 2 == 0)
}

@Test func bitRatesFollowQualityCodecAndTheSource() {
    let size = CGSize(width: 1920, height: 1080)
    let high = VideoOptions(quality: .high).videoBitRate(for: size, frameRate: 30, sourceBitRate: nil)
    let small = VideoOptions(quality: .small).videoBitRate(for: size, frameRate: 30, sourceBitRate: nil)
    let h264 = VideoOptions(quality: .high, codec: .h264).videoBitRate(for: size, frameRate: 30, sourceBitRate: nil)
    #expect(high > small)
    #expect(h264 > high)
    // Never above the source's own rate.
    #expect(VideoOptions(quality: .high).videoBitRate(for: size, frameRate: 30, sourceBitRate: 1_000_000) == 1_000_000)
}

/// The estimate is the encoder's target video rate times the duration,
/// plus the audio rate times the duration: nothing added, nothing guessed.
@Test func theEstimateIsTheTargetBitRatesTimesTheDuration() {
    // The reported case: 4K HEVC, 4 s, 3.7 MB, 30 fps, AAC at 96 kbit/s.
    let info = VideoInfo(
        url: URL(fileURLWithPath: "/tmp/clip.mov"), duration: 4, displaySize: CGSize(width: 3840, height: 2160),
        frameRate: 30, videoBitRate: 7_200_000, audioBitRate: 96_000, hasAudio: true, isHDR: false, byteSize: 3_700_000
    )
    let options = VideoOptions(quality: .balanced, resolution: .p1080)
    // Balanced HEVC at 1080p30: 0.05 bits per pixel per frame.
    let video = 0.05 * 1920 * 1080 * 30
    #expect(options.targetVideoBitRate(for: info) == video)
    #expect(options.targetAudioBitRate(for: info) == 96_000)
    #expect(options.estimatedBytes(for: info) == Int(((video + 96_000) * 4 / 8).rounded(.up)))

    // Without audio, only the video counts.
    var silent = options
    silent.keepAudio = false
    #expect(silent.estimatedBytes(for: info) == Int((video * 4 / 8).rounded(.up)))

    // Audio of unknown rate counts at the rate it would be encoded at.
    let unknownAudio = VideoInfo(
        url: info.url, duration: 4, displaySize: info.displaySize, frameRate: 30, videoBitRate: nil,
        audioBitRate: nil, hasAudio: true, isHDR: false, byteSize: 0
    )
    #expect(options.targetAudioBitRate(for: unknownAudio) == Double(VideoOptions.encodedAudioBitRate))

    // The target never exceeds the source's own video rate.
    let lowRate = VideoInfo(
        url: info.url, duration: 4, displaySize: info.displaySize, frameRate: 30, videoBitRate: 1_000_000,
        audioBitRate: nil, hasAudio: false, isHDR: false, byteSize: 0
    )
    #expect(options.estimatedBytes(for: lowRate) == 500_000)
}

@Test func theEstimateIsCloseToTheResult() async throws {
    try await withFolder { folder in
        // Camera-like frames: pure noise is a worst case no camera makes,
        // where the Simulator's encoder overshoots its target many times.
        let source = try await VideoFixture.write(frames: 30, cameraLike: true, in: folder)
        let info = try await VideoInfo.load(source)
        let options = VideoOptions(quality: .balanced, resolution: .p480)
        let estimate = options.estimatedBytes(for: info)
        let result = try await VideoCompressor.compress(source, options: options, into: try output(folder))
        #expect(estimate > 0)
        // An estimate, not a promise: it must be within a factor of 4.
        #expect(Double(result.byteSize) < Double(estimate) * 4)
        #expect(Double(result.byteSize) > Double(estimate) / 4)
    }
}

@Test func optionsSurviveAJob() {
    let options = VideoOptions(quality: .small, resolution: .p720, codec: .h264, keepAudio: false, removePersonalMetadata: false)
    #expect(VideoOptions(options.toolOptions) == options)
    #expect(VideoOptions(ToolOptions()) == VideoOptions())
    #expect(VideoCompressorSettings.optionsKey.name == "penknife.videoCompressor.options")
}

// MARK: - Engine and inputs

@Test func theEngineRunsAsAJob() async throws {
    try await withFolder { folder in
        let source = try await VideoFixture.write(width: 640, height: 360, frames: 6, in: folder)
        let store = FileJobStore(root: folder.appending(path: "Jobs", directoryHint: .isDirectory))
        let job = try await store.create(
            toolID: VideoCompressorEngine.descriptor.id,
            options: VideoOptions(quality: .small).toolOptions,
            inputs: [JobInputSource(url: source, kind: .movie)]
        )
        let engine = VideoCompressorEngine()
        let runner = JobRunner(store: store, engineLookup: { $0 == VideoCompressorEngine.descriptor.id ? engine : nil })
        await runner.runPending()
        let done = try await store.job(job.id)
        #expect(done.state == .done)
        #expect(done.progress == 1)
        #expect(done.outputs.map(\.name) == ["Clip-compressed.mov"])
        #expect(done.outputs.first?.contentType == "com.apple.quicktime-movie")
    }
}

@Test func emptyAndDamagedFilesAreReported() async throws {
    try await withFolder { folder in
        let empty = folder.appending(path: "Empty.mov")
        try Data().write(to: empty)
        await #expect(throws: VideoCompressorError.notAVideo(name: "Empty.mov")) { _ = try await VideoInfo.load(empty) }
        let junk = folder.appending(path: "Junk.mov")
        try Data("not a movie".utf8).write(to: junk)
        await #expect(throws: VideoCompressorError.self) { _ = try await VideoInfo.load(junk) }
        await #expect(throws: VideoCompressorError.wrongInputs) {
            _ = try await VideoCompressorEngine().run([.text("x")], options: .empty, context: ToolContext(host: .app, workDirectory: folder))
        }
    }
}

@Test func theDescriptorIsHeavy() {
    let descriptor = VideoCompressorEngine.descriptor
    #expect(descriptor.category == .media)
    #expect(descriptor.share?.acceptedKinds == [.movie])
    #expect(descriptor.share?.maxItems == 1)
    #expect(descriptor.share?.weight == .heavy)
    #expect(descriptor.tier == .free)
}

// MARK: - Screen model

@testable import VideoCompressorUI
@testable import PenknifeAppIntents

@MainActor
@Test func theScreenModelReadsTheVideoAndEstimates() async throws {
    try await withFolder { folder in
        let source = try await VideoFixture.write(width: 640, height: 360, frames: 6, in: folder)
        let model = VideoCompressorModel(workParent: folder.appending(path: "Work"))
        await model.importFile(source)
        let copy = try #require(model.file)
        #expect(copy != source)
        #expect(model.info?.displaySize == CGSize(width: 640, height: 360))
        let estimate = try #require(model.estimatedBytes)
        model.options.quality = .high
        #expect(try #require(model.estimatedBytes) >= estimate)

        model.clear()
        #expect(model.info == nil)
        #expect(!FileManager.default.fileExists(atPath: copy.path(percentEncoded: false)))
    }
}

// MARK: - Intent

import AppIntents
import PenknifeIntents

/// The intent's work, as `perform()` runs it on iOS 26. On iOS 27
/// `perform()` wraps the same work in `performBackgroundTask`, which needs
/// the App Intents runtime, so the work is run directly here.
@Test func theCompressVideoIntentRunsAJobAndReturnsTheMovie() async throws {
    try await withFolder { folder in
        let source = try await VideoFixture.write(width: 640, height: 360, frames: 6, in: folder)
        let store = FileJobStore(root: folder.appending(path: "Jobs", directoryHint: .isDirectory))
        let file = try await IntentEnvironment.$jobStore.withValue(store) {
            try await IntentEnvironment.$workParent.withValue(folder.appending(path: "Work")) {
                let intent = CompressVideoIntent(video: IntentFile(fileURL: source, filename: "Clip.mov"), quality: .small)
                return try await intent.prepare()()
            }
        }
        #expect(file.filename == "Clip-compressed.mov")
        // The job is a normal job, kept in the store.
        let jobs = await store.listing().jobs
        #expect(jobs.count == 1)
        #expect(jobs.first?.state == .done)
    }
}
