import Foundation
import ImageIO
import ImageTools
import Observation
import PenknifeCore
import PenknifeUI
import UIKit

/// The state behind the Image Tools screens: the chosen images, the
/// options, and the converted copies.
///
/// Follows ``PhotoPrivacyModel``'s rules:
/// - The model owns one work directory through a ``ScratchDirectory``, so
///   it lives exactly as long as the model: tab switches and backgrounding
///   keep it, closing the screen deletes it, and the app's launch purge
///   removes anything left after a crash.
/// - Outputs always match the current images and options. Any change
///   deletes them at once, and a run that started before the change never
///   publishes: each run records ``generation`` and discards its results
///   when it has moved on. Until the new copies arrive, each row and the
///   Total row keep showing the previous numbers, dimmed
///   (``Item/previousResult``, ``shownTotals``), so the form keeps its
///   height instead of collapsing and growing again.
/// - Images are processed off the main actor, one at a time.
///
/// Runs never overlap. Cancelling a run's task stops it at the processor's
/// next checkpoint, but a decode already under way finishes, so a new run
/// waits for the one in progress. Only the newest request then starts:
/// ``process()`` calls for options that changed while they waited return
/// without running. A quality change also waits ``qualityDebounce`` for the
/// slider to settle, unless the drag ends first
/// (``qualityEditingChanged(_:)``). Every other change runs as soon as the
/// run in progress has stopped.
///
/// ``options`` is what the user chose and is what gets saved. With a pixel
/// budget a run may use other options for an image,
/// ``effectiveOptions(for:)``, which are never written back, so the saved
/// choice survives a share.
@MainActor
@Observable
final class ImageToolsModel {
    /// Processes one image; ``ImageProcessor/process(_:options:outputDirectory:pixelBudget:usedNames:)``
    /// unless a test passes its own.
    typealias Processor = @Sendable (
        _ input: URL,
        _ options: ImageToolsOptions,
        _ outputDirectory: URL,
        _ pixelBudget: Int?,
        _ usedNames: inout Set<String>
    ) async throws -> ImageToolsResult

    /// What the model passes the processor: ``Processor``'s inputs plus
    /// what it already read about the source.
    private typealias Job = @Sendable (
        _ input: URL,
        _ options: ImageToolsOptions,
        _ outputDirectory: URL,
        _ pixelBudget: Int?,
        _ sourceInfo: ImageProcessor.SourceInfo?,
        _ usedNames: inout Set<String>
    ) async throws -> ImageToolsResult

    /// How long a quality change waits for another before converting, so
    /// a slider drag converts once instead of at every step.
    static let qualityDebounce: Duration = .milliseconds(300)

    /// One chosen image.
    struct Item: Identifiable {
        let id = UUID()
        /// The image to convert. It is only ever read.
        let file: URL
        /// The model's own folder holding `file`, deleted with the item;
        /// `nil` for files the model does not own.
        var ownedFolder: URL?
        /// A small preview, once loaded.
        var thumbnail: UIImage?
        /// The upright size and auxiliary data, read once per image.
        var sourceInfo: ImageProcessor.SourceInfo?
        /// The upright size, once read.
        var pixelSize: ImagePixelSize? { sourceInfo?.pixelSize }
        /// The converted copy for the current options, once written.
        var result: ImageToolsResult?
        /// The copy made before the last change, kept only to show while
        /// the new one is made, so the row keeps its size and the form does
        /// not jump. Its file has been deleted: it is never shared or saved.
        var previousResult: ImageToolsResult?
        /// Why the image could not be converted.
        var errorMessage: String?
        /// The chosen file's size in bytes, read once when it is added.
        var byteSize = 0

        var name: String { file.lastPathComponent }

        /// What the row shows: the current copy, or the previous one while
        /// the current one is being made.
        var shownResult: ImageToolsResult? { result ?? previousResult }

