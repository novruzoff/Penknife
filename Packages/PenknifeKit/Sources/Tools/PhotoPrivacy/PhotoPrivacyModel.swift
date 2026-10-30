import Foundation
import ImageIO
import Observation
import PenknifeCore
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

    /// Whether images are being imported.
    private(set) var isImporting = false

    /// A problem that is not about one image, such as an import failure.
    private(set) var generalMessage: String?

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

    /// Creates a model.
    ///
    /// - Parameters:
    ///   - files: Images that are already on disk, such as those shared
    ///     into the extension. They are read in place, never moved or
    ///     deleted.
    ///   - workParent: Where the model creates its work directory.
    ///   - stripper: Writes each cleaned copy; tests pass one they control.
    init(files: [URL] = [], workParent: URL = WorkDirectory.temporaryParent(), stripper: Stripper? = nil) {
        self.workParent = workParent
        self.stripper = stripper ?? { input, mode, outputDirectory in
            try PhotoMetadataStripper.strip(input, mode: mode, outputDirectory: outputDirectory)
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

    /// Identifies the inputs to a cleaning run; a change starts a new run.
    var cleaningKey: [String] {
        [mode.rawValue] + items.map(\.id.uuidString)
    }

    // MARK: - Adding images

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
            generalMessage = String(localized: "Only \(PhotoPrivacyEngine.maxImages) images can be cleaned at a time, so some were left out.")
        } else {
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
            generalMessage = error.localizedDescription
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
        if let outputFolder {
            try? FileManager.default.removeItem(at: outputFolder)
        }
        outputFolder = nil
        finishedCleaningKey = nil
        // The discarded run no longer counts; the next one sets this again.
        isCleaning = false
        for index in items.indices {
            items[index].result = nil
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
        await inspectNewItems()
        guard run == generation, !Task.isCancelled else { return }
        let pending = items.filter { $0.summary != nil }
        guard !pending.isEmpty else { return }

        let folder: URL
        do {
            folder = try makeWorkDirectory().url.appending(path: "Cleaned-\(UUID().uuidString)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            generalMessage = error.localizedDescription
            return
        }

        isCleaning = true
        // A discarded run leaves the flag to the run that replaced it.
        defer { if run == generation { isCleaning = false } }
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
            case .failure(let error):
                items[index].result = nil
                items[index].errorMessage = error.localizedDescription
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

/// Deletes a ``WorkDirectory`` when the last reference to it goes away.
///
/// ``PhotoPrivacyModel`` keeps its work directory in one of these, so the
/// directory is deleted whenever the model is released, without relying
/// on `onDisappear`, which also runs when the user only switches tabs.
///
/// The cleanup is not a `deinit` on the model itself. The model is
/// `@MainActor`, and its plain `deinit` is nonisolated, so it could not
/// read the model's main-actor state. Swift 6.2 and later also offer an
/// `isolated deinit`, but when the last release happens off the main
/// actor, that deinit is scheduled to run later on the main actor, which
/// makes deletion asynchronous. This class is `Sendable` and holds only a
/// `Sendable` value, so its nonisolated `deinit` deletes the directory
/// synchronously on whichever thread releases it.
final class ScratchDirectory: Sendable {
    let directory: WorkDirectory

    init(_ directory: WorkDirectory) {
        self.directory = directory
    }

    deinit {
        // Best effort: a directory that is already gone is fine, and the
        // launch-time purge removes anything left behind.
        try? directory.remove()
    }
}
