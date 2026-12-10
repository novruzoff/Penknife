import CoreGraphics
import Foundation
import PDFKit
import PenknifeCore
import Testing
@testable import PDFTools
@testable import PDFToolsUI

// The screens' models, and compression running as a job.

@MainActor
@Test func importedPDFsAreCopiedAndRead() async throws {
    try await withFolder { folder in
        let source = try PDFFixture.write(named: "Notes.pdf", pages: [("1", PDFFixture.letter), ("2", PDFFixture.letter)], in: folder)
        let model = PDFWorkModel(workParent: folder.appending(path: "Work"))
        await model.importFiles([source])

        let item = try #require(model.items.first)
        #expect(item.file != source)
        #expect(item.file.path(percentEncoded: false).hasPrefix(try #require(model.workDirectoryURL).path(percentEncoded: false)))
        #expect(item.info?.pageCount == 2)
        #expect(item.isReady)
        #expect(model.totals.pages == 2)

        model.remove(at: [0])
        #expect(model.items.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: item.file.path(percentEncoded: false)))
    }
}

@MainActor
@Test func aLockedPDFWaitsForItsPassword() async throws {
    try await withFolder { folder in
        let locked = try PDFFixture.write(named: "Locked.pdf", pages: [("Secret", PDFFixture.letter)], userPassword: "pw", in: folder)
        let model = PDFWorkModel(files: [locked], workParent: folder)
        await model.loadInfo()
        let item = try #require(model.items.first)
        #expect(item.needsPassword)
        #expect(!model.allReady)

        #expect(await model.unlock(item, password: "nope") == false)
        #expect(model.items.first?.needsPassword == true)
        #expect(await model.unlock(item, password: "pw"))
        #expect(model.items.first?.info?.pageCount == 1)
        #expect(model.allReady)
    }
}

@MainActor
@Test func aDamagedPDFIsMarkedAndBlocksTheRun() async throws {
    try await withFolder { folder in
        let bad = folder.appending(path: "Bad.pdf")
        try Data("junk".utf8).write(to: bad)
        let model = PDFWorkModel(files: [bad], workParent: folder)
        await model.loadInfo()
        #expect(model.items.first?.problem != nil)
        #expect(!model.allReady)
    }
}

@MainActor
@Test func aRunPublishesItsOutputs() async throws {
    try await withFolder { folder in
        let a = try PDFFixture.write(named: "A.pdf", pages: [("A", PDFFixture.letter)], in: folder)
        let b = try PDFFixture.write(named: "B.pdf", pages: [("B", PDFFixture.letter)], in: folder)
        let model = PDFWorkModel(files: [a, b], workParent: folder.appending(path: "Work"))
        await model.loadInfo()
        let sources = model.pdfItems.map(\.source)
        model.run(.merge) { out, progress in
            ([PDFWorkModel.Output(try PDFProcessor.merge(sources, into: out, progress: progress))], [:])
        }
        await model.waitForRun()
        let outputs = model.outputs(for: .merge)
        #expect(outputs.count == 1)
        #expect(outputs.first?.result?.pageCount == 2)
        // Outputs belong to the operation that made them.
        #expect(model.outputs(for: .compress).isEmpty)
    }
}

/// Compresses each source as Compress PDF's screen does: a PDF that fails
/// is recorded by name and does not stop the others.
private func compressEach(_ sources: [PDFSource]) -> PDFWorkModel.Work {
    { folder, _ in
        var outputs: [PDFWorkModel.Output] = []
        var failures: [String: String] = [:]
        for source in sources {
            do {
                outputs.append(PDFWorkModel.Output(try PDFProcessor.compress(source, into: folder)))
            } catch {
                failures[source.name] = error.localizedDescription
            }
        }
        return (outputs, failures)
    }
}

@MainActor
@Test func aRunWhereEveryFileFailsReportsARunError() async throws {
    try await withFolder { folder in
        // Two damaged PDFs (junk bytes, as in aDamagedPDFIsMarkedAndBlocksTheRun):
        // each fails on its own, so the run finishes with no outputs.
        let first = folder.appending(path: "Bad1.pdf")
        let second = folder.appending(path: "Bad2.pdf")
        try Data("junk".utf8).write(to: first)
        try Data("junk".utf8).write(to: second)
        let model = PDFWorkModel(files: [first, second], workParent: folder.appending(path: "Work"))
        model.run(.compress, compressEach(model.pdfItems.map(\.source)))
        await model.waitForRun()
        // Nothing was made, so the per-file list (shown only beside
        // outputs) would be invisible: the run reports an error instead.
        #expect(model.outputs(for: .compress).isEmpty)
        guard case .runError? = model.message else {
            Issue.record("Expected a run error, got \(String(describing: model.message))")
            return
        }
    }
}

