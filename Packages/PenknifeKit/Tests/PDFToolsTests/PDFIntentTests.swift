@testable import PenknifeAppIntents
import AppIntents
import Foundation
import PDFKit
import PenknifeIntents
import Testing
@testable import PDFTools

@Test func theMergeIntentKeepsTheOrder() async throws {
    try await withFolder { folder in
        let a = try PDFFixture.write(named: "A.pdf", pages: [("A", PDFFixture.letter)], in: folder)
        let b = try PDFFixture.write(named: "B.pdf", pages: [("B", PDFFixture.letter)], in: folder)
        let file = try await IntentEnvironment.$workParent.withValue(folder.appending(path: "Work")) {
            try await MergePDFsIntent(pdfs: [IntentFile(fileURL: b, filename: "B.pdf"), IntentFile(fileURL: a, filename: "A.pdf")]).perform().value
        }
        #expect(try pageTexts(try #require(file?.fileURL)) == ["B", "A"])
    }
}

@Test func theImagesToPDFIntentMakesAPagePerImage() async throws {
    try await withFolder { folder in
        let image = try PDFFixture.writeImage(named: "Photo.jpg", width: 300, height: 400, in: folder)
        let file = try await IntentEnvironment.$workParent.withValue(folder.appending(path: "Work")) {
            try await ImagesToPDFIntent(images: [IntentFile(fileURL: image, filename: "Photo.jpg")], pageSize: .usLetter).perform().value
        }
        let url = try #require(file?.fileURL)
        let document = try #require(PDFDocument(url: url))
        #expect(document.pageCount == 1)
        #expect(document.page(at: 0)?.bounds(for: .mediaBox).size == PDFFixture.letter)
    }
}
