import Foundation
import ImageIO
import Observation
import PenknifeCore
import PenknifeUI
import PhotoMetadata
import UIKit

/// The state behind the Photo Privacy screens: the chosen images, what
/// each contains, and the cleaned copies.
///
/// The model owns one ``WorkDirectory``. Images added with
/// ``importFiles(_:)`` are copied into it, and every cleaning run writes
/// its copies into a fresh folder inside it. Images passed to
/// ``init(files:workParent:)`` stay where they are and are never deleted
/// by the model. Reading and cleaning run off the main actor.
///
/// The work directory lives exactly as long as the model: it is deleted
/// by ``tearDown()`` or when the model is released. A screen keeps its
/// model in `@State`, so switching tabs or going to the background keeps
/// the photos, and closing the screen deletes them.
///
/// Cleaned copies always match the current photos and mode. Changing
/// either deletes the copies at once, so nothing stale can be shared or
/// saved, and a run that started before the change never publishes: each
/// run records the model's ``generation`` and discards its results when
/// the generation has moved on.
///
/// Runs never overlap. Cancelling a run stops it before its next image,
/// but an image already being cleaned finishes, so a new run waits for the
/// one in progress. Only the newest request then starts: ``clean()`` calls
/// for inputs that changed while they waited return without running, as in
/// ``ImageToolsModel``.
@MainActor
@Observable
final class PhotoPrivacyModel {
    /// Writes one cleaned copy; ``PhotoMetadataStripper/strip(_:mode:outputDirectory:)``
    /// unless a test passes its own.
    typealias Stripper = @Sendable (_ input: URL, _ mode: StripMode, _ outputDirectory: URL) async throws -> StripResult

    /// One chosen image.
    struct Item: Identifiable {
        let id = UUID()

        /// The image to clean. It is only ever read.
        let file: URL

        /// The model's own folder holding `file`, deleted with the item;
        /// `nil` for files the model does not own.
        var ownedFolder: URL?

        /// A small preview, once loaded.
        var thumbnail: UIImage?

        /// What the original contains, once read.
        var summary: ImageMetadataSummary?

        /// The cleaned copy for the current mode, once written.
        var result: StripResult?

        /// Why reading or cleaning failed.
        var errorMessage: String?

        /// Whether the image can only be cleaned in the app: it needs a
        /// re-encode larger than the share sheet allows
        /// (``PhotoPrivacyError/needsAppToClean(name:)``).
        var needsApp = false

        /// The name shown for the image.
        var name: String { file.lastPathComponent }
    }

    /// Which metadata the copies leave out. Both the app and the share
    /// extension screens start from the shared ``StripMode/default``.
    /// Changing it discards the copies made for the previous mode.
    var mode: StripMode = .default {
        didSet {
            if mode != oldValue { invalidateResults() }
        }
    }

    /// The chosen images, in the order they were added.
    private(set) var items: [Item] = []

    /// Whether a cleaning run is in progress.
    private(set) var isCleaning = false

    /// Whether images are being imported, from the moment they are chosen:
    /// ``beginTransfer()`` sets it before the photo picker's transfer ends.
    private(set) var isImporting = false

    /// Counts transfers, so a late one never ends a newer one's loading.
    /// As in Image Tools.
    @ObservationIgnored private var transferToken = 0

    /// A problem that is not about one image, such as an import failure,
    /// with its severity (``GeneralMessage``).
    private(set) var generalMessage: GeneralMessage?

    // MARK: Saving state
    // Kept in the model, not the screen, so a screen created again after a
    // width change still shows what the last save did and Start Over still
    // knows whether the cleaned copies were saved.

    /// Saves the cleaned copies to Photos with add-only access and keeps
    /// each file's outcome, the summary and any access problem.
    let saver: PhotoLibrarySaver
    /// Whether every current cleaned copy was saved to Photos. Photo
    /// Privacy has no Save to Files, so this is the only way to save.
    /// Sharing does not set it: a `ShareLink` reports nothing back. Cleared
    /// whenever the copies change (``invalidateResults()``) and by
    /// ``startOver()``.
    private(set) var resultsWereSaved = false

    /// The parent folder for the model's work directory.
    private let workParent: URL

    /// Owns the work directory, which is created on first use. Releasing
    /// it, in ``tearDown()`` or together with the model, deletes the
    /// directory. Not observed: no view reads it.
    @ObservationIgnored private var scratch: ScratchDirectory?

    /// The folder holding the current run's cleaned copies.
    private var outputFolder: URL?

