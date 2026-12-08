import CoreTransferable
import Observation
import PenknifeCore
import PhotosUI
import PenknifeUI
import SwiftUI
import UniformTypeIdentifiers
import VideoCompressor

/// A video received from the photo picker, copied into a folder of its own
/// before the picker deletes its temporary file. Never loaded into memory.
struct PickedMovieFile: Transferable, Sendable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let directory = try WorkDirectory.create(in: WorkDirectory.temporaryParent())
            let destination = directory.url.appending(path: received.file.lastPathComponent)
            try FileManager.default.copyItem(at: received.file, to: destination)
            return PickedMovieFile(url: destination)
        }
    }
}

/// The state behind the Video Compressor screens: the chosen video, what
/// it holds, and the options. Compressing itself always happens in a job.
@MainActor
@Observable
final class VideoCompressorModel {
    private(set) var file: URL?
    private(set) var info: VideoInfo?
    private(set) var problem: String?
    private(set) var isLoading = false
    var options: VideoOptions

    @ObservationIgnored private(set) var generation = 0
    @ObservationIgnored private var scratch: ScratchDirectory?
    private let workParent: URL

    init(file: URL? = nil, options: VideoOptions = VideoOptions(), workParent: URL = WorkDirectory.temporaryParent()) {
        self.file = file
        self.options = options
        self.workParent = workParent
    }

    /// The expected size for the current options.
    var estimatedBytes: Int? { info.map(options.estimatedBytes) }

    /// Copies `url` into the model's folder and reads it. Loading shows
    /// from the start, through the copy and the read.
    func importFile(_ url: URL, securityScoped: Bool = false, removeSourceFolder: Bool = false) async {
        generation += 1
        let run = generation
        problem = nil
        info = nil
        isLoading = true
        do {
            scratch = nil
            let directory = try WorkDirectory.create(in: workParent)
            scratch = ScratchDirectory(directory)
            let copy = try await Self.copy(url, into: directory.url, securityScoped: securityScoped, removeSourceFolder: removeSourceFolder)
            guard run == generation else { return }
            file = copy
            await load(run: run)
        } catch {
            guard run == generation else { return }
            isLoading = false
            problem = error.localizedDescription
        }
    }

    /// Shows the loading state at once, while the photo picker is still
    /// transferring the video, which can take a while for one in iCloud,
    /// before ``importFile(_:securityScoped:removeSourceFolder:)``. The new
    /// video replaces the current one. Returns a token for
    /// ``transferFailed(_:token:)`` and ``isCurrentTransfer(_:)``.
    func beginTransfer() -> Int {
        generation += 1
        file = nil
        info = nil
        scratch = nil
        problem = nil
        isLoading = true
        return generation
    }

    /// Whether `token` is still the newest video being loaded.
    func isCurrentTransfer(_ token: Int) -> Bool { token == generation }

    /// Ends a transfer that brought no video, with a message, unless a
    /// newer video is already being loaded.
    func transferFailed(_ message: String, token: Int) {
        guard token == generation else { return }
        isLoading = false
        problem = message
    }

    /// Reads the current file, e.g. a shared one.
    func load() async {
        generation += 1
        await load(run: generation)
    }

    private func load(run: Int) async {
        guard let file else { return }
        isLoading = true
        defer { if run == generation { isLoading = false } }
        do {
            let loaded = try await VideoInfo.load(file)
            guard run == generation else { return }
            info = loaded
        } catch {
            guard run == generation else { return }
            problem = error.localizedDescription
        }
    }

    /// Forgets the video and deletes its copy.
    func clear() {
        generation += 1
        file = nil
        info = nil
        problem = nil
        isLoading = false
        scratch = nil
    }

