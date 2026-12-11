import Foundation
import Observation
import PDFKit
import PDFTools
import PenknifeCore

/// The PDF Tools operations, as the screens name them.
public enum PDFOperation: String, Sendable, CaseIterable, Identifiable {
    case merge, editPages, imagesToPDF, toImages, compress
    /// Markup: Quick Look's full Markup editor (sign, draw, highlight,
    /// add text) on a copy of one PDF. Listed in Debug builds only
    /// (``PDFToolsHome``) and never in the share sheet.
    case markup

    public var id: String { rawValue }
}

/// The files one PDF Tools screen works on, and what it made from them.
///
/// Follows the other tools' rules:
/// - Imported files are copied into the model's own folder
///   (``ScratchDirectory``), deleted when the model is released; shared
///   files are read where they are.
/// - Results always match the current files and options: any change
///   deletes them, and a run that started before the change never
///   publishes (``generation``).
/// - Work runs off the main actor.
///
/// Passwords are kept in memory only, for as long as the screen is open.
@MainActor
@Observable
final class PDFWorkModel {
    /// One input file.
    struct Item: Identifiable {
        let id = UUID()
        let file: URL
        /// The model's own folder holding `file`, deleted with the item.
        var ownedFolder: URL?
        let isPDF: Bool
        /// Page count and size, once read; images have no pages.
        var info: PDFInfo?
        var byteSize: Int
        /// Whether the PDF is locked and no working password is known.
        var needsPassword = false
        var password: String?
        /// Why the file cannot be used.
        var problem: String?

        var name: String { file.lastPathComponent }
        var source: PDFSource { PDFSource(url: file, password: password) }
        var isReady: Bool { problem == nil && !needsPassword }
    }

    /// One file made by a run.
    struct Output: Identifiable, Equatable {
        var id: URL { url }
        let url: URL
        let byteSize: Int
        /// Set for PDFs.
        var result: PDFResult?
    }

    private(set) var items: [Item] = []
    private(set) var outputs: [Output] = []
    /// The operation the outputs belong to.
    private(set) var outputOperation: PDFOperation?
    /// Items that failed in the last run, by name, with the reason.
    private(set) var failures: [String: String] = [:]
    /// What the last Save to Files did, for the Result section; cleared
    /// with the outputs.
    var exportMessage: String?
    /// Whether the current outputs were saved with Save to Files. Set only
    /// by a successful export (``markOutputsExported()``); cleared whenever
    /// the outputs are cleared or replaced. Typed, unlike
    /// ``exportMessage``, which holds the text for both success and
    /// failure. Share does not set it: a `ShareLink` reports nothing back,
    /// so the app can't know a share happened.
    private(set) var outputsWereExported = false
    /// Whether Save to Files is shown. The single source of truth for the
    /// sheet, so the toolbar's Save to Files and the bottom bar's Save
    /// button share one presentation (``PDFResultActions``).
    var isPresentingExporter = false
    private(set) var isWorking = false
    private(set) var progress: Double = 0
    /// A problem that is not about one file, with its severity and where
    /// it came from (``PDFMessage``).
    var message: PDFMessage?

    // Screen state kept with the files, so a screen created again after a
    // width change shows it as it was.
    /// Edit Pages' unsaved page order, deletions and turns. Replaced with a
    /// fresh editor by ``startOver()``, which also forgets the PDF it had
    /// loaded; screens read it through the model, so they follow.
    private(set) var pageEditor = PageEditorModel()
    /// Compress PDF's choice and its last hand-off to Jobs.
    var compression = CompressionState()
    /// The pages, in order and with their turns, that Edit Pages' last
    /// successful Save wrote; nil when no saved PDF exists. The one record
    /// of what has been saved: Save's enabled state and the close button
    /// are both derived from it (``hasUnsavedPageEdits``). Kept here, not
    /// on the screen, so a screen rebuilt after a width change keeps it.
    /// Only Save sets it: Extract writes a selection, not the whole edit.
    /// Cleared with the outputs, since the saved PDF goes with them.
    private(set) var savedEditPages: [PageEditorModel.Page]?

    /// What Compress PDF shows besides the files.
    struct CompressionState {
        var flattensPages = false
        var jobOutcome: PDFJobs.Outcome?
        var jobError: String?
    }

    @ObservationIgnored private(set) var generation = 0
    @ObservationIgnored private var scratch: ScratchDirectory?
    @ObservationIgnored private var outputFolder: URL?
    @ObservationIgnored private var runTask: Task<Void, Never>?
    private let workParent: URL
    /// The most files this screen takes.
    let capacity: Int

