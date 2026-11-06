import Foundation
import PDFTools
import PenknifeCore
import PenknifeUI
import Testing
@testable import PDFToolsUI

// A width change rebuilds the PDF screens: the session must keep the open
// operation, its model, Compress's choice and Edit Pages' unsaved edits.
// Leaving the tool releases the model and deletes its scratch files.

@MainActor
@Test func aWidthChangeKeepsTheOpenOperationAndItsOptions() {
    let store = ToolSessionStore()
    let id = PDFToolsEngine.descriptor.id
    let session = store.session(for: id) { PDFToolsSession() }
    session.openOperation = .compress
    let model = session.model(for: .compress)
    model.compression.flattensPages = true

    store.containerDidChange()
    let again = store.session(for: id) { PDFToolsSession() }
    #expect(again === session)
    #expect(again.openOperation == .compress)
    #expect(again.model(for: .compress) === model)
    #expect(model.compression.flattensPages)
}

@MainActor
@Test func aWidthChangeKeepsEditPagesUnsavedEdits() async throws {
    try await withFolder { folder in
        let pdf = try PDFFixture.write(named: "Four.pdf", pages: [("1", PDFFixture.letter), ("2", PDFFixture.letter), ("3", PDFFixture.letter), ("4", PDFFixture.letter)], in: folder)
        let session = PDFToolsSession()
        session.openOperation = .editPages
        let model = session.model(for: .editPages)
        await model.importFiles([pdf])
        let item = try #require(model.pdfItems.first)
        let editor = model.pageEditor
        await editor.load(item.source, pageCount: 4)
        #expect(editor.thumbnails.count == 4)

        editor.selection = [editor.pages[0].id]
        editor.rotateSelected(by: 90)
        editor.move(from: [3], to: 0)
        editor.selection = [editor.pages[2].id]
        editor.deleteSelected()
        let edited = PageEditorModel.edits(editor.pages)

        // The rebuilt screen gets the same model and editor, and its load
        // for the same PDF keeps the edits.
        let again = session.model(for: .editPages)
        #expect(again === model)
        #expect(again.pageEditor === editor)
        await again.pageEditor.load(item.source, pageCount: 4)
        #expect(PageEditorModel.edits(again.pageEditor.pages) == edited)
        #expect(edited == [PageEdit(sourceIndex: 3), PageEdit(sourceIndex: 0, rotation: 90), PageEdit(sourceIndex: 2)])
        #expect(again.pageEditor.hasChanges)
    }
}

@MainActor
@Test func leavingPDFToolsReleasesTheModelAndItsFiles() async throws {
    try await withFolder { folder in
        let pdf = try PDFFixture.write(named: "One.pdf", pages: [("1", PDFFixture.letter)], in: folder)
        let store = ToolSessionStore()
        weak var releasedSession: PDFToolsSession?
        weak var releasedModel: PDFWorkModel?
        weak var releasedEditor: PageEditorModel?
        var scratch: URL?
        do {
            let session = store.session(for: PDFToolsEngine.descriptor.id) { PDFToolsSession() }
            session.openOperation = .editPages
            let model = session.model(for: .editPages)
            await model.importFiles([pdf])
            model.pageEditor.testLoad(pageCount: 1)
            scratch = model.workDirectoryURL
            releasedSession = session
            releasedModel = model
            releasedEditor = model.pageEditor
        }
        let folderURL = try #require(scratch)
        #expect(FileManager.default.fileExists(atPath: folderURL.path(percentEncoded: false)))

        store.retainOnly(nil)
        #expect(releasedSession == nil)
        #expect(releasedModel == nil)
        #expect(releasedEditor == nil)
        #expect(!FileManager.default.fileExists(atPath: folderURL.path(percentEncoded: false)))
    }
}
