import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import PenknifeCore
import Testing
import UniformTypeIdentifiers
@testable import PDFTools

// Merge, edit, images to PDF, PDF to images, compression, passwords and
// batches, all with PDFs generated in code.

private func pages(_ labels: String..., size: CGSize = PDFFixture.letter) -> [(label: String, size: CGSize)] {
    labels.map { ($0, size) }
}

// MARK: - Merge

@Test func mergeKeepsTheOrderGiven() async throws {
    try await withFolder { folder in
        let first = try PDFFixture.write(named: "First.pdf", pages: pages("A1", "A2"), in: folder)
        let second = try PDFFixture.write(named: "Second.pdf", pages: pages("B1"), in: folder)
        let out = folder.appending(path: "Out", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

        let result = try PDFProcessor.merge([PDFSource(url: second), PDFSource(url: first)], into: out)
        #expect(result.url.lastPathComponent == "Second-merged.pdf")
        #expect(result.pageCount == 3)
        #expect(result.originalPageCount == 3)
        #expect(try pageTexts(result.url) == ["B1", "A1", "A2"])
        #expect(result.byteSize > 0)
        // Only the result is left in the folder: no staging files.
        #expect(try FileManager.default.contentsOfDirectory(atPath: out.path(percentEncoded: false)) == ["Second-merged.pdf"])
    }
}

@Test func mergeNeedsTwoPDFsAndStopsAtADamagedOne() async throws {
    try await withFolder { folder in
        let good = try PDFFixture.write(named: "Good.pdf", pages: pages("G"), in: folder)
        let bad = folder.appending(path: "Bad.pdf")
        try Data("%PDF-1.7 nonsense".utf8).write(to: bad)
        #expect(throws: PDFToolsError.wrongInputs) {
            try PDFProcessor.merge([PDFSource(url: good)], into: folder)
        }
        #expect(throws: PDFToolsError.notAPDF(name: "Bad.pdf")) {
            try PDFProcessor.merge([PDFSource(url: good), PDFSource(url: bad)], into: folder)
        }
        // Nothing half-made is left.
        #expect(!(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)).contains { $0.contains("merged") || $0.hasPrefix(".pdftools") }))
    }
}

// MARK: - Edit

@Test func extractingPagesKeepsOnlyThoseInOrder() async throws {
    try await withFolder { folder in
        let source = try PDFFixture.write(named: "Report.pdf", pages: pages("P1", "P2", "P3", "P4"), in: folder)
        let result = try PDFProcessor.edit(PDFSource(url: source), pages: [PageEdit(sourceIndex: 3), PageEdit(sourceIndex: 1)], suffix: "-extracted", into: folder)
        #expect(result.url.lastPathComponent == "Report-extracted.pdf")
        #expect(try pageTexts(result.url) == ["P4", "P2"])
        #expect(result.originalPageCount == 4)
    }
}

@Test func deletingAndReorderingIsAnEditWithoutSomePages() async throws {
    try await withFolder { folder in
        let source = try PDFFixture.write(named: "Report.pdf", pages: pages("P1", "P2", "P3"), in: folder)
        // Delete page 2 and swap the others.
        let result = try PDFProcessor.edit(PDFSource(url: source), pages: [PageEdit(sourceIndex: 2), PageEdit(sourceIndex: 0)], suffix: "-edited", into: folder)
        #expect(try pageTexts(result.url) == ["P3", "P1"])
        #expect(throws: PDFToolsError.noPages(name: "Report.pdf")) {
            try PDFProcessor.edit(PDFSource(url: source), pages: [], suffix: "-edited", into: folder)
        }
        #expect(throws: PDFToolsError.wrongInputs) {
            try PDFProcessor.edit(PDFSource(url: source), pages: [PageEdit(sourceIndex: 9)], suffix: "-edited", into: folder)
        }
    }
}

@Test func rotationAddsToThePagesOwn() async throws {
    try await withFolder { folder in
        let source = try PDFFixture.write(named: "Scan.pdf", pages: pages("R1", "R2", "R3"), in: folder)
        let result = try PDFProcessor.edit(
            PDFSource(url: source),
            pages: [PageEdit(sourceIndex: 0, rotation: 90), PageEdit(sourceIndex: 1, rotation: -90), PageEdit(sourceIndex: 2, rotation: 450)],
            suffix: "-rotated", into: folder
        )
        let document = try #require(PDFDocument(url: result.url))
        #expect((0..<3).map { document.page(at: $0)?.rotation } == [90, 270, 90])
    }
}