    init(files: [URL] = [], workParent: URL = WorkDirectory.temporaryParent(), capacity: Int = PDFToolsEngine.maxItems) {
        self.workParent = workParent
        self.capacity = capacity
        items = files.prefix(capacity).map(Self.item(for:))
    }

    var pdfItems: [Item] { items.filter(\.isPDF) }
    var imageItems: [Item] { items.filter { !$0.isPDF } }
    var remainingCapacity: Int { max(0, capacity - items.count) }
    var allReady: Bool { !items.isEmpty && items.allSatisfy(\.isReady) }

    /// The total pages and bytes of the ready PDFs.
    var totals: (pages: Int, bytes: Int) {
        let ready = items.filter(\.isReady)
        return (ready.compactMap(\.info?.pageCount).reduce(0, +), ready.map(\.byteSize).reduce(0, +))
    }

    /// The outputs if they belong to `operation`.
    func outputs(for operation: PDFOperation) -> [Output] {
        outputOperation == operation ? outputs : []
    }

    // MARK: - Files

    /// Copies `files` into the model's folder and adds them, up to the
    /// capacity.
    func importFiles(_ files: [URL], securityScoped: Bool = false, removeSourceFolder: Bool = false) async {
        let accepted = Array(files.prefix(remainingCapacity))
        if accepted.count < files.count {
            let text = String(localized: "Only \(capacity) files can be used at a time, so some were left out.", bundle: .module)
            // Some files were added: a limit applied, so a warning. None
            // were (the screen is already full): nothing happened, an error.
            message = accepted.isEmpty ? .importError(text) : .importWarning(text)
        } else {
            // Everything fits: the last message no longer applies.
            message = nil
        }
        guard !accepted.isEmpty else { return }
        do {
            let folder = try makeWorkDirectory().url.appending(path: "Inputs", directoryHint: .isDirectory)
            let copies = try await Self.copy(accepted, into: folder, securityScoped: securityScoped, removeSourceFolder: removeSourceFolder)
            items += copies.map { url in
                var item = Self.item(for: url)
                item.ownedFolder = url.deletingLastPathComponent()
                return item
            }
            invalidateOutputs()
            await loadInfo()
        } catch {
            // The copy stops at the first failure and adds no file, so
            // nothing usable happened: an error.
            message = .importError(error.localizedDescription)
        }
    }

    /// Reads page counts and lock state for PDFs that have none yet.
    func loadInfo() async {
        for item in items where item.isPDF && item.info == nil && item.problem == nil && !item.needsPassword {
            let result = await Self.info(item.source)
            guard let index = items.firstIndex(where: { $0.id == item.id }) else { continue }
            switch result {
            case .success(let info):
                items[index].info = info
            case .failure(PDFToolsError.passwordRequired):
                items[index].needsPassword = true
            case .failure(let error):
                items[index].problem = error.localizedDescription
            }
        }
    }

    /// Tries `password` for `item`; returns whether it opened the PDF.
    func unlock(_ item: Item, password: String) async -> Bool {
        let source = PDFSource(url: item.file, password: password)
        let result = await Self.info(source)
        guard let index = items.firstIndex(where: { $0.id == item.id }), case .success(let info) = result else { return false }
        items[index].password = password
        items[index].needsPassword = false
        items[index].info = info
        invalidateOutputs()
        return true
    }

    func remove(at offsets: IndexSet) {
        for index in offsets.sorted(by: >) where items.indices.contains(index) {
            let item = items.remove(at: index)
            if let folder = item.ownedFolder { try? FileManager.default.removeItem(at: folder) }
        }
        invalidateOutputs()
    }

    func move(from offsets: IndexSet, to destination: Int) {
        let moved = offsets.sorted().map { items[$0] }
        var remaining = items.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        let target = destination - offsets.filter { $0 < destination }.count
        remaining.insert(contentsOf: moved, at: min(max(target, 0), remaining.count))
        items = remaining
        invalidateOutputs()
    }