    /// The ``cleaningKey`` of the last run that finished. The cleaning
    /// task restarts each time the screen appears again, for example
    /// after a tab switch, and this lets it keep results that are still
    /// current instead of cleaning every photo again.
    @ObservationIgnored private var finishedCleaningKey: [String]?

    /// Counts changes to the photos or mode. A cleaning run publishes its
    /// results only if this is unchanged when it finishes.
    @ObservationIgnored private(set) var generation = 0

    /// Writes each cleaned copy.
    @ObservationIgnored private let stripper: Stripper

    /// The run in progress; at most one runs at a time.
    @ObservationIgnored private var currentRun: (id: Int, task: Task<Void, Never>)?
    @ObservationIgnored private var runCount = 0

    /// Creates a model.
    ///
    /// - Parameters:
    ///   - files: Images that are already on disk, such as those shared
    ///     into the extension. They are read in place, never moved or
    ///     deleted.
    ///   - workParent: Where the model creates its work directory.
    ///   - reencodePixelLimit: The largest image to decode and encode again,
    ///     or `nil` for no limit. The share sheet passes
    ///     ``PhotoMetadataStripper/shareExtensionReencodePixelLimit``; larger
    ///     images that need it are marked ``Item/needsApp``.
    ///   - stripper: Writes each cleaned copy; tests pass one they control.
    ///   - saver: Saves to Photos; nil for the device's photo library.
    ///     Tests pass one with a fake library. Built in the body, not as a
    ///     default argument, so it is made on the main actor.
    init(
        files: [URL] = [],
        workParent: URL = WorkDirectory.temporaryParent(),
        reencodePixelLimit: Int? = nil,
        stripper: Stripper? = nil,
        saver: PhotoLibrarySaver? = nil
    ) {
        self.saver = saver ?? PhotoLibrarySaver()
        self.workParent = workParent
        self.stripper = stripper ?? { input, mode, outputDirectory in
            try PhotoMetadataStripper.strip(input, mode: mode, outputDirectory: outputDirectory, maxReencodePixels: reencodePixelLimit)
        }
        self.items = files.prefix(PhotoPrivacyEngine.maxImages).map { Item(file: $0) }
    }

    /// How many more images can be added.
    var remainingCapacity: Int {
        max(0, PhotoPrivacyEngine.maxImages - items.count)
    }

    /// The cleaned copies of the current run, in item order.
    var cleanedFiles: [URL] {
        items.compactMap(\.result?.outputURL)
    }

    /// Whether every image has a cleaned copy for the current mode.
    var allCleaned: Bool {
        !items.isEmpty && items.allSatisfy { $0.result != nil }
    }

    /// Whether some image can only be cleaned in the app with the current
    /// mode, so the photos are best finished there.
    var needsApp: Bool {
        items.contains(where: \.needsApp)
    }

    /// Identifies the inputs to a cleaning run; a change starts a new run.
    var cleaningKey: [String] {
        [mode.rawValue] + items.map(\.id.uuidString)
    }

    // MARK: - Adding images

    /// Shows the loading state at once, while the photo picker is still
    /// transferring the photos, which can take a while for photos in
    /// iCloud, before ``importFiles(_:securityScoped:removeSourceFolder:)``.
    /// Returns a token for ``transferFinished(token:failed:total:)`` and
    /// ``isCurrentTransfer(_:)``. Matches Image Tools.
    func beginTransfer() -> Int {
        transferToken += 1
        isImporting = true
        generalMessage = nil
        return transferToken
    }

    /// Whether `token` is still the newest transfer.
    func isCurrentTransfer(_ token: Int) -> Bool { token == transferToken }

    /// Ends a transfer that brought no photos, or says how many of them
    /// didn't arrive, unless a newer transfer has started. The wording is
    /// Image Tools'.
    func transferFinished(token: Int, failed: Int, total: Int) {
        guard token == transferToken else { return }
        isImporting = false
        // Every photo arrived: nothing to report.
        guard failed > 0 else { return }
        generalMessage = failed == total
            // None arrived: nothing usable happened, an error.
            ? .error(String(localized: "The photos couldn't be loaded. Try again, or choose them from Files.", bundle: .module))
            // Some arrived: a caveat, a warning. Inflection ("1 photo",
            // "2 photos") needs an attributed string.
            : .warning(String(AttributedString(localized: "^[\(failed) photo](inflect: true) couldn't be loaded. Try again, or choose from Files.", bundle: .module).characters))
    }