@Test func rotationsAreNormalized() {
    #expect(PDFProcessor.normalizedRotation(0) == 0)
    #expect(PDFProcessor.normalizedRotation(-90) == 270)
    #expect(PDFProcessor.normalizedRotation(360) == 0)
    #expect(PDFProcessor.normalizedRotation(630) == 270)
}

// MARK: - Images to PDF

@Test(arguments: [
    (ImagesToPDFOptions.PageSize.a4, PDFFixture.a4),
    (.usLetter, PDFFixture.letter),
])
func paperSizesTurnToMatchTheImage(pageSize: ImagesToPDFOptions.PageSize, paper: CGSize) async throws {
    try await withFolder { folder in
        let portrait = try PDFFixture.writeImage(named: "Tall.jpg", width: 300, height: 400, in: folder)
        let landscape = try PDFFixture.writeImage(named: "Wide.jpg", width: 400, height: 300, in: folder)
        let result = try PDFProcessor.imagesToPDF([portrait, landscape], options: ImagesToPDFOptions(pageSize: pageSize, margin: .medium), into: folder)
        #expect(result.url.lastPathComponent == "Tall.pdf")
        #expect(result.pageCount == 2)
        let document = try #require(PDFDocument(url: result.url))
        let first = try #require(document.page(at: 0)).bounds(for: .mediaBox).size
        let second = try #require(document.page(at: 1)).bounds(for: .mediaBox).size
        #expect(abs(first.width - paper.width) < 0.5 && abs(first.height - paper.height) < 0.5)
        #expect(abs(second.width - paper.height) < 0.5 && abs(second.height - paper.width) < 0.5)
    }
}

@Test func fitImagePagesUseTheImageSizeAndItsDPI() async throws {
    try await withFolder { folder in
        let plain = try PDFFixture.writeImage(named: "Plain.png", width: 400, height: 200, type: .png, in: folder)
        let print = try PDFFixture.writeImage(named: "Print.png", width: 600, height: 300, type: .png, dpi: 144, in: folder)
        let result = try PDFProcessor.imagesToPDF([plain, print], options: ImagesToPDFOptions(pageSize: .fitImage, margin: .small), into: folder)
        let document = try #require(PDFDocument(url: result.url))
        // 400 × 200 px at 72 dpi plus 18 pt margins on each side.
        #expect(document.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 436, height: 236))
        // 600 × 300 px at 144 dpi is 300 × 150 pt.
        #expect(document.page(at: 1)?.bounds(for: .mediaBox).size == CGSize(width: 336, height: 186))
    }
}

@Test func photoOrientationIsApplied() async throws {
    try await withFolder { folder in
        // Stored 400 × 200, shown rotated 90°: a portrait 200 × 400 image.
        let rotated = try PDFFixture.writeImage(named: "Rotated.jpg", width: 400, height: 200, orientation: 6, in: folder)
        let result = try PDFProcessor.imagesToPDF([rotated], options: ImagesToPDFOptions(pageSize: .fitImage, margin: .none), into: folder)
        let document = try #require(PDFDocument(url: result.url))
        #expect(document.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 200, height: 400))
    }
}

@Test func anUnreadableImageIsSkippedAndNamed() async throws {
    try await withFolder { folder in
        let good = try PDFFixture.writeImage(named: "Good.jpg", width: 100, height: 100, in: folder)
        let bad = folder.appending(path: "Bad.jpg")
        try Data("not an image".utf8).write(to: bad)
        let result = try PDFProcessor.imagesToPDF([good, bad], options: ImagesToPDFOptions(), into: folder)
        #expect(result.pageCount == 1)
        #expect(result.skipped.keys.sorted() == ["Bad.jpg"])

        #expect(throws: PDFToolsError.notAnImage(name: "Bad.jpg")) {
            try PDFProcessor.imagesToPDF([bad], options: ImagesToPDFOptions(), into: folder)
        }
    }
}

// MARK: - PDF to images

@Test(arguments: [(72, 612, 792), (150, 1275, 1650), (300, 2550, 3300)])
func pdfPagesBecomeImagesAtTheChosenResolution(dpi: Int, width: Int, height: Int) async throws {
    try await withFolder { folder in
        let source = try PDFFixture.write(named: "Flyer.pdf", pages: pages("1", "2", "3"), in: folder)
        let images = try PDFProcessor.toImages(PDFSource(url: source), options: PDFToImagesOptions(format: .png, dpi: dpi), into: folder)
        #expect(images.map(\.lastPathComponent) == ["Flyer-page-01.png", "Flyer-page-02.png", "Flyer-page-03.png"])
        for image in images {
            let source = try #require(CGImageSourceCreateWithURL(image as CFURL, nil))
            let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
            #expect((properties[kCGImagePropertyPixelWidth] as? Int) == width)
            #expect((properties[kCGImagePropertyPixelHeight] as? Int) == height)
            #expect(CGImageSourceGetType(source) as String? == UTType.png.identifier)
        }
    }
}