    /// Forgets every result, e.g. when an option changes.
    func invalidateOutputs() {
        generation += 1
        runTask?.cancel()
        runTask = nil
        isWorking = false
        progress = 0
        if let outputFolder { try? FileManager.default.removeItem(at: outputFolder) }
        outputFolder = nil
        outputs = []
        outputOperation = nil
        failures = [:]
        exportMessage = nil
        // The exported files were these outputs; whatever comes next has
        // not been saved.
        outputsWereExported = false
        // The PDF Save wrote was just deleted with the other outputs (an
        // edit, a new run such as Extract, or a file change), so no saved
        // PDF holds the pages any more.
        savedEditPages = nil
        // A failed run's error described the files and options it ran
        // with; any change to them makes it stale, so it goes with the
        // outputs. Import messages are about adding files and keep their
        // own lifetime: replaced by the next import, cleared by a run.
        if case .runError = message {
            message = nil
        }
    }

    /// Stops a run in progress; whatever it wrote is deleted.
    func cancel() {
        invalidateOutputs()
    }

    // MARK: - Start Over

    /// Puts the screen back to how it was before any file was added: every
    /// item and its copy go, the outputs and their folder go (through
    /// ``invalidateOutputs()``, which also cancels a run and forgets Edit
    /// Pages' saved pages), the message goes, Compress forgets the job it
    /// queued or handed off, and Edit Pages gets a fresh editor.
    ///
    /// Settings stay, such as Compress's Flatten Pages choice. The Jobs
    /// store is never touched: a queued job holds its own copy of its
    /// inputs, so it keeps running; only this screen's note about it goes.
    func startOver() {
        // Each imported copy has a folder of its own; shared files have
        // none and are left where they are.
        for item in items {
            if let folder = item.ownedFolder { try? FileManager.default.removeItem(at: folder) }
        }
        items = []
        invalidateOutputs()
        // Import messages outlive invalidateOutputs() by design; starting
        // over clears every message.
        message = nil
        isPresentingExporter = false
        // The job's status on this screen, not the job; Flatten stays.
        compression.jobOutcome = nil
        compression.jobError = nil
        // A new editor: no pages, no selection, no loaded PDF, so the next
        // PDF loads from scratch.
        pageEditor = PageEditorModel()
    }

    /// Records a successful Save to Files of the current outputs; called
    /// only from the export's success completion.
    func markOutputsExported() {
        outputsWereExported = true
        // A successful export: counts toward the App Store review request
        // (a no-op in the share extension and in tests).
        ReviewPrompt.shared.recordSuccessfulExport()
    }

    /// Whether Start Over should ask before clearing: there are outputs
    /// that Save to Files has not saved, or Edit Pages has edits no saved
    /// PDF holds. Sharing does not count as saving (see
    /// ``outputsWereExported``), so shared-only outputs still ask.
    var startOverNeedsConfirmation: Bool {
        (!outputs.isEmpty && !outputsWereExported) || hasUnsavedPageEdits
    }

    // MARK: - Running

    /// The work of one run: given a fresh folder and a progress reporter,
    /// returns the outputs and per-file failures.
    typealias Work = @Sendable (_ folder: URL, _ progress: EngineProgress) async throws -> (outputs: [Output], failures: [String: String])