    @concurrent
    nonisolated static func copy(_ url: URL, into folder: URL, securityScoped: Bool, removeSourceFolder: Bool) async throws -> URL {
        let accessing = securityScoped && url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let destination = folder.appending(path: url.lastPathComponent)
        try FileManager.default.copyItem(at: url, to: destination)
        if removeSourceFolder { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        return destination
    }
}

/// The video's details and the options, shared by the app and share
/// screens.
struct VideoOptionsSections: View {
    let info: VideoInfo?
    @Binding var options: VideoOptions

    var body: some View {
        if let info {
            Section(LocalizedStringResource("Video", bundle: .module)) {
                LabeledContent(LocalizedStringResource("Length", bundle: .module)) {
                    Text(Duration.seconds(info.duration), format: .units(allowed: [.minutes, .seconds], width: .abbreviated))
                }
                LabeledContent(LocalizedStringResource("Size", bundle: .module)) { Text(Int64(info.byteSize), format: .byteCount(style: .file)) }
                LabeledContent(LocalizedStringResource("Resolution", bundle: .module), value: "\(Int(info.displaySize.width)) × \(Int(info.displaySize.height))")
                if info.isHDR { LabeledContent(LocalizedStringResource("Range", bundle: .module), value: "HDR") }
            }
        }
        Section {
            Picker(LocalizedStringResource("Quality", bundle: .module), selection: $options.quality) {
                Text("High", bundle: .module).tag(VideoOptions.Quality.high)
                Text("Balanced", bundle: .module).tag(VideoOptions.Quality.balanced)
                Text("Small", bundle: .module).tag(VideoOptions.Quality.small)
            }
            Picker(LocalizedStringResource("Resolution", bundle: .module), selection: $options.resolution) {
                Text("Original", bundle: .module).tag(VideoOptions.Resolution.original)
                Text("1080p", bundle: .module).tag(VideoOptions.Resolution.p1080)
                Text("720p", bundle: .module).tag(VideoOptions.Resolution.p720)
                Text("480p", bundle: .module).tag(VideoOptions.Resolution.p480)
            }
            Picker(LocalizedStringResource("Format", bundle: .module), selection: $options.codec) {
                Text("HEVC", bundle: .module).tag(VideoOptions.Codec.hevc)
                // H.264 has no HDR: an HDR video is converted to standard range.
                Text(info?.isHDR == true ? LocalizedStringResource("H.264 (No HDR)", bundle: .module) : LocalizedStringResource("H.264 (Compatible)", bundle: .module))
                    .tag(VideoOptions.Codec.h264)
            }
            Toggle(LocalizedStringResource("Keep Sound", bundle: .module), isOn: $options.keepAudio)
        } header: {
            Text("Options", bundle: .module)
        }
        Section {
            Toggle(LocalizedStringResource("Remove Location and Personal Details", bundle: .module), isOn: $options.removePersonalMetadata)
        }
        if let info {
            Section {
                LabeledContent(LocalizedStringResource("Estimated Size", bundle: .module)) {
                    Text("Up to \(Text(Int64(options.estimatedBytes(for: info)), format: .byteCount(style: .file)))", bundle: .module)
                }
                let output = options.outputSize(for: info.displaySize)
                LabeledContent(LocalizedStringResource("New Resolution", bundle: .module), value: "\(Int(output.width)) × \(Int(output.height))")
            }
        }
    }
}

/// The in-app Video Compressor: choose a video and options, then compress
/// it as a job. The result is in the Jobs tab.
///
/// The model comes from the scene's tool sessions
/// so folding or unfolding, which rebuilds the screen, keeps its photos,
/// options and results. Without a session store it owns its own model.
@MainActor
public struct VideoCompressorView: View {
    public init() {}

    public var body: some View {
        ToolSessionReader(id: VideoCompressorEngine.descriptor.id, make: { VideoCompressorModel() }) { model in
            VideoCompressorScreen(model: model)
        }
    }
}

/// The Video Compressor screen; its model comes from the tool's session (see
/// ``VideoCompressorView``), so it survives the screen being created again.
struct VideoCompressorScreen: View {
    @Environment(ObservableSettings.self) private var settings
    @Environment(\.openURL) private var openURL
    @Bindable var model: VideoCompressorModel
    @State private var pickerItem: PhotosPickerItem?
    @State private var isShowingImporter = false
    @State private var queuedJob: UUID?
    @State private var jobError: String?
    @State private var isQueueing = false
    @State private var hasLoadedOptions = false