@Test func jpegOutputAndRotatedPages() async throws {
    try await withFolder { folder in
        let source = try PDFFixture.write(named: "Turned.pdf", pages: pages("T"), in: folder)
        let turned = try PDFProcessor.edit(PDFSource(url: source), pages: [PageEdit(sourceIndex: 0, rotation: 90)], suffix: "-r", into: folder)
        let images = try PDFProcessor.toImages(PDFSource(url: turned.url), options: PDFToImagesOptions(format: .jpeg, dpi: 72), into: folder)
        #expect(images.map(\.pathExtension) == ["jpg"])
        let imageSource = try #require(CGImageSourceCreateWithURL(images[0] as CFURL, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any])
        // A turned Letter page is landscape.
        #expect((properties[kCGImagePropertyPixelWidth] as? Int) == 792)
        #expect((properties[kCGImagePropertyPixelHeight] as? Int) == 612)
    }
}

@Test func hugePagesAreCappedAtTheBudget() async throws {
    try await withFolder { folder in
        let source = try PDFFixture.write(named: "Poster.pdf", pages: pages("Big", size: CGSize(width: 2000, height: 3000)), in: folder)
        let document = try #require(PDFDocument(url: source))
        let size = PDFProcessor.renderSize(of: try #require(document.page(at: 0)), dpi: 300)
        #expect(size.width * size.height <= Double(PDFProcessor.maxPixels) * 1.001)
        #expect(abs(size.width / size.height - 2000.0 / 3000.0) < 0.01)
    }
}

// MARK: - Compress

@Test func compressionShrinksImagesAndKeepsText() async throws {
    try await withFolder { folder in
        let source = try PDFFixture.write(named: "Photos.pdf", pages: pages("Holiday report", "Second page"), photo: true, in: folder)
        let result = try PDFProcessor.compress(PDFSource(url: source), into: folder)
        #expect(result.url.lastPathComponent == "Photos-compressed.pdf")
        #expect(result.byteSize < result.originalByteSize)
        #expect(!result.flags.contains(.notSmaller))
        #expect(!result.flags.contains(.rasterized))
        #expect(result.pageCount == 2)
        // The text is still text.
        #expect(try pageTexts(result.url) == ["Holiday report", "Second page"])
    }
}

@Test func flatteningIsOptInAndRemovesText() async throws {
    try await withFolder { folder in
        let source = try PDFFixture.write(named: "Photos.pdf", pages: pages("Searchable"), photo: true, in: folder)
        let result = try PDFProcessor.compress(PDFSource(url: source), rasterize: true, into: folder)
        #expect(result.url.lastPathComponent == "Photos-flattened.pdf")
        #expect(result.flags.contains(.rasterized))
        #expect(try pageTexts(result.url) == [""])
        #expect(result.pageCount == 1)
    }
}

@Test func largeInputsAreCompressedAsJobs() {
    #expect(!PDFProcessor.compressionRunsAsJob(byteSize: 49_999_999, pageCount: 199))
    #expect(PDFProcessor.compressionRunsAsJob(byteSize: 50_000_000, pageCount: 1))
    #expect(PDFProcessor.compressionRunsAsJob(byteSize: 1_000, pageCount: 200))
}

// MARK: - Passwords

@Test func aPasswordProtectedPDFAsksForItsPassword() async throws {
    try await withFolder { folder in
        let locked = try PDFFixture.write(named: "Locked.pdf", pages: pages("Secret"), userPassword: "open sesame", in: folder)
        #expect(PDFProcessor.needsPassword(locked))
        #expect(throws: PDFToolsError.passwordRequired(name: "Locked.pdf")) {
            try PDFProcessor.info(of: PDFSource(url: locked))
        }
        #expect(throws: PDFToolsError.wrongPassword(name: "Locked.pdf")) {
            try PDFProcessor.info(of: PDFSource(url: locked, password: "wrong"))
        }
        #expect(!PDFProcessor.checkPassword("wrong", for: locked))
        #expect(PDFProcessor.checkPassword("open sesame", for: locked))

        let info = try PDFProcessor.info(of: PDFSource(url: locked, password: "open sesame"))
        #expect(info.pageCount == 1)
        #expect(info.isEncrypted)

        // The copy is not protected, and says so.
        let other = try PDFFixture.write(named: "Open.pdf", pages: pages("Plain"), in: folder)
        let merged = try PDFProcessor.merge([PDFSource(url: locked, password: "open sesame"), PDFSource(url: other)], into: folder)
        #expect(merged.flags.contains(.passwordRemoved))
        #expect(PDFProcessor.needsPassword(merged.url) == false)
        #expect(try pageTexts(merged.url) == ["Secret", "Plain"])
    }
}