        /// Whether the row shows a previous copy that is being replaced.
        var isUpdating: Bool { result == nil && previousResult != nil }
    }

    /// Identifies the inputs of a run; a change starts a new run.
    struct RunKey: Hashable {
        let options: ImageToolsOptions
        let items: [UUID]
    }

    /// The options for every image. Changing them discards the current
    /// copies. Out-of-range values, e.g. a typed-in 0, are clamped by
    /// ``ImageProcessor`` when it runs.
    var options: ImageToolsOptions {
        didSet {
            guard options != oldValue else { return }
            invalidateResults()
            waitsForQualityToSettle = Self.onlyQualityChanged(from: oldValue, to: options)
        }
    }

    private(set) var items: [Item] = []
    /// Whether a run is in progress.
    private(set) var isProcessing = false
    /// Whether images are being imported, from the moment they are chosen:
    /// ``beginTransfer()`` sets it before the photo picker's transfer ends.
    private(set) var isImporting = false
    /// Counts transfers, so a late one never ends a newer one's loading.
    @ObservationIgnored private var transferToken = 0
    /// A problem that is not about one image, such as an import failure,
    /// with its severity (``GeneralMessage``).
    private(set) var generalMessage: GeneralMessage?

    // MARK: Saving state
    // Kept in the model, not the screen, so a screen created again after a
    // width change still shows what the last save did and Start Over still
    // knows whether the copies were saved.

    /// Saves the copies to Photos with add-only access and keeps each
    /// file's outcome, the summary and any access problem.
    let saver: PhotoLibrarySaver
    /// What the last Save to Files did, for the actions section: "Saved 1
    /// file." or why it failed. Cleared when the copies change.
    private(set) var exportMessage: String?
    /// Whether the current copies were saved: every one of them to Photos,
    /// or all of them with Save to Files. Typed, unlike ``exportMessage``.
    /// Sharing does not set it: a `ShareLink` reports nothing back. Cleared
    /// whenever the copies change (``invalidateResults()``) and by
    /// ``startOver()``.
    private(set) var resultsWereSaved = false

    /// Counts changes to the images or options; a run publishes only if
    /// this is unchanged when it finishes.
    @ObservationIgnored private(set) var generation = 0
    @ObservationIgnored private var finishedRunKey: RunKey?
    @ObservationIgnored private var scratch: ScratchDirectory?
    /// The folder holding the current run's copies.
    @ObservationIgnored private var outputFolder: URL?
    /// The run in progress; at most one runs at a time.
    @ObservationIgnored private var currentRun: (id: Int, task: Task<Void, Never>)?
    @ObservationIgnored private var runCount = 0
    /// Whether the latest change was to the quality only, so the next run
    /// waits ``qualityDebounce`` for the slider to settle.
    @ObservationIgnored private var waitsForQualityToSettle = false
    /// The debounce wait in progress; ending the drag cancels it.
    @ObservationIgnored private var settleWait: Task<Void, Never>?

    /// Called with the options just before a run starts converting. The
    /// share screen records them, so a run that ends the extension is not
    /// started again on its own next time.
    @ObservationIgnored var onRunStart: ((ImageToolsOptions) -> Void)?
    /// Called when a run that started has ended, with its options and
    /// whether it converted every image and published the copies.
    @ObservationIgnored var onRunEnd: ((_ options: ImageToolsOptions, _ succeeded: Bool) -> Void)?

    private let workParent: URL
    /// The largest output in pixels, or `nil` for no limit; the share
    /// extension sets ``ImageProcessor/shareExtensionPixelBudget``. Each
    /// format's own budget applies below it (see ``sizeLimit``).
    private let pixelBudget: Int?
    @ObservationIgnored private let processor: Job
    /// Times the quality debounce; tests pass one they control.
    @ObservationIgnored private let clock: any Clock<Duration>

