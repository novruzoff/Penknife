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
        #expect(model.message == (try ModuleCatalog.format(catalog, "Only %lld files can be used at a time, so some were left out.", 1)))
    }
}