    init(model: VideoCompressorModel) {
        self.model = model
    }

    public var body: some View {
        Form {
            Section {
                PhotosPicker(selection: $pickerItem, matching: .videos, preferredItemEncoding: .current) {
                    Label(LocalizedStringResource("Choose Video", bundle: .module), systemImage: "video")
                }
                Button {
                    isShowingImporter = true
                } label: {
                    Label(LocalizedStringResource("Choose from Files", bundle: .module), systemImage: "folder")
                }
                if model.isLoading {
                    LoadingRow(LocalizedStringResource("Reading video", bundle: .module))
                }
                if let problem = model.problem {
                    Label(problem, systemImage: "exclamationmark.triangle")
                }
                if let file = model.file {
                    FileRow(name: file.lastPathComponent, detail: model.info.map(Self.detail), systemImage: "film")
                }
            }

            if model.info != nil {
                VideoOptionsSections(info: model.info, options: $model.options)
                if queuedJob != nil || jobError != nil {
                    Section {
                        // The status only: Show Job is the primary action
                        // once a job is queued, so it is not repeated here.
                        if queuedJob != nil {
                            Label(LocalizedStringResource("Compressing in the Jobs tab.", bundle: .module), systemImage: "checkmark.circle")
                        }
                        if let jobError {
                            Label(jobError, systemImage: "exclamationmark.triangle")
                        }
                    }
                }
            }
        }
        .navigationTitle(Text(VideoCompressorEngine.descriptor.title))
        // The one primary action, pinned above the tab bar.
        .primaryActionBar(isShareSheet: false) {
            if model.info != nil {
                if let queuedJob {
                    // Queued: the next step is the job itself, opened in
                    // the Jobs tab with the same link the row used.
                    Button {
                        openURL(JobLink.url(for: queuedJob))
                    } label: {
                        Label(LocalizedStringResource("Show Job", bundle: .module), systemImage: "tray")
                    }
                } else {
                    // Not queued yet, or options changed since: the
                    // existing Compress in Jobs button.
                    Button {
                        Task { await queue() }
                    } label: {
                        Label(LocalizedStringResource("Compress in Jobs", bundle: .module), systemImage: "tray.and.arrow.down")
                    }
                    .disabled(isQueueing || queuedJob != nil)
                }
            }
        }
        .fileImporter(isPresented: $isShowingImporter, allowedContentTypes: [.movie]) { result in
            guard case .success(let url) = result else { return }
            queuedJob = nil
            Task { await model.importFile(url, securityScoped: true) }
        }
        .onChange(of: pickerItem) {
            guard let item = pickerItem else { return }
            pickerItem = nil
            queuedJob = nil
            jobError = nil
            // Loading shows at once: a video in iCloud can take a while to
            // arrive. A failed transfer says so instead of doing nothing.
            let token = model.beginTransfer()
            Task {
                do {
                    guard let file = try await item.loadTransferable(type: PickedMovieFile.self) else {
                        model.transferFailed(Self.transferFailure, token: token)
                        return
                    }
                    guard model.isCurrentTransfer(token) else {
                        try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent())
                        return
                    }
                    await model.importFile(file.url, removeSourceFolder: true)
                } catch {
                    model.transferFailed(Self.transferFailure, token: token)
                }
            }
        }
        .task {
            guard !hasLoadedOptions else { return }
            hasLoadedOptions = true
            model.options = settings[VideoCompressorSettings.optionsKey]
        }
        .onChange(of: model.options) {
            settings[VideoCompressorSettings.optionsKey] = model.options
            queuedJob = nil
        }
    }