@MainActor
@Test func aRunWhereSomeFilesFailKeepsThePerFileList() async throws {
    try await withFolder { folder in
        // One good PDF and one damaged one: the run makes one output.
        let good = try PDFFixture.write(named: "Good.pdf", pages: [("A", PDFFixture.letter)], in: folder)
        let bad = folder.appending(path: "Bad.pdf")
        try Data("junk".utf8).write(to: bad)
        let model = PDFWorkModel(files: [good, bad], workParent: folder.appending(path: "Work"))
        model.run(.compress, compressEach(model.pdfItems.map(\.source)))
        await model.waitForRun()
        // Something was made, so the failure stays in the Result section's
        // per-file list and no run error is set.
        #expect(model.outputs(for: .compress).count == 1)
        #expect(model.failures.keys.sorted() == ["Bad.pdf"])
        #expect(model.message == nil)
    }
}

@MainActor
@Test func aChangeDuringARunDiscardsItsResult() async throws {
    try await withFolder { folder in
        let model = PDFWorkModel(workParent: folder.appending(path: "Work"))
        let gate = AsyncStream<Void>.makeStream()
        let started = AsyncStream<Void>.makeStream()
        model.run(.compress) { out, _ in
            started.continuation.yield()
            for await _ in gate.stream { break }
            let file = out.appending(path: "late.pdf")
            try Data("x".utf8).write(to: file)
            return ([PDFWorkModel.Output(file: file)], [:])
        }
        var iterator = started.stream.makeAsyncIterator()
        await iterator.next()
        // The options changed while the run was working.
        let previous = model.generation
        model.invalidateOutputs()
        gate.continuation.yield()
        await Task.yield()
        #expect(model.generation == previous + 1)
        #expect(model.outputs(for: .compress).isEmpty)
        #expect(!model.isWorking)
    }
}

@MainActor
@Test func thePageEditorTurnsDeletesAndMovesPages() {
    let editor = PageEditorModel()
    // As if a 4-page PDF were loaded.
    editor.testLoad(pageCount: 4)
    #expect(!editor.hasChanges)

    editor.selection = [editor.pages[1].id]
    editor.rotateSelected(by: -90)
    #expect(editor.pages[1].rotation == 270)
    #expect(editor.hasChanges)

    editor.move(from: [3], to: 0)
    #expect(editor.pages.map(\.sourceIndex) == [3, 0, 1, 2])

    editor.selection = [editor.pages[2].id]
    editor.deleteSelected()
    #expect(PageEditorModel.edits(editor.pages) == [PageEdit(sourceIndex: 3), PageEdit(sourceIndex: 0), PageEdit(sourceIndex: 2)])
    editor.reset()
    #expect(!editor.hasChanges)
}

// MARK: - Compression as a job

@Test func aLargeCompressionRunsThroughTheJobRunner() async throws {
    try await withFolder { folder in
        let source = try PDFFixture.write(named: "Big.pdf", pages: [("Keep me", PDFFixture.letter)], photo: true, in: folder)
        let store = FileJobStore(root: folder.appending(path: "Jobs", directoryHint: .isDirectory))
        let job = try await store.create(
            toolID: PDFToolsEngine.descriptor.id,
            options: PDFToolsEngine.options(.compress),
            inputs: [JobInputSource(url: source, kind: .pdf)]
        )
        let engine = PDFToolsEngine()
        let runner = JobRunner(store: store, engineLookup: { $0 == PDFToolsEngine.descriptor.id ? engine : nil })
        await runner.runPending()

        let done = try await store.job(job.id)
        #expect(done.state == .done)
        #expect(done.outputs.map(\.name) == ["Big-compressed.pdf"])
        #expect(done.outputByteSize < done.inputByteSize)
        let output = try #require(store.outputURLs(of: done).first)
        #expect(try pageTexts(output) == ["Keep me"])
    }
}

extension PageEditorModel {
    /// Lists pages without a file, for tests.
    func testLoad(pageCount: Int) {
        setPagesForTesting(count: pageCount)
    }
}

// MARK: - Session

@MainActor
@Test func thePDFSessionKeepsTheOpenOperationsFiles() {
    let session = PDFToolsSession()
    weak var released: PDFWorkModel?
    do {
        let merge = session.model(for: .merge)
        // A rebuilt screen asks again and gets the same model.
        #expect(session.model(for: .merge) === merge)
        #expect(session.keptOperation == .merge)
        released = merge
    }
    #expect(released != nil)
    // Opening another operation releases the previous one's model.
    _ = session.model(for: .compress)
    #expect(session.keptOperation == .compress)
    #expect(released == nil)
}