    /// Creates a model.
    ///
    /// - Parameters:
    ///   - files: Images already on disk, such as shared ones. They are read
    ///     in place, never moved or deleted.
    ///   - options: The starting options, e.g. the saved ones.
    ///   - workParent: Where the model creates its work directory.
    ///   - pixelBudget: The largest output in pixels, or `nil`.
    ///   - processor: Processes one image; tests pass one they control.
    ///   - clock: Times the quality debounce; tests pass one they control.
    ///   - saver: Saves to Photos; nil for the device's photo library.
    ///     Tests pass one with a fake library. Built in the body, not as a
    ///     default argument, so it is made on the main actor.
    init(
        files: [URL] = [],
        options: ImageToolsOptions = ImageToolsOptions(),
        workParent: URL = WorkDirectory.temporaryParent(),
        pixelBudget: Int? = nil,
        processor: Processor? = nil,
        clock: any Clock<Duration> = ContinuousClock(),
        saver: PhotoLibrarySaver? = nil
    ) {
        self.saver = saver ?? PhotoLibrarySaver()
        self.options = options.sanitized
        self.workParent = workParent
        self.pixelBudget = pixelBudget
        self.clock = clock
        if let processor {
            self.processor = { input, options, outputDirectory, pixelBudget, _, usedNames in
                try await processor(input, options, outputDirectory, pixelBudget, &usedNames)
            }
        } else {
            self.processor = { input, options, outputDirectory, pixelBudget, sourceInfo, usedNames in
                try ImageProcessor.process(
                    input,
                    options: options,
                    outputDirectory: outputDirectory,
                    pixelBudget: pixelBudget,
                    auxiliary: sourceInfo?.auxiliary,
                    usedNames: &usedNames
                )
            }
        }
        self.items = files.prefix(ImageToolsEngine.maxImages).map { Item(file: $0, byteSize: Self.fileSize($0)) }
    }

    // MARK: - Derived state

    var remainingCapacity: Int { max(0, ImageToolsEngine.maxImages - items.count) }

    var runKey: RunKey { RunKey(options: options, items: items.map(\.id)) }

    /// What the pixel budget means for these images; `nil` when there is no
    /// budget, as in the app, where full size is always allowed.
    ///
    /// The budget is the output format's
    /// (``ShareSheetSizeLimit/budget(for:sourceTypes:)``), never above the
    /// model's own ``pixelBudget``.
    var sizeLimit: ShareSheetSizeLimit? {
        pixelBudget.map { cap in
            let formatBudget = ShareSheetSizeLimit.budget(
                for: options.sanitized.format,
                sourceTypes: items.compactMap { $0.sourceInfo?.type }
            )
            return ShareSheetSizeLimit(sizes: items.compactMap(\.pixelSize), pixelBudget: min(cap, formatBudget))
        }
    }

    /// The options a run uses for `item`: ``options``, with the size
    /// replaced for this session when that image would go over the pixel
    /// budget (see ``ShareSheetSizeLimit``).
    func effectiveOptions(for item: Item) -> ImageToolsOptions {
        sizeLimit?.effectiveOptions(for: options, size: item.pixelSize) ?? options
    }

    /// The current copies in item order, for Share, Save to Photos and
    /// Save to Files.
    var outputFiles: [URL] { items.compactMap(\.result?.outputURL) }

    /// Whether every image has a copy for the current options; the actions
    /// are enabled only then.
    var allProcessed: Bool { !items.isEmpty && items.allSatisfy { $0.result != nil } }

    /// The total bytes of the originals and of the copies, once every
    /// image has a copy.
    var totals: (original: Int, output: Int)? {
        guard allProcessed else { return nil }
        return Self.sum(items.compactMap(\.result))
    }