    /// Runs `work` into a new output folder off the main actor and
    /// publishes its outputs, unless the files or options changed
    /// meanwhile or it was cancelled. `savingPages`, given only by Edit
    /// Pages' Save, becomes ``savedEditPages`` once the run publishes.
    func run(_ operation: PDFOperation, savingPages: [PageEditorModel.Page]? = nil, _ work: @escaping Work) {
        invalidateOutputs()
        let run = generation
        let folder: URL
        do {
            folder = try makeWorkDirectory().url.appending(path: "Output-\(UUID().uuidString)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            // No folder to write into, so the run never started: an error.
            message = .runError(error.localizedDescription)
            return
        }
        isWorking = true
        message = nil
        let reporter = EngineProgress { [weak self] fraction in
            Task { @MainActor in
                guard let self, self.generation == run else { return }
                self.progress = fraction
            }
        }
        runTask = Task {
            let result = await Self.perform(work, folder: folder, progress: reporter)
            guard run == generation, !Task.isCancelled else {
                try? FileManager.default.removeItem(at: folder)
                return
            }
            isWorking = false
            runTask = nil
            switch result {
            case .success(let value) where value.outputs.isEmpty && !value.failures.isEmpty:
                // Every file failed on its own (Compress and PDF to Images
                // catch per-file errors so one bad PDF does not stop the
                // rest). The per-file list only shows beside outputs, so
                // with none it would show nothing: report the run as failed
                // instead, in the message's usual place. Nothing was made,
                // so it is an error, and the empty folder goes. A cancelled
                // run never gets here (the guard above).
                try? FileManager.default.removeItem(at: folder)
                message = .runError(Self.allFailedText(value.failures, operation: operation))
            case .success(let value):
                outputFolder = folder
                outputs = value.outputs
                outputOperation = operation
                failures = value.failures
                // Only a Save that finished records its pages: a failed or
                // cancelled one leaves nil (cleared when the run started),
                // so Save stays enabled.
                savedEditPages = savingPages
            case .failure(let error):
                try? FileManager.default.removeItem(at: folder)
                // The run failed and its files were deleted: nothing usable
                // was made, an error.
                message = .runError(error.localizedDescription)
            }
        }
    }

    /// The run error for a run in which every file failed: the file's own
    /// reason when there was one file, else one summary line, since a list
    /// of the same failure per file says no more than the summary.
    private static func allFailedText(_ failures: [String: String], operation: PDFOperation) -> String {
        if failures.count == 1, let reason = failures.values.first {
            return reason
        }
        switch operation {
        case .compress:
            return String(localized: "None of the PDFs could be compressed.", bundle: .module)
        case .toImages:
            return String(localized: "None of the PDFs could be converted to images.", bundle: .module)
        case .merge, .editPages, .imagesToPDF, .markup:
            // These make one file and throw when they fail, so they never
            // report per-file failures; this line is only a fallback.
            return String(localized: "None of the files could be used.", bundle: .module)
        }
    }

    /// Waits for the current run; tests use it.
    func waitForRun() async {
        await runTask?.value
    }

    private func makeWorkDirectory() throws -> WorkDirectory {
        if let scratch { return scratch.directory }
        let directory = try WorkDirectory.create(in: workParent)
        scratch = ScratchDirectory(directory)
        return directory
    }

    /// The model's folder, once made; tests use it.
    var workDirectoryURL: URL? { scratch?.directory.url }

    private static func item(for url: URL) -> Item {
        let isPDF = url.pathExtension.lowercased() == "pdf"
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return Item(file: url, isPDF: isPDF, byteSize: size)
    }

    // MARK: - Background work

    @concurrent
    nonisolated static func perform(_ work: Work, folder: URL, progress: EngineProgress) async -> Result<(outputs: [Output], failures: [String: String]), any Error> {
        do {
            return .success(try await work(folder, progress))
        } catch {
            return .failure(error)
        }
    }

    @concurrent
    nonisolated static func info(_ source: PDFSource) async -> Result<PDFInfo, any Error> {
        Result { try PDFProcessor.info(of: source) }
    }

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
            if removeSourceFolder { try? manager.removeItem(at: file.deletingLastPathComponent()) }
            copies.append(destination)
        }
        return copies
    }
}

// MARK: - Edit Pages

extension PDFWorkModel {
    /// Whether Edit Pages has edits that no saved PDF holds: the editor
    /// differs from the original, and from the pages the last Save wrote.
    /// Save is enabled exactly then, and closing asks before discarding.
    /// An Extract does not count as saving, so it leaves this true.
    var hasUnsavedPageEdits: Bool {
        pageEditor.hasChanges && pageEditor.pages != savedEditPages
    }

    /// Save: writes every page, as edited, to a new PDF and, once that
    /// succeeds, records the pages as saved.
    func saveEditedPages() {
        runPageEdit(pageEditor.pages, suffix: "-edited", recordsSave: true)
    }

    /// Extract: writes only the selected pages to a new PDF. The whole
    /// edit is not in it, so the saved pages are not recorded.
    func extractSelectedPages() {
        runPageEdit(pageEditor.selectedPages, suffix: "-extracted", recordsSave: false)
    }

    private func runPageEdit(_ pages: [PageEditorModel.Page], suffix: String, recordsSave: Bool) {
        guard let item = pdfItems.first else { return }
        let source = item.source
        let edits = PageEditorModel.edits(pages)
        run(.editPages, savingPages: recordsSave ? pages : nil) { folder, _ in
            let result = try PDFProcessor.edit(source, pages: edits, suffix: suffix, into: folder)
            return ([PDFWorkModel.Output(result)], [:])
        }
    }
}

// MARK: - Markup