// MARK: - Edit Pages saved state

/// A model holding one real 3-page PDF, with the editor listing its pages
/// as the screen's load would, for the Save and Extract rule below.
@MainActor
private func editPagesModel(in folder: URL) async throws -> PDFWorkModel {
    let pdf = try PDFFixture.write(named: "Pages.pdf", pages: [("1", PDFFixture.letter), ("2", PDFFixture.letter), ("3", PDFFixture.letter)], in: folder)
    let model = PDFWorkModel(files: [pdf], workParent: folder.appending(path: "Work"), capacity: 1)
    await model.loadInfo()
    model.pageEditor.testLoad(pageCount: 3)
    return model
}

/// Turns the first page, an edit the user would want to keep.
@MainActor
private func turnFirstPage(_ model: PDFWorkModel) {
    model.pageEditor.selection = [model.pageEditor.pages[0].id]
    model.pageEditor.rotateSelected(by: 90)
}

@MainActor
@Test func anEditIsUnsaved() async throws {
    try await withFolder { folder in
        let model = try await editPagesModel(in: folder)
        // Nothing edited yet: nothing to lose, so Save is off and close is Done.
        #expect(!model.hasUnsavedPageEdits)
        turnFirstPage(model)
        // An edit no PDF holds: Save is on and close asks.
        #expect(model.hasUnsavedPageEdits)
    }
}

@MainActor
@Test func saveRecordsTheEditAsSaved() async throws {
    try await withFolder { folder in
        let model = try await editPagesModel(in: folder)
        turnFirstPage(model)
        model.saveEditedPages()
        await model.waitForRun()
        // The saved PDF holds exactly these pages: Save is off, close is Done.
        #expect(model.outputs(for: .editPages).count == 1)
        #expect(model.savedEditPages == model.pageEditor.pages)
        #expect(!model.hasUnsavedPageEdits)
    }
}

@MainActor
@Test func extractAloneLeavesTheEditUnsaved() async throws {
    try await withFolder { folder in
        let model = try await editPagesModel(in: folder)
        turnFirstPage(model)
        // The turned page is still selected; Extract writes only it.
        model.extractSelectedPages()
        await model.waitForRun()
        // A PDF was made, but not of the whole edit: nothing is recorded as
        // saved, so Save stays on and close still asks.
        #expect(model.outputs(for: .editPages).count == 1)
        #expect(model.savedEditPages == nil)
        #expect(model.hasUnsavedPageEdits)
    }
}

@MainActor
@Test func anEditAfterSaveIsUnsavedAgain() async throws {
    try await withFolder { folder in
        let model = try await editPagesModel(in: folder)
        turnFirstPage(model)
        model.saveEditedPages()
        await model.waitForRun()
        #expect(!model.hasUnsavedPageEdits)
        // Another turn: the pages now differ from the ones Save wrote.
        // (The screen also clears the outputs on any edit; the rule does
        // not depend on that.)
        turnFirstPage(model)
        #expect(model.hasUnsavedPageEdits)
    }
}

// MARK: - Markup

/// A model holding one real PDF named Contract.pdf, read as the screen
/// reads it, with a Markup session begun on it. No Quick Look: the tests
/// stand in for its saves below.
@MainActor
private func markupModel(in folder: URL) async throws -> (PDFWorkModel, PDFWorkModel.MarkupSession) {
    let pdf = try PDFFixture.write(named: "Contract.pdf", pages: [("Contract", PDFFixture.letter)], in: folder)
    let model = PDFWorkModel(files: [pdf], workParent: folder.appending(path: "Work"), capacity: 1)
    await model.loadInfo()
    let session = try #require(await model.beginMarkup())
    // Quick Look is given a copy in the model's folder, never the original.
    #expect(session.workingCopy != pdf)
    #expect(FileManager.default.fileExists(atPath: session.workingCopy.path(percentEncoded: false)))
    return (model, session)
}

/// Does what the Quick Look delegate does with one save: stages the edited
/// file synchronously, then publishes it on the main actor.
@MainActor
private func simulateQuickLookSave(of edited: URL, to model: PDFWorkModel, for session: PDFWorkModel.MarkupSession) {
    let staged = Result { try PDFWorkModel.stageEditedCopy(at: edited, for: session) }
    model.publishMarkedUpCopy(staged, for: session)
}