    /// Copies files into the work directory and adds them, up to the
    /// limit of ``PhotoPrivacyEngine/maxImages`` images in total.
    ///
    /// - Parameters:
    ///   - files: The files to add.
    ///   - securityScoped: Whether the files come from the Files app and
    ///     need security-scoped access while they are copied.
    ///   - removeSourceFolder: Whether each file's folder is a temporary
    ///     one to delete after the copy.
    func importFiles(_ files: [URL], securityScoped: Bool = false, removeSourceFolder: Bool = false) async {
        let accepted = Array(files.prefix(remainingCapacity))
        if accepted.count < files.count {
            let text = String(localized: "Only \(PhotoPrivacyEngine.maxImages) images can be cleaned at a time, so some were left out.", bundle: .module)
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
            items.append(contentsOf: copies.map { Item(file: $0, ownedFolder: $0.deletingLastPathComponent()) })
            // The selection changed: the copies made so far are out of date.
            invalidateResults()
        } catch {
            // The copy stops at the first failure and adds no image:
            // nothing usable happened, an error.
            generalMessage = .error(error.localizedDescription)
        }
    }

    /// Removes one image, and the cleaned copies of the whole selection,
    /// which is cleaned again without it.
    func remove(_ item: Item) {
        items.removeAll { $0.id == item.id }
        if let folder = item.ownedFolder {
            try? FileManager.default.removeItem(at: folder)
        }
        invalidateResults()
    }

    /// Discards every cleaned copy, on disk and in ``items``, and starts a
    /// new generation so a run still in progress cannot publish.
    ///
    /// Called whenever the photos or the mode change. Share and Save are
    /// enabled only by ``allCleaned``, which is false from here until a
    /// run for the current inputs finishes.
    private func invalidateResults() {
        generation += 1
        // Every change to the photos or the mode comes through here, so the
        // copies a save described are gone: forget what it did.
        forgetSaving()
        if let outputFolder {
            try? FileManager.default.removeItem(at: outputFolder)
        }
        outputFolder = nil
        finishedCleaningKey = nil
        // The discarded run no longer counts; the next one sets this again.
        isCleaning = false
        for index in items.indices {
            items[index].result = nil
            items[index].needsApp = false
            // Cleaning errors belong to the old run; reading errors stay.
            if items[index].summary != nil {
                items[index].errorMessage = nil
            }
        }
    }

    // MARK: - Reading and cleaning

    /// Loads the thumbnail and summary of every image that has none yet.
    func inspectNewItems() async {
        for item in items where item.summary == nil && item.errorMessage == nil {
            let inspection = await Self.inspect(item.file)
            guard let index = items.firstIndex(where: { $0.id == item.id }) else { continue }
            items[index].thumbnail = inspection.thumbnail.map { UIImage(cgImage: $0) }
            switch inspection.summary {
            case .success(let summary): items[index].summary = summary
            case .failure(let error): items[index].errorMessage = error.localizedDescription
            }
        }
    }