extension PDFWorkModel {
    /// One Quick Look Markup session: what Quick Look edits and where its
    /// saves go. Sendable, so the Quick Look delegate, which is not bound
    /// to an actor, can carry it to the main actor.
    struct MarkupSession: Identifiable, Equatable, Sendable {
        let id = UUID()
        /// The unlocked copy Quick Look shows and marks up; never the
        /// user's own file. Named as the original, so Quick Look's title
        /// is the file's name.
        let workingCopy: URL
        /// The model's output folder for this session; the working copy,
        /// the marked-up output and its staged saves all live in it.
        let folder: URL
        /// "<original name> Marked Up.pdf".
        let outputName: String
        /// The model's generation when the session began: a later change
        /// to the files makes the session's saves stale.
        let generation: Int
    }

    /// Why a PDF cannot be opened in Markup.
    enum MarkupError: LocalizedError, Equatable {
        /// The owner's permissions allow neither comments nor changes.
        case notPermitted(name: String)

        var errorDescription: String? {
            switch self {
            case .notPermitted(let name):
                String(localized: "The owner of \"\(name)\" doesn't allow marking it up.", bundle: .module)
            }
        }
    }

    /// Starts a Markup session for the one PDF: clears any earlier
    /// output, makes a fresh output folder and writes an unlocked working
    /// copy into it, off the main actor. Returns nil, with a run error in
    /// ``message`` where there is a reason to give, when the PDF cannot
    /// be marked up or the files changed meanwhile.
    func beginMarkup() async -> MarkupSession? {
        // Markup takes exactly one ready PDF; the screen's button is
        // disabled otherwise, so this only guards a stale tap.
        guard pdfItems.count == 1, let item = pdfItems.first, item.isReady else { return nil }
        invalidateOutputs()
        let session = generation
        let folder: URL
        do {
            folder = try makeWorkDirectory().url.appending(path: "Output-\(UUID().uuidString)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            // No folder to write the copy into: nothing can be marked up.
            message = .runError(error.localizedDescription)
            return nil
        }
        // Owned by the model from now on, so any change to the files
        // (``invalidateOutputs()``) deletes it with whatever it holds.
        outputFolder = folder
        isWorking = true
        message = nil
        let result = await Self.makeMarkupCopy(of: item.source, into: folder)
        // The files changed while the copy was made: the folder is gone
        // and the session would edit something no longer on screen.
        guard session == generation else { return nil }
        isWorking = false
        switch result {
        case .success(let copy):
            // Ready: Quick Look may now open the copy.
            let base = (item.name as NSString).deletingPathExtension
            return MarkupSession(workingCopy: copy, folder: folder, outputName: "\(base) Marked Up.pdf", generation: session)
        case .failure(let error):
            // Refused (permissions) or unreadable: nothing was made, so an
            // error, shown where the screen shows run errors.
            try? FileManager.default.removeItem(at: folder)
            outputFolder = nil
            message = .runError(error.localizedDescription)
            return nil
        }
    }

    /// Starts another Markup session on the marked-up copy that already
    /// exists, so earlier marks are kept and can be changed. Returns nil,
    /// with a run error where there is a reason to give, when there is no
    /// marked-up copy or it cannot be copied.
    ///
    /// Unlike ``beginMarkup()`` this keeps the current output: it stays
    /// listed and saveable until a save from the new session replaces it,
    /// so closing Quick Look without saving loses nothing. The session
    /// reuses the output folder, output name and generation, so its saves
    /// replace the single output as before, and any change to the files
    /// still makes them stale.
    func reopenMarkup() -> MarkupSession? {
        // Only a published Markup output can be reopened.
        guard outputOperation == .markup, let output = outputs.first, let folder = outputFolder, let item = pdfItems.first else { return nil }
        // Quick Look edits a copy of the output, never the output itself:
        // each save replaces the output file, which must not be the file
        // Quick Look has open. The copy takes the working copy's place
        // (named as the original, Quick Look's title); the old working
        // copy is no longer needed. Synchronous: on APFS a copy is a clone,
        // so it costs no time even for a large PDF, and there is no await
        // for a second tap to slip into.
        let workingCopy = folder.appending(path: item.name)
        let manager = FileManager.default
        do {
            if manager.fileExists(atPath: workingCopy.path(percentEncoded: false)) {
                try manager.removeItem(at: workingCopy)
            }
            try manager.copyItem(at: output.url, to: workingCopy)
        } catch {
            // No copy for Quick Look: say so. The output is untouched.
            message = .runError(error.localizedDescription)
            return nil
        }
        message = nil
        return MarkupSession(workingCopy: workingCopy, folder: folder, outputName: output.url.lastPathComponent, generation: generation)
    }

    /// Copies Quick Look's edited file into the session's folder under a
    /// hidden staging name and returns that copy. Synchronous and not bound
    /// to an actor, so the delegate can call it before it returns: Quick
    /// Look's file is temporary and may be gone afterwards.
    nonisolated static func stageEditedCopy(at edited: URL, for session: MarkupSession) throws -> URL {
        let staged = session.folder.appending(path: ".incoming-\(UUID().uuidString).pdf")
        try FileManager.default.copyItem(at: edited, to: staged)
        return staged
    }

    /// Publishes a staged save as the single Markup output, named
    /// ``MarkupSession/outputName``. Quick Look may save several times in
    /// one session: each save replaces the file and the output, so there
    /// is never a second output.
    func publishMarkedUpCopy(_ staged: Result<URL, any Error>, for session: MarkupSession) {
        // A save from a session the files have moved on from: its folder
        // was deleted or replaced, so drop it (and any staged file left).
        guard session.generation == generation, outputFolder == session.folder else {
            if case .success(let file) = staged { try? FileManager.default.removeItem(at: file) }
            return
        }
        do {
            let file = try staged.get()
            let manager = FileManager.default
            var destination = session.folder.appending(path: session.outputName)
            if manager.fileExists(atPath: destination.path(percentEncoded: false)) {
                // A later save: swap the new file in place of the earlier
                // one in one step, so the output never points at nothing.
                destination = try manager.replaceItemAt(destination, withItemAt: file) ?? destination
            } else {
                // The first save of the session.
                try manager.moveItem(at: file, to: destination)
            }
            outputs = [Output(file: destination)]
            outputOperation = .markup
            failures = [:]
            // A "Saved 1 file." from before described the earlier copy,
            // and so did the export flag: the new copy is not saved yet.
            exportMessage = nil
            outputsWereExported = false
            message = nil
        } catch {
            // The save could not be kept: say so. An earlier output, if
            // any, is left as it was.
            message = .runError(error.localizedDescription)
        }
    }

    /// Opens `source`, refuses it unless its owner allows comments or
    /// changes (or it was opened with the owner password), and writes the
    /// copy Quick Look edits into `folder`. The permission rule follows
    /// PDFProcessor's compress check, with commenting added, since Markup
    /// adds annotations. Runs off the main actor.
    @concurrent
    nonisolated static func makeMarkupCopy(of source: PDFSource, into folder: URL) async -> Result<URL, any Error> {
        Result {
            let document = try PDFProcessor.open(source)
            guard document.allowsCommenting || document.allowsDocumentChanges || document.permissionsStatus == .owner else {
                throw MarkupError.notPermitted(name: source.name)
            }
            let copy = folder.appending(path: source.name)
            if document.isEncrypted {
                // Encrypted (and now unlocked): PDFKit writes the open
                // document without its encryption, as Edit Pages' output
                // does, so Quick Look gets a copy it can open.
                guard document.write(to: copy) else { throw PDFToolsError.couldNotWrite(name: source.name) }
            } else {
                // Not encrypted: a byte-for-byte copy keeps everything.
                try FileManager.default.copyItem(at: source.url, to: copy)
            }
            return copy
        }
    }
}

/// A message on a PDF screen that is not about one file. Each case says
/// how serious it is and where it came from, using the app's rule: if
/// nothing usable happened it is an error; if something worked but with a
/// caveat (files left out, a limit applied) it is a warning. The origin
/// decides how long it lasts (see ``PDFWorkModel/invalidateOutputs()``).
enum PDFMessage: Equatable, Sendable {
    /// Adding files worked, with a caveat, e.g. some left out at the limit.
    case importWarning(String)
    /// Adding files failed: none were added.
    case importError(String)
    /// A run (merge, compress, convert, save) failed: nothing was made.
    case runError(String)

    /// The text shown, unchanged from what the code set.
    var text: String {
        switch self {
        case .importWarning(let text), .importError(let text), .runError(let text): text
        }
    }

    /// Whether this is an error rather than a warning.
    var isError: Bool {
        switch self {
        case .importWarning: false
        case .importError, .runError: true
        }
    }
}

extension PDFWorkModel.Output {
    /// An output for a PDF result.
    init(_ result: PDFResult) {
        self.init(url: result.url, byteSize: result.byteSize, result: result)
    }

    /// An output for any file.
    init(file: URL) {
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        self.init(url: file, byteSize: size, result: nil)
    }
}
