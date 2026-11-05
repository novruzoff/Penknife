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