    /// The totals the Total row shows: ``totals``, or while new copies are
    /// made, the totals of the copies they replace, dimmed.
    /// `nil` when some image has neither.
    var shownTotals: (original: Int, output: Int, isUpdating: Bool)? {
        guard !items.isEmpty else { return nil }
        let shown = items.compactMap(\.shownResult)
        guard shown.count == items.count else { return nil }
        let sum = Self.sum(shown)
        return (sum.original, sum.output, !allProcessed)
    }

    /// The largest chosen image's size in bytes: the most a Target Size can
    /// be. `nil` before any image is chosen, when Target Size is disabled.
    var largestInputBytes: Int? {
        items.map(\.byteSize).max().map { max($0, 1) }
    }

    /// A file's size in bytes, or 0 when it can't be read.
    nonisolated static func fileSize(_ url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    /// Whether some row shows a previous copy's numbers while its new copy
    /// is made; the Images header then shows a spinner.
    var isUpdating: Bool {
        items.contains(where: \.isUpdating)
    }

    private static func sum(_ results: [ImageToolsResult]) -> (original: Int, output: Int) {
        (results.reduce(0) { $0 + $1.originalByteSize }, results.reduce(0) { $0 + $1.byteSize })
    }

    // MARK: - Adding and removing images

    /// Shows the loading state at once, while the photo picker is still
    /// transferring the photos, which can take a while for photos in
    /// iCloud, before ``importFiles(_:securityScoped:removeSourceFolder:)``.
    /// Returns a token for ``transferFinished(token:failed:)`` and
    /// ``isCurrentTransfer(_:)``.
    func beginTransfer() -> Int {
        transferToken += 1
        isImporting = true
        generalMessage = nil
        return transferToken
    }

    /// Whether `token` is still the newest transfer.
    func isCurrentTransfer(_ token: Int) -> Bool { token == transferToken }

    /// Ends a transfer that brought no photos, or says how many of them
    /// didn't arrive, unless a newer transfer has started.
    func transferFinished(token: Int, failed: Int, total: Int) {
        guard token == transferToken else { return }
        isImporting = false
        guard failed > 0 else { return }
        generalMessage = failed == total
            // None arrived: nothing usable happened, an error.
            ? .error(String(localized: "The photos couldn't be loaded. Try again, or choose them from Files.", bundle: .module))
            // Some arrived: a caveat, a warning. Inflection ("1 photo",
            // "2 photos") needs an attributed string.
            : .warning(String(AttributedString(localized: "^[\(failed) photo](inflect: true) couldn't be loaded. Try again, or choose from Files.", bundle: .module).characters))
    }

    /// Copies files into the work directory and adds them, up to
    /// ``ImageToolsEngine/maxImages`` in total.
    func importFiles(_ files: [URL], securityScoped: Bool = false, removeSourceFolder: Bool = false) async {
        let accepted = Array(files.prefix(remainingCapacity))
        if accepted.count < files.count {
            let text = String(localized: "Only \(ImageToolsEngine.maxImages) images can be converted at a time, so some were left out.", bundle: .module)
            // Some images were added: the limit applied, a warning. None
            // were (already full): nothing happened, an error.
            generalMessage = accepted.isEmpty ? .error(text) : .warning(text)
        } else {
            // Everything fits: the last message no longer applies.
            generalMessage = nil
        }
        guard !accepted.isEmpty else { return }

        isImporting = true
        defer { isImporting = false }
        do {
            let inputs = try makeWorkDirectory().url.appending(path: "Inputs", directoryHint: .isDirectory)
            let copies = try await Self.copy(accepted, into: inputs, securityScoped: securityScoped, removeSourceFolder: removeSourceFolder)
            items.append(contentsOf: copies.map { Item(file: $0, ownedFolder: $0.deletingLastPathComponent(), byteSize: Self.fileSize($0)) })
            // The selection changed: the copies made so far are out of date.
            invalidateResults()
        } catch {
            // The copy stops at the first failure and adds no image:
            // nothing usable happened, an error.
            generalMessage = .error(error.localizedDescription)
        }
    }

    /// Removes one image; the others are converted again.
    func remove(_ item: Item) {
        items.removeAll { $0.id == item.id }
        if let folder = item.ownedFolder {
            try? FileManager.default.removeItem(at: folder)
        }
        invalidateResults()
    }

    /// Deletes the work directory with every import and copy, and forgets
    /// all images.
    func tearDown() {
        generation += 1
        isProcessing = false
        scratch = nil
        outputFolder = nil
        finishedRunKey = nil
        items = []
        generalMessage = nil
    }

    /// The work directory, once created; tests use it.
    var workDirectoryURL: URL? { scratch?.directory.url }

    // MARK: - Saving and Start Over

    /// Save to Photos for the current copies. Marks them saved only if
    /// every one of them was saved and they are still the current copies
    /// when the save ends; a partial save, a failure or no access leaves
    /// them unsaved.
    func saveToPhotos() async {
        let files = outputFiles
        let run = generation
        await saver.save(files)
        // The images or options changed during the save: these are no
        // longer the current copies.
        guard run == generation, files == outputFiles, !files.isEmpty else { return }
        if files.allSatisfy({ saver.outcomes[$0] == .saved }) {
            // Every copy is in Photos: a successful export, which also
            // counts toward the App Store review request.
            resultsWereSaved = true
            ReviewPrompt.shared.recordSuccessfulExport()
        }
    }

    /// Records how Save to Files ended: the message to show, and, when files
    /// were saved, that the copies were saved. A cancelled sheet never calls
    /// this.
    func recordFilesExport(_ result: Result<[URL], any Error>) {
        switch result {
        case .success(let urls):
            exportMessage = urls.count == 1
                ? String(localized: "Saved 1 file.", bundle: .module)
                : String(localized: "Saved \(urls.count) files.", bundle: .module)
            // An empty list saved nothing; don't count it. Files saved: a
            // successful export, which also counts toward the review request.
            if !urls.isEmpty {
                resultsWereSaved = true
                ReviewPrompt.shared.recordSuccessfulExport()
            }
        case .failure(let error):
            // Nothing saved: show why; the flag stays as it was.
            exportMessage = String(localized: "The files could not be saved: \(error.localizedDescription)", bundle: .module)
        }
    }

    /// Whether Start Over should ask first: there are copies that were not
    /// saved to Photos or Files. Sharing alone does not count as saving.
    var startOverNeedsConfirmation: Bool {
        !outputFiles.isEmpty && !resultsWereSaved
    }

    /// Back to an empty screen: every image, copy and message goes
    /// (``tearDown()``), and so does what the last save did. The options
    /// stay; they are the user's saved settings.
    func startOver() {
        tearDown()
        forgetSaving()
    }

    /// Forgets the last Save to Photos and Save to Files and the saved
    /// flag; they described copies that no longer exist.
    private func forgetSaving() {
        saver.reset()
        exportMessage = nil
        resultsWereSaved = false
    }

    // MARK: - Processing

    /// Loads a thumbnail for every image that has none yet.
    func loadThumbnails() async {
        for item in items where item.thumbnail == nil {
            let thumbnail = await Self.thumbnail(of: item.file)
            guard let index = items.firstIndex(where: { $0.id == item.id }) else { continue }
            items[index].thumbnail = thumbnail.map { UIImage(cgImage: $0) }
        }
    }

    /// Reads the size and auxiliary data of every image that has none yet,
    /// without decoding. Each image is read once, not once per run.
    func loadSourceInfo() async {
        for item in items where item.sourceInfo == nil {
            let info = await Self.sourceInfo(of: item.file)
            guard let index = items.firstIndex(where: { $0.id == item.id }) else { continue }
            items[index].sourceInfo = info
        }
    }

    /// Tells the model whether the quality slider is being dragged. When
    /// the drag ends, a conversion waiting for the quality to settle starts
    /// at once.
    func qualityEditingChanged(_ isEditing: Bool) {
        guard !isEditing else { return }
        waitsForQualityToSettle = false
        settleWait?.cancel()
    }

    /// Converts every image with the current options into a fresh folder.
    ///
    /// Call it whenever ``runKey`` changes, cancelling the previous call, as
    /// `.task(id:)` does. It waits for a quality change to settle and for
    /// the run in progress to stop, then converts only if the images and
    /// options are still the ones it was called for. A run that is
    /// cancelled, or whose inputs changed while it ran, deletes what it
    /// wrote and publishes nothing.
    func process() async {
        let key = runKey
        let run = generation
        guard finishedRunKey != key else { return }
        isProcessing = true
        defer { if run == generation { isProcessing = false } }

        if waitsForQualityToSettle {
            // Ends early, without error, when the drag ends.
            let wait = Task { [clock] in
                _ = try? await clock.sleep(for: Self.qualityDebounce)
            }
            settleWait = wait
            await withTaskCancellationHandler {
                await wait.value
            } onCancel: {
                wait.cancel()
            }
        }

        // One run at a time: a cancelled run still finishes the step it is
        // in, so wait for it rather than decode a second image beside it.
        while let running = currentRun {
            await running.task.value
        }
        guard run == generation, !Task.isCancelled, finishedRunKey != key else { return }

        runCount += 1
        let id = runCount
        let task = Task { await self.perform(key: key, generation: run, id: id) }
        currentRun = (id, task)
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// One run: converts every image into a fresh folder and publishes the
    /// results if the inputs are unchanged and the run was not cancelled.
    private func perform(key: RunKey, generation run: Int, id: Int) async {
        // Waiting runs resume only once this one is cleared.
        defer { if currentRun?.id == id { currentRun = nil } }
        // Sizes come first: they decide the options this run uses.
        await loadSourceInfo()
        await loadThumbnails()
        guard run == generation, !Task.isCancelled, !items.isEmpty else { return }

        let folder: URL
        do {
            folder = try makeWorkDirectory().url.appending(path: "Output-\(UUID().uuidString)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            // No folder for the converted copies, so nothing usable was
            // made: an error.
            generalMessage = .error(error.localizedDescription)
            return
        }

        let jobs = items.map { (file: $0.file, options: effectiveOptions(for: $0), sourceInfo: $0.sourceInfo) }
        // The budget of the formats this run writes.
        let budget = sizeLimit?.pixelBudget
        var succeeded = false
        onRunStart?(key.options)
        defer { onRunEnd?(key.options, succeeded) }
        let results = await Self.run(jobs, into: folder, pixelBudget: budget, using: processor)

        guard run == generation, !Task.isCancelled else {
            try? FileManager.default.removeItem(at: folder)
            return
        }
        succeeded = results.allSatisfy { if case .success = $0 { true } else { false } }

        if let outputFolder {
            try? FileManager.default.removeItem(at: outputFolder)
        }
        outputFolder = folder
        finishedRunKey = key
        for (index, result) in zip(items.indices, results) {
            switch result {
            case .success(let result):
                items[index].result = result
                items[index].previousResult = nil
                items[index].errorMessage = nil
            case .failure(let error):
                items[index].result = nil
                items[index].previousResult = nil
                items[index].errorMessage = error.localizedDescription
            }
        }
    }

    /// Discards every copy, on disk and in ``items``, and starts a new
    /// generation so a run in progress cannot publish.
    private func invalidateResults() {
        generation += 1
        // Every change to the images or options comes through here, so the
        // copies a save described are gone: forget what it did.
        forgetSaving()
        if let outputFolder {
            try? FileManager.default.removeItem(at: outputFolder)
        }
        outputFolder = nil
        finishedRunKey = nil
        isProcessing = false
        // Only a quality change waits to settle; ``options`` sets it again.
        waitsForQualityToSettle = false
        for index in items.indices {
            // Shown dimmed until the new copy replaces it.
            items[index].previousResult = items[index].result ?? items[index].previousResult
            items[index].result = nil
            items[index].errorMessage = nil
        }
    }

    /// Whether only the quality changed, as it does at each slider step.
    private static func onlyQualityChanged(from old: ImageToolsOptions, to new: ImageToolsOptions) -> Bool {
        guard case .quality = old.compression, case .quality = new.compression else { return false }
        var unchanged = old
        unchanged.compression = new.compression
        return unchanged == new
    }

    private func makeWorkDirectory() throws -> WorkDirectory {
        if let scratch { return scratch.directory }
        let directory = try WorkDirectory.create(in: workParent)
        scratch = ScratchDirectory(directory)
        return directory
    }

    // MARK: - Background work

    /// Processes each file in turn with its own options and `processor`,
    /// stopping early when cancelled. Output names are unique within the
    /// run.
    @concurrent
    private nonisolated static func run(
        _ jobs: [(file: URL, options: ImageToolsOptions, sourceInfo: ImageProcessor.SourceInfo?)],
        into folder: URL,
        pixelBudget: Int?,
        using processor: Job
    ) async -> [Result<ImageToolsResult, any Error>] {
        var usedNames: Set<String> = []
        var results: [Result<ImageToolsResult, any Error>] = []
        for job in jobs {
            if Task.isCancelled { break }
            do {
                results.append(.success(try await processor(job.file, job.options, folder, pixelBudget, job.sourceInfo, &usedNames)))
            } catch {
                results.append(.failure(error))
            }
        }
        return results
    }

    /// An image's upright size and auxiliary data, off the main actor.
    @concurrent
    nonisolated static func sourceInfo(of file: URL) async -> ImageProcessor.SourceInfo? {
        ImageProcessor.sourceInfo(of: file)
    }

    /// A small, upright thumbnail, decoded at thumbnail size only.
    @concurrent
    nonisolated static func thumbnail(of file: URL) async -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 160,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), options as CFDictionary)
    }

