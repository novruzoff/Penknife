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

    /// Copies `url` into the model's folder and reads it.
    func importFile(_ url: URL, securityScoped: Bool = false, removeSourceFolder: Bool = false) async {
        generation += 1
        let run = generation
        problem = nil
        info = nil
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
            problem = error.localizedDescription
        }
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
                Text("H.264 (Compatible)", bundle: .module).tag(VideoOptions.Codec.h264)
            }
            Toggle(LocalizedStringResource("Keep Sound", bundle: .module), isOn: $options.keepAudio)
        } header: {
            Text("Options", bundle: .module)
        } footer: {
            Text(codecFooter)
        }
        Section {
            Toggle(LocalizedStringResource("Remove Location and Personal Details", bundle: .module), isOn: $options.removePersonalMetadata)
        } footer: {
            Text(options.removePersonalMetadata
                ? "Where it was filmed and other personal details are left out, using the system's filter for sharing."
                : "The video keeps all its metadata, including where it was filmed.")
        }
        if let info {
            Section {
                LabeledContent(LocalizedStringResource("Estimated Size", bundle: .module)) {
                    Text("Up to \(Text(Int64(options.estimatedBytes(for: info)), format: .byteCount(style: .file)))", bundle: .module)
                }
                let output = options.outputSize(for: info.displaySize)
                LabeledContent(LocalizedStringResource("New Resolution", bundle: .module), value: "\(Int(output.width)) × \(Int(output.height))")
            } footer: {
                Text("An upper estimate from the bit rate the video is encoded at. Most videos come out smaller, often much smaller; only very busy scenes can come out larger. The real size is shown in the Jobs tab when it is done. Videos are never made larger than their original resolution.", bundle: .module)
            }
        }
    }

    /// Whole sentences, one per case, so each translates on its own.
    private var codecFooter: String {
        switch (info?.isHDR ?? false, options.codec) {
        case (true, .hevc):
            String(localized: "HEVC makes smaller files and plays on Apple devices and most recent phones and computers. HDR is kept.", bundle: .module)
        case (true, .h264):
            String(localized: "H.264 plays almost everywhere but makes larger files. HDR not kept: H.264 has no HDR, so the video is converted to standard range.", bundle: .module)
        case (false, .hevc):
            String(localized: "HEVC makes smaller files and plays on Apple devices and most recent phones and computers.", bundle: .module)
        case (false, .h264):
            String(localized: "H.264 plays almost everywhere but makes larger files.", bundle: .module)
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
                    ProgressView().frame(maxWidth: .infinity).accessibilityLabel(LocalizedStringResource("Reading video", bundle: .module))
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
                        if let queuedJob {
                            Label(LocalizedStringResource("Compressing in the Jobs tab.", bundle: .module), systemImage: "checkmark.circle")
                            Button(LocalizedStringResource("Show Job", bundle: .module), systemImage: "tray") { openURL(JobLink.url(for: queuedJob)) }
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
                Button {
                    Task { await queue() }
                } label: {
                    Label(LocalizedStringResource("Compress in Jobs", bundle: .module), systemImage: "tray.and.arrow.down")
                }
                .disabled(isQueueing || queuedJob != nil)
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
            Task {
                if let file = try? await item.loadTransferable(type: PickedMovieFile.self) {
                    await model.importFile(file.url, removeSourceFolder: true)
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
                    Text("Tap the notification, or open Penknife, to compress it. The result appears in the Jobs tab.", bundle: .module)
                        .foregroundStyle(.secondary)
                case .openAppToFinish?:
                    Label(LocalizedStringResource("Open Penknife to finish", bundle: .module), systemImage: "arrow.up.forward.app")
                    Text("Notifications are off for Penknife, so open the app yourself. The job waits in the Jobs tab.", bundle: .module)
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text("Compressing a video takes too long for the share sheet, so Penknife finishes it in the app.", bundle: .module)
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