@Test func anOpenPDFNeedsNoPassword() async throws {
    try await withFolder { folder in
        let open = try PDFFixture.write(named: "Open.pdf", pages: pages("Plain"), in: folder)
        #expect(!PDFProcessor.needsPassword(open))
        #expect(try PDFProcessor.info(of: PDFSource(url: open)).isEncrypted == false)
    }
}

// MARK: - Engine and batches

@Test func oneDamagedPDFInACompressionBatchFailsAlone() async throws {
    try await withFolder { folder in
        let good = try PDFFixture.write(named: "Good.pdf", pages: pages("Fine"), photo: true, in: folder)
        let bad = folder.appending(path: "Bad.pdf")
        try Data("garbage".utf8).write(to: bad)
        let out = folder.appending(path: "Out", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

        let output = try await PDFToolsEngine().run(
            [.pdfFile(bad), .pdfFile(good)],
            options: PDFToolsEngine.options(.compress),
            context: ToolContext(host: .app, workDirectory: out)
        )
        guard case .file(let url, let type) = output else {
            Issue.record("Expected one file, got \(output)")
            return
        }
        #expect(type == .pdf)
        #expect(url.lastPathComponent == "Good-compressed.pdf")
    }
}

@Test func theEngineMergesAndConvertsImages() async throws {
    try await withFolder { folder in
        let first = try PDFFixture.write(named: "One.pdf", pages: pages("1"), in: folder)
        let second = try PDFFixture.write(named: "Two.pdf", pages: pages("2"), in: folder)
        let context = ToolContext(host: .appIntent, workDirectory: folder)
        let merged = try await PDFToolsEngine().run([.pdfFile(first), .pdfFile(second)], options: PDFToolsEngine.options(.merge), context: context)
        guard case .file(let url, _) = merged else {
            Issue.record("Expected a file")
            return
        }
        #expect(try pageTexts(url) == ["1", "2"])

        // Images become a PDF without naming the operation.
        let image = try PDFFixture.writeImage(named: "Picture.jpg", width: 50, height: 80, in: folder)
        let options = PDFToolsEngine.options(.imagesToPDF, settings: ImagesToPDFOptions(pageSize: .fitImage, margin: .none))
        let made = try await PDFToolsEngine().run([.imageFile(image)], options: options, context: context)
        guard case .file(let pdf, _) = made else {
            Issue.record("Expected a file")
            return
        }
        #expect(PDFDocument(url: pdf)?.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 50, height: 80))
        let defaulted = try await PDFToolsEngine().run([.imageFile(image)], options: .empty, context: context)
        guard case .file = defaulted else {
            Issue.record("Expected a file")
            return
        }
    }
}

@Test func theEngineRejectsWhatItCannotDo() async throws {
    try await withFolder { folder in
        let context = ToolContext(host: .app, workDirectory: folder)
        let pdf = try PDFFixture.write(named: "One.pdf", pages: pages("1"), in: folder)
        await #expect(throws: PDFToolsError.unsupportedOperation("")) {
            _ = try await PDFToolsEngine().run([.pdfFile(pdf)], options: .empty, context: context)
        }
        await #expect(throws: PDFToolsError.unsupportedOperation("shred")) {
            _ = try await PDFToolsEngine().run([.pdfFile(pdf)], options: ToolOptions(["operation": "shred"]), context: context)
        }
        await #expect(throws: PDFToolsError.wrongInputs) {
            _ = try await PDFToolsEngine().run([.text("x")], options: PDFToolsEngine.options(.merge), context: context)
        }
    }
}

@Test func cancellingConversionLeavesNoImages() async throws {
    try await withFolder { folder in
        let source = try PDFFixture.write(named: "Many.pdf", pages: pages("1", "2", "3", "4"), in: folder)
        let out = folder.appending(path: "Out", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try PDFProcessor.toImages(PDFSource(url: source), options: PDFToImagesOptions(), into: out)
        }
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        #expect(try FileManager.default.contentsOfDirectory(atPath: out.path(percentEncoded: false)).isEmpty)
    }
}

@Test func theDescriptorMatchesThePlan() {
    let descriptor = PDFToolsEngine.descriptor
    #expect(descriptor.category == .documents)
    #expect(descriptor.share?.acceptedKinds == [.pdf, .image])
    #expect(descriptor.share?.maxItems == 20)
    #expect(descriptor.share?.weight == .light)
    #expect(descriptor.tier == .free)
}
