import Foundation
import Testing
@testable import PDFTools
@testable import PDFToolsUI

@Test func pdfToolsStringsComeFromItsCatalog() throws {
    let catalog = try ModuleCatalog.english("Sources/Tools/PDFTools/Localizable.xcstrings")
    #expect(PDFToolsError.unreadableFile(name: "A.pdf").errorDescription == (try ModuleCatalog.format(catalog, "\"%@\" could not be opened.", "A.pdf")))
}

@MainActor
@Test func pdfToolsUIStringsComeFromItsCatalog() async throws {
    let catalog = try ModuleCatalog.english("Sources/Tools/PDFToolsUI/Localizable.xcstrings")
    // A result's pages and sizes, before and after, on one line.
    #expect(try ModuleCatalog.format(catalog, "^[%lld page](inflect: true) · %@ → %@", 3, "2 MB", "1 MB") == "^[3 page](inflect: true) · 2 MB → 1 MB")
    try await withFolder { folder in
        let a = try PDFFixture.write(named: "A.pdf", pages: [("A", PDFFixture.letter)], in: folder)
        let b = try PDFFixture.write(named: "B.pdf", pages: [("B", PDFFixture.letter)], in: folder)
        let model = PDFWorkModel(workParent: folder.appending(path: "Work"), capacity: 1)
        await model.importFiles([a, b])
        // One of the two files was added, so the limit is a warning, not an error.
        let limit = try ModuleCatalog.format(catalog, "Only %lld files can be used at a time, so some were left out.", 1)
        #expect(model.message == .importWarning(limit))
    }
}