    /// Writes cleaned copies of every image for the current mode into a
    /// fresh folder, replacing the previous run's copies.
    ///
    /// A run that is cancelled, or whose inputs changed while it ran,
    /// deletes what it wrote and publishes nothing; the change has already
    /// discarded the previous results.
    func clean() async {
        // The inputs this run cleans, recorded before any await.
        let key = cleaningKey
        let run = generation
        guard finishedCleaningKey != key else { return }
        // Shown while this request waits for the run in progress, too. A
        // discarded request leaves the flag to the one that replaced it.
        isCleaning = true
        defer { if run == generation { isCleaning = false } }

        // One run at a time: a cancelled run still finishes the image it is
        // on, so wait for it rather than decode a second image beside it.
        while let running = currentRun {
            await running.task.value
        }
        guard run == generation, !Task.isCancelled, finishedCleaningKey != key else { return }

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

    /// One run: cleans every image into a fresh folder and publishes the
    /// results if the inputs are unchanged and the run was not cancelled.
    private func perform(key: [String], generation run: Int, id: Int) async {
        // Waiting runs resume only once this one is cleared.
        defer { if currentRun?.id == id { currentRun = nil } }
        await inspectNewItems()
        guard run == generation, !Task.isCancelled else { return }
        let pending = items.filter { $0.summary != nil }
        guard !pending.isEmpty else { return }

        let folder: URL
        do {
            folder = try makeWorkDirectory().url.appending(path: "Cleaned-\(UUID().uuidString)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            // No folder for the cleaned copies, so nothing usable was
            // made: an error.
            generalMessage = .error(error.localizedDescription)
            return
        }

        let results = await Self.strip(pending.map(\.file), mode: mode, into: folder, using: stripper)

        // Late results for inputs that are no longer current are deleted,
        // never shown.
        guard run == generation, !Task.isCancelled else {
            try? FileManager.default.removeItem(at: folder)
            return
        }

        // The run finished: its folder replaces the previous one.
        if let outputFolder {
            try? FileManager.default.removeItem(at: outputFolder)
        }
        outputFolder = folder
        finishedCleaningKey = key
        for (item, result) in zip(pending, results) {
            guard let index = items.firstIndex(where: { $0.id == item.id }) else { continue }
            switch result {
            case .success(let result):
                items[index].result = result
                items[index].errorMessage = nil
                items[index].needsApp = false
            case .failure(let error):
                items[index].result = nil
                items[index].errorMessage = error.localizedDescription
                items[index].needsApp = (error as? PhotoPrivacyError).map { if case .needsAppToClean = $0 { true } else { false } } ?? false
            }
        }
    }

    // MARK: - Cleanup

    /// Deletes the work directory, with every imported image and cleaned
    /// copy, and forgets all images.
    func tearDown() {
        // A run still in progress must not publish into the empty list.
        generation += 1
        isCleaning = false
        // The only reference: releasing it deletes the directory.
        scratch = nil
        outputFolder = nil
        finishedCleaningKey = nil
        items = []
        generalMessage = nil
    }

    private func makeWorkDirectory() throws -> WorkDirectory {
        if let scratch { return scratch.directory }
        let directory = try WorkDirectory.create(in: workParent)
        scratch = ScratchDirectory(directory)
        return directory
    }

    /// The work directory, when one has been created; tests use it to
    /// check when it is deleted.
    var workDirectoryURL: URL? { scratch?.directory.url }

    // MARK: - Saving and Start Over

    /// Save to Photos for the current cleaned copies. Marks them saved only
    /// if every one was saved and they are still the current copies when
    /// the save ends; a partial save, a failure or no access leaves them
    /// unsaved.
    func saveToPhotos() async {
        let files = cleanedFiles
        let run = generation
        await saver.save(files)
        // The photos or the mode changed during the save: these are no
        // longer the current copies.
        guard run == generation, files == cleanedFiles, !files.isEmpty else { return }
        if files.allSatisfy({ saver.outcomes[$0] == .saved }) {
            // Every cleaned copy is in Photos: a successful export, which
            // also counts toward the App Store review request.
            resultsWereSaved = true
            ReviewPrompt.shared.recordSuccessfulExport()
        }
    }

    /// Whether Start Over should ask first: there are cleaned copies that
    /// were not all saved to Photos. Sharing alone does not count.
    var startOverNeedsConfirmation: Bool {
        !cleanedFiles.isEmpty && !resultsWereSaved
    }

    /// Back to an empty screen: every photo, cleaned copy and message goes
    /// (``tearDown()``), and so does what the last save did. The strip
    /// mode stays; it is the user's choice, not part of the photos.
    func startOver() {
        tearDown()
        forgetSaving()
    }

    /// Forgets the last Save to Photos and the saved flag; they described
    /// copies that no longer exist.
    private func forgetSaving() {
        saver.reset()
        resultsWereSaved = false
    }

    // MARK: - Background work

    /// A thumbnail and metadata summary for one file.
    struct Inspection: Sendable {
        let thumbnail: CGImage?
        let summary: Result<ImageMetadataSummary, any Error>
    }

    /// Reads a file's metadata and a small, upright thumbnail.
    @concurrent
    nonisolated static func inspect(_ file: URL) async -> Inspection {
        let summary = Result { try ImageMetadataSummary.read(from: file) }
        var thumbnail: CGImage?
        if let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 160,
            ]
            thumbnail = CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), options as CFDictionary)
        }
        return Inspection(thumbnail: thumbnail, summary: summary)
    }

    /// Cleans each file in turn with `stripper`, stopping early when
    /// cancelled.
    @concurrent
    nonisolated static func strip(_ files: [URL], mode: StripMode, into folder: URL, using stripper: Stripper) async -> [Result<StripResult, any Error>] {
        var results: [Result<StripResult, any Error>] = []
        for file in files {
            if Task.isCancelled { break }
            do {
                results.append(.success(try await stripper(file, mode, folder)))
            } catch {
                results.append(.failure(error))
            }
        }
        return results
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

extension PhotoPrivacyModel {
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