    /// Shown when the photo picker can't hand over the chosen video.
    private static var transferFailure: String {
        String(localized: "The video couldn't be loaded. Try again, or choose it from Files.", bundle: .module)
    }

    /// "0:42 · 24.6 MB": the video's length and size.
    private static func detail(_ info: VideoInfo) -> Text {
        let length = Duration.seconds(info.duration).formatted(.time(pattern: .minuteSecond))
        let size = Int64(info.byteSize).formatted(.byteCount(style: .file))
        return Text(verbatim: "\(length) · \(size)")
    }

    /// Copies the video into a new job and starts it.
    private func queue() async {
        guard let file = model.file else { return }
        isQueueing = true
        defer { isQueueing = false }
        do {
            let store = try FileJobStore.appGroup()
            let job = try await store.create(
                toolID: VideoCompressorEngine.descriptor.id,
                options: model.options.toolOptions,
                inputs: [JobInputSource(url: file, kind: .movie)]
            )
            JobQueueSignal.post()
            queuedJob = job.id
            jobError = nil
        } catch {
            jobError = error.localizedDescription
        }
    }
}

/// Video Compressor in the share sheet: choose options, then hand the
/// video to the app, which compresses it as a job.
@MainActor
public struct VideoCompressorShareView: View {
    @State private var model: VideoCompressorModel
    @State private var outcome: JobHandoff.Outcome?
    @State private var problem: String?
    @State private var isHandingOff = false
    private let store = try? SettingsStore.appGroup()
    private let handOff: (ToolOptions) async throws -> JobHandoff.Outcome
    private let onDone: () -> Void

    /// - Parameter handOff: Creates the job with these options and tells
    ///   the user how to finish; the share session provides it.
    public init(inputs: [ToolInput], handOff: @escaping (ToolOptions) async throws -> JobHandoff.Outcome, onDone: @escaping () -> Void) {
        var file: URL?
        if case .movieFile(let url)? = inputs.first { file = url }
        let saved = (try? SettingsStore.appGroup())?.value(for: VideoCompressorSettings.optionsKey) ?? VideoOptions()
        _model = State(initialValue: VideoCompressorModel(file: file, options: saved))
        self.handOff = handOff
        self.onDone = onDone
    }

    public var body: some View {
        Form {
            if let problem = model.problem ?? problem {
                Label(problem, systemImage: "exclamationmark.triangle")
            }
            VideoOptionsSections(info: model.info, options: $model.options)
            Section {
                switch outcome {
                case nil:
                    if isHandingOff { ProgressView(LocalizedStringResource("Copying Video…", bundle: .module)).frame(maxWidth: .infinity) }
                case .notificationPosted?:
                    Label(LocalizedStringResource("Ready to finish in Penknife", bundle: .module), systemImage: "checkmark.circle")
                case .openAppToFinish?:
                    Label(LocalizedStringResource("Open Penknife to finish", bundle: .module), systemImage: "arrow.up.forward.app")
                }
            }
        }
        .navigationTitle(Text(VideoCompressorEngine.descriptor.title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(overflowing: .last) {
            ToolbarItem(placement: .confirmationAction) {
                Button(LocalizedStringResource("Done", bundle: .module), action: onDone)
            }

            // The primary action stays pinned at the bottom, outside the
            // scrolling form, as in the other share screens.
            if outcome == nil {
                ToolbarItem(placement: .bottomBar) {
                    Button {
                        Task { await start() }
                    } label: {
                        Label(LocalizedStringResource("Compress in Penknife", bundle: .module), systemImage: "arrow.up.forward.app")
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(model.info == nil || isHandingOff)
                }
            }
        }
        .task { if model.info == nil { await model.load() } }
        .onChange(of: model.options) { store?.set(model.options, for: VideoCompressorSettings.optionsKey) }
    }

    private func start() async {
        isHandingOff = true
        defer { isHandingOff = false }
        do {
            outcome = try await handOff(model.options.toolOptions)
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }
}
