import Foundation
import ImageIO
import ImageTools
import Observation
import PenknifeCore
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
///   when it has moved on.
/// - Images are processed off the main actor, one at a time.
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
        /// The upright size, once read; only read under a pixel budget.
        var pixelSize: ImagePixelSize?
        /// The converted copy for the current options, once written.
        var result: ImageToolsResult?
        /// Why the image could not be converted.
        var errorMessage: String?

        var name: String { file.lastPathComponent }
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
            if options != oldValue { invalidateResults() }
        }
    }

    private(set) var items: [Item] = []
    /// Whether a run is in progress.
    private(set) var isProcessing = false
    /// Whether images are being imported.
    private(set) var isImporting = false
    /// A problem that is not about one image, such as an import failure.
    private(set) var generalMessage: String?

    /// Counts changes to the images or options; a run publishes only if
    /// this is unchanged when it finishes.
    @ObservationIgnored private(set) var generation = 0
    @ObservationIgnored private var finishedRunKey: RunKey?
    @ObservationIgnored private var scratch: ScratchDirectory?
    /// The folder holding the current run's copies.
    @ObservationIgnored private var outputFolder: URL?

    private let workParent: URL
    /// The largest output in pixels, or `nil` for no limit; the share
    /// extension sets ``ImageProcessor/shareExtensionPixelBudget``.
    private let pixelBudget: Int?
    @ObservationIgnored private let processor: Processor

    /// Creates a model.
    ///
    /// - Parameters:
    ///   - files: Images already on disk, such as shared ones. They are read
    ///     in place, never moved or deleted.
    ///   - options: The starting options, e.g. the saved ones.
    ///   - workParent: Where the model creates its work directory.
    ///   - pixelBudget: The largest output in pixels, or `nil`.
    ///   - processor: Processes one image; tests pass one they control.
    init(
        files: [URL] = [],
        options: ImageToolsOptions = ImageToolsOptions(),
        workParent: URL = WorkDirectory.temporaryParent(),
        pixelBudget: Int? = nil,
        processor: Processor? = nil
    ) {
        self.options = options.sanitized
        self.workParent = workParent
        self.pixelBudget = pixelBudget
        self.processor = processor ?? { input, options, outputDirectory, pixelBudget, usedNames in
            try ImageProcessor.process(input, options: options, outputDirectory: outputDirectory, pixelBudget: pixelBudget, usedNames: &usedNames)
        }
        self.items = files.prefix(ImageToolsEngine.maxImages).map { Item(file: $0) }
    }

    // MARK: - Derived state

    var remainingCapacity: Int { max(0, ImageToolsEngine.maxImages - items.count) }

    var runKey: RunKey { RunKey(options: options, items: items.map(\.id)) }

    /// What the pixel budget means for these images; `nil` when there is no
    /// budget, as in the app, where full size is always allowed.
    var sizeLimit: ShareSheetSizeLimit? {
        pixelBudget.map { ShareSheetSizeLimit(sizes: items.compactMap(\.pixelSize), pixelBudget: $0) }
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
        let results = items.compactMap(\.result)
        return (results.reduce(0) { $0 + $1.originalByteSize }, results.reduce(0) { $0 + $1.byteSize })
    }

    // MARK: - Adding and removing images

    /// Copies files into the work directory and adds them, up to
    /// ``ImageToolsEngine/maxImages`` in total.
    func importFiles(_ files: [URL], securityScoped: Bool = false, removeSourceFolder: Bool = false) async {
        let accepted = Array(files.prefix(remainingCapacity))
        generalMessage = accepted.count < files.count
            ? String(localized: "Only \(ImageToolsEngine.maxImages) images can be converted at a time, so some were left out.", bundle: .module)
            : nil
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

    // MARK: - Processing

    /// Loads a thumbnail for every image that has none yet.
    func loadThumbnails() async {
        for item in items where item.thumbnail == nil {
            let thumbnail = await Self.thumbnail(of: item.file)
            guard let index = items.firstIndex(where: { $0.id == item.id }) else { continue }
            items[index].thumbnail = thumbnail.map { UIImage(cgImage: $0) }
        }
    }

    /// Reads the size of every image that has none yet, without decoding.
    func loadPixelSizes() async {
        for item in items where item.pixelSize == nil {
            let size = await Self.pixelSize(of: item.file)
            guard let index = items.firstIndex(where: { $0.id == item.id }) else { continue }
            items[index].pixelSize = size
        }
    }

    /// Converts every image with the current options into a fresh folder.
    ///
    /// A run that is cancelled, or whose inputs changed while it ran,
    /// deletes what it wrote and publishes nothing.
    func process() async {
        let key = runKey
        let run = generation
        guard finishedRunKey != key else { return }
        // Sizes come first: they decide the options this run uses.
        if pixelBudget != nil { await loadPixelSizes() }
        await loadThumbnails()
        guard run == generation, !Task.isCancelled, !items.isEmpty else { return }

        let folder: URL
        do {
            folder = try makeWorkDirectory().url.appending(path: "Output-\(UUID().uuidString)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            generalMessage = error.localizedDescription
            return
        }

        isProcessing = true
        defer { if run == generation { isProcessing = false } }
        let jobs = items.map { (file: $0.file, options: effectiveOptions(for: $0)) }
        let results = await Self.run(jobs, into: folder, pixelBudget: pixelBudget, using: processor)

        guard run == generation, !Task.isCancelled else {
            try? FileManager.default.removeItem(at: folder)
            return
        }

        if let outputFolder {
            try? FileManager.default.removeItem(at: outputFolder)
        }
        outputFolder = folder
        finishedRunKey = key
        for (index, result) in zip(items.indices, results) {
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

    /// Discards every copy, on disk and in ``items``, and starts a new
    /// generation so a run in progress cannot publish.
    private func invalidateResults() {
        generation += 1
        if let outputFolder {
            try? FileManager.default.removeItem(at: outputFolder)
        }
        outputFolder = nil
        finishedRunKey = nil
        isProcessing = false
        for index in items.indices {
            items[index].result = nil
            items[index].errorMessage = nil
        }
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
    nonisolated static func run(
        _ jobs: [(file: URL, options: ImageToolsOptions)],
        into folder: URL,
        pixelBudget: Int?,
        using processor: Processor
    ) async -> [Result<ImageToolsResult, any Error>] {
        var usedNames: Set<String> = []
        var results: [Result<ImageToolsResult, any Error>] = []
        for job in jobs {
            if Task.isCancelled { break }
            do {
                results.append(.success(try await processor(job.file, job.options, folder, pixelBudget, &usedNames)))
            } catch {
                results.append(.failure(error))
            }
        }
        return results
    }

    /// An image's upright size, off the main actor.
    @concurrent
    nonisolated static func pixelSize(of file: URL) async -> ImagePixelSize? {
        ImageProcessor.pixelSize(of: file)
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