    /// Copies files into numbered folders inside `inputs`, so two images
    /// with the same name never collide.
    @concurrent
    nonisolated static func copy(_ files: [URL], into inputs: URL, securityScoped: Bool, removeSourceFolder: Bool) async throws -> [URL] {
        let manager = FileManager.default
        try manager.createDirectory(at: inputs, withIntermediateDirectories: true)
        var copies: [URL] = []
        for file in files {
            let folder = inputs.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            try manager.createDirectory(at: folder, withIntermediateDirectories: false)
            let destination = folder.appending(path: file.lastPathComponent)
            let accessing = securityScoped && file.startAccessingSecurityScopedResource()
            defer { if accessing { file.stopAccessingSecurityScopedResource() } }
            try manager.copyItem(at: file, to: destination)
            if removeSourceFolder {
                try? manager.removeItem(at: file.deletingLastPathComponent())
            }
            copies.append(destination)
        }
        return copies
    }
}

extension ImageToolsModel {
    /// A problem that is not about one image, with its severity, using the
    /// app's rule: if nothing usable happened it is an error; if something
    /// worked but with a caveat (images left out at the limit, some photos
    /// that didn't arrive) it is a warning. This module's own type, kept
    /// separate from the other tools'.
    struct GeneralMessage: Equatable, Sendable {
        /// How serious the message is; decides its status line style.
        enum Severity: Equatable, Sendable {
            /// Something worked, with a caveat.
            case warning
            /// Nothing usable happened.
            case error
        }

        /// The text shown, unchanged from what the code set.
        let text: String
        let severity: Severity

        /// A caveat: something worked.
        static func warning(_ text: String) -> Self { Self(text: text, severity: .warning) }
        /// A failure: nothing usable happened.
        static func error(_ text: String) -> Self { Self(text: text, severity: .error) }
    }
}
