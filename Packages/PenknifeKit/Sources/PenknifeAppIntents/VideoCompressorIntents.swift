import VideoCompressor
import AppIntents
import Foundation
import PenknifeCore
import PenknifeIntents

/// Video quality as a Shortcuts parameter. App Intents needs the enum
/// declared in this module, so it mirrors ``VideoOptions/Quality``.
public enum VideoQualityChoice: String, AppEnum {
    case high, balanced, small

    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Quality"
    public static let caseDisplayRepresentations: [VideoQualityChoice: DisplayRepresentation] = [
        .high: "High", .balanced: "Balanced", .small: "Small",
    ]

    var quality: VideoOptions.Quality {
        switch self {
        case .high: .high
        case .balanced: .balanced
        case .small: .small
        }
    }

    init(_ quality: VideoOptions.Quality) {
        switch quality {
        case .high: self = .high
        case .balanced: self = .balanced
        case .small: self = .small
        }
    }
}

/// Compresses a video through Penknife's job system and returns the
/// result.
///
/// On iOS 27 it is a `LongRunningIntent`: `performBackgroundTask` lets the
/// system keep it running with its own progress UI. On iOS 26 the same job
/// runs in the intent, reporting progress through `ProgressReportingIntent`;
/// a very long video can outlast the time the system gives an intent, and
/// is then finished from the Jobs tab. Either way the work is a normal job,
/// visible in the Jobs tab.
public struct CompressVideoIntent: ProgressReportingIntent {
    public static let title: LocalizedStringResource = "Compress Video"
    public static let description = IntentDescription("Makes a video smaller without location data, using the options saved in Video Compressor.")
    public static let supportedModes: IntentModes = .background

    @Parameter(title: "Video", supportedContentTypes: [.movie])
    public var video: IntentFile

    @Parameter(title: "Quality", default: .balanced)
    public var quality: VideoQualityChoice

    public init() {}

    public init(video: IntentFile, quality: VideoOptions.Quality) {
        self.video = video
        self.quality = VideoQualityChoice(quality)
    }

    public func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        let work = try prepare()
        if #available(iOS 27.0, *) {
            return .result(value: try await performBackgroundTask { try await work() })
        }
        return .result(value: try await work())
    }

    /// Copies the video into a new job and returns the work that runs it.
    func prepare() throws -> @Sendable () async throws -> IntentFile {
        guard let store = IntentEnvironment.jobStore else { throw AppGroupError.containerUnavailable }
        let folder = try IntentFiles.makeFolder()
        let input = try IntentFiles.materialize([video], in: folder)[0]
        var options = IntentEnvironment.settings?.value(for: VideoCompressorSettings.optionsKey) ?? VideoOptions()
        options.quality = quality.quality
        let progress = self.progress
        let chosen = options
        return {
            defer { try? FileManager.default.removeItem(at: folder) }
            let job = try await store.create(toolID: VideoCompressorEngine.descriptor.id, options: chosen.toolOptions, inputs: [JobInputSource(url: input, kind: .movie)])
            progress.totalUnitCount = 100
            let engine = VideoCompressorEngine()
            let runner = JobRunner(store: store, engineLookup: { $0 == VideoCompressorEngine.descriptor.id ? engine : nil })
            await runner.setObserver { id, changed in
                guard id == job.id, let changed else { return }
                progress.completedUnitCount = Int64(changed.progress * 100)
            }
            await withTaskCancellationHandler {
                await runner.runPending()
            } onCancel: {
                Task { await runner.cancel(job.id) }
            }
            let done = try await store.job(job.id)
            guard done.state == .done, let url = store.outputURLs(of: done).first else {
                throw VideoCompressorError.failed(done.errorSummary ?? String(localized: "The video was not compressed.", bundle: .module))
            }
            return IntentFiles.file(url, type: .quickTimeMovie)
        }
    }
}

@available(iOS 27.0, *)
extension CompressVideoIntent: LongRunningIntent {}