@MainActor
@Test func savingAnEditedCopyPublishesOneMarkupOutput() async throws {
    try await withFolder { folder in
        let (model, session) = try await markupModel(in: folder)
        // Stands in for Quick Look's temporary edited copy.
        let edited = try PDFFixture.write(named: "QuickLookEdit.pdf", pages: [("Marked once", PDFFixture.letter)], in: folder)
        simulateQuickLookSave(of: edited, to: model, for: session)
        // Exactly one output, named after the original, holding the edit.
        let outputs = model.outputs(for: .markup)
        #expect(outputs.count == 1)
        let output = try #require(outputs.first)
        #expect(output.url.lastPathComponent == "Contract Marked Up.pdf")
        #expect(try pageTexts(output.url) == ["Marked once"])
        #expect(model.message == nil)
    }
}

@MainActor
@Test func aSecondSaveReplacesTheMarkupOutput() async throws {
    try await withFolder { folder in
        let (model, session) = try await markupModel(in: folder)
        let first = try PDFFixture.write(named: "Edit1.pdf", pages: [("First", PDFFixture.letter)], in: folder)
        let second = try PDFFixture.write(named: "Edit2.pdf", pages: [("Second", PDFFixture.letter)], in: folder)
        simulateQuickLookSave(of: first, to: model, for: session)
        simulateQuickLookSave(of: second, to: model, for: session)
        // Still one output, same name, now holding the second save.
        let outputs = model.outputs(for: .markup)
        #expect(outputs.count == 1)
        let output = try #require(outputs.first)
        #expect(output.url.lastPathComponent == "Contract Marked Up.pdf")
        #expect(try pageTexts(output.url) == ["Second"])
        // The session's folder holds only the working copy and the one
        // marked-up file: no second output and no staged leftovers.
        let names = try FileManager.default.contentsOfDirectory(atPath: session.folder.path(percentEncoded: false)).sorted()
        #expect(names == ["Contract Marked Up.pdf", "Contract.pdf"])
    }
}

@MainActor
@Test func aSessionReopenedOnTheOutputReplacesIt() async throws {
    try await withFolder { folder in
        let (model, first) = try await markupModel(in: folder)
        let marked = try PDFFixture.write(named: "Marked.pdf", pages: [("Marked", PDFFixture.letter)], in: folder)
        simulateQuickLookSave(of: marked, to: model, for: first)
        // Tapping the result row: a new session on the marked-up copy.
        let reopened = try #require(model.reopenMarkup())
        #expect(reopened.id != first.id)
        // Quick Look gets a copy of the marked-up output, so earlier marks
        // are kept; the output itself stays listed meanwhile.
        #expect(try pageTexts(reopened.workingCopy) == ["Marked"])
        #expect(model.outputs(for: .markup).count == 1)
        // A save from the reopened session replaces the output: same name,
        // new content, still exactly one output.
        let remarked = try PDFFixture.write(named: "Remarked.pdf", pages: [("Remarked", PDFFixture.letter)], in: folder)
        simulateQuickLookSave(of: remarked, to: model, for: reopened)
        let outputs = model.outputs(for: .markup)
        #expect(outputs.count == 1)
        let output = try #require(outputs.first)
        #expect(output.url.lastPathComponent == "Contract Marked Up.pdf")
        #expect(try pageTexts(output.url) == ["Remarked"])
        #expect(model.message == nil)
    }
}

// MARK: - Start Over

/// A model with two imported PDFs (each copied into a folder of its own)
/// merged into one output, as the Merge screen would leave it.
@MainActor
private func mergedModel(in folder: URL) async throws -> PDFWorkModel {
    let a = try PDFFixture.write(named: "A.pdf", pages: [("A", PDFFixture.letter)], in: folder)
    let b = try PDFFixture.write(named: "B.pdf", pages: [("B", PDFFixture.letter)], in: folder)
    let model = PDFWorkModel(workParent: folder.appending(path: "Work"))
    await model.importFiles([a, b])
    let sources = model.pdfItems.map(\.source)
    model.run(.merge) { out, progress in
        ([PDFWorkModel.Output(try PDFProcessor.merge(sources, into: out, progress: progress))], [:])
    }
    await model.waitForRun()
    try #require(model.outputs(for: .merge).count == 1)
    return model
}

@MainActor
@Test func startOverClearsTheScreenAndKeepsSettings() async throws {
    try await withFolder { folder in
        let model = try await mergedModel(in: folder)
        let itemFolders = model.items.compactMap(\.ownedFolder)
        let outputFile = try #require(model.outputs.first?.url)
        // Everything Start Over should clear, plus one setting it must keep.
        model.message = .importWarning("Some files were left out.")
        model.compression.flattensPages = true
        model.compression.jobOutcome = .queued(jobID: UUID())
        model.compression.jobError = "The job could not be queued."
        model.pageEditor.testLoad(pageCount: 2)
        model.pageEditor.selection = [model.pageEditor.pages[0].id]
        model.pageEditor.rotateSelected(by: 90)
        model.markOutputsExported()

        model.startOver()

        // Inputs and their copies are gone.
        #expect(model.items.isEmpty)
        for itemFolder in itemFolders {
            #expect(!FileManager.default.fileExists(atPath: itemFolder.path(percentEncoded: false)))
        }
        // Outputs, their file and the export record are gone.
        #expect(model.outputs.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: outputFile.path(percentEncoded: false)))
        #expect(!model.outputsWereExported)
        #expect(model.exportMessage == nil)
        // Every message goes, import messages included.
        #expect(model.message == nil)
        // The screen's job status goes. The job itself is not observable
        // here: there is no job store in these tests, and startOver() has no
        // path to one (a queued job keeps its own copy of its inputs).
        #expect(model.compression.jobOutcome == nil)
        #expect(model.compression.jobError == nil)
        // Edit Pages starts fresh.
        #expect(model.pageEditor.pages.isEmpty)
        #expect(!model.pageEditor.hasChanges)
        #expect(model.savedEditPages == nil)
        // Settings stay.
        #expect(model.compression.flattensPages)
        // Nothing left to confirm.
        #expect(!model.startOverNeedsConfirmation)
    }
}

@MainActor
@Test func theExportFlagIsSetByAnExportAndClearedWithTheOutputs() async throws {
    try await withFolder { folder in
        let model = try await mergedModel(in: folder)
        // A new result has not been saved.
        #expect(!model.outputsWereExported)
        // A failed Save to Files only sets the message text; the flag stays.
        model.exportMessage = "The files could not be saved: Disk full."
        #expect(!model.outputsWereExported)
        // A successful one sets it.
        model.markOutputsExported()
        #expect(model.outputsWereExported)
        // Clearing the outputs (any change to files or options) clears it.
        model.invalidateOutputs()
        #expect(!model.outputsWereExported)
    }
}

@MainActor
@Test func aNewMarkupSaveClearsTheExportFlag() async throws {
    try await withFolder { folder in
        let (model, session) = try await markupModel(in: folder)
        let first = try PDFFixture.write(named: "Edit1.pdf", pages: [("First", PDFFixture.letter)], in: folder)
        simulateQuickLookSave(of: first, to: model, for: session)
        model.markOutputsExported()
        // Markup replaces its output without clearing outputs first; the
        // replacement is new content, so it is not saved yet.
        let second = try PDFFixture.write(named: "Edit2.pdf", pages: [("Second", PDFFixture.letter)], in: folder)
        simulateQuickLookSave(of: second, to: model, for: session)
        #expect(!model.outputsWereExported)
        #expect(model.startOverNeedsConfirmation)
    }
}

@MainActor
@Test func startOverAsksOnlyAboutUnsavedWork() async throws {
    try await withFolder { folder in
        // Files only, nothing made: nothing to lose.
        let pdf = try PDFFixture.write(named: "Only.pdf", pages: [("1", PDFFixture.letter)], in: folder)
        let filesOnly = PDFWorkModel(files: [pdf], workParent: folder.appending(path: "FilesOnly"))
        #expect(!filesOnly.startOverNeedsConfirmation)

        // Each case gets a folder of its own; the fixtures need it to exist.
        let mergeFolder = folder.appending(path: "Merge", directoryHint: .isDirectory)
        let editFolder = folder.appending(path: "Edit", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: mergeFolder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: editFolder, withIntermediateDirectories: true)

        // A result not yet saved: ask. Saved with Save to Files: don't.
        let merged = try await mergedModel(in: mergeFolder)
        #expect(merged.startOverNeedsConfirmation)
        merged.markOutputsExported()
        #expect(!merged.startOverNeedsConfirmation)

        // Edit Pages: an edit with no saved PDF asks, even with no output.
        let edit = try await editPagesModel(in: editFolder)
        turnFirstPage(edit)
        #expect(edit.outputs.isEmpty)
        #expect(edit.startOverNeedsConfirmation)
        // Saved as a PDF but not exported: the PDF is still unsaved work.
        edit.saveEditedPages()
        await edit.waitForRun()
        #expect(!edit.hasUnsavedPageEdits)
        #expect(edit.startOverNeedsConfirmation)
        // Exported too: nothing to lose.
        edit.markOutputsExported()
        #expect(!edit.startOverNeedsConfirmation)
    }
}
