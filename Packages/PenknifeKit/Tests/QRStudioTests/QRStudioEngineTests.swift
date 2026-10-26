import Foundation
import ImageIO
import Testing
import PenknifeCore
import PenknifeTools
@testable import QRStudio

/// Creates a fresh temporary work directory, runs `body` with it and
/// removes it afterwards.
private func withWorkDirectory(_ body: (URL) async throws -> Void) async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "QRStudioTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try await body(directory)
}

private func run(_ inputs: [ToolInput], in directory: URL) async throws -> ToolOutput {
    try await QRStudioEngine().run(inputs, options: .empty, context: ToolContext(host: .shareExtension, workDirectory: directory))
}

@Test(arguments: [
    (ToolInput.url(URL(string: "https://www.example.com/article?id=42")!), "https://www.example.com/article?id=42"),
    (.text("Meet at the north entrance."), "Meet at the north entrance."),
])
func engineWritesDecodablePNG(input: ToolInput, expected: String) async throws {
    try await withWorkDirectory { directory in
        let output = try await run([input], in: directory)
        guard case .file(let file, let contentType) = output else {
            Issue.record("Expected file output")
            return
        }
        #expect(contentType == .png)
        #expect(file.deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL)

        let data = try Data(contentsOf: file)
        #expect(try await QRDecoder.decode(imageData: data) == [expected])
    }
}

@Test(arguments: [
    ([ToolInput](), QRStudioError.wrongInputCount(0)),
    ([.text("a"), .text("b")], .wrongInputCount(2)),
    ([.imageFile(URL(filePath: "/tmp/a.png"))], .unsupportedInput(.image)),
    ([.pdfFile(URL(filePath: "/tmp/a.pdf"))], .unsupportedInput(.pdf)),
    ([.movieFile(URL(filePath: "/tmp/a.mov"))], .unsupportedInput(.movie)),
])
func engineRejectsWrongInputs(inputs: [ToolInput], expected: QRStudioError) async throws {
    try await withWorkDirectory { directory in
        await #expect(throws: expected) { try await run(inputs, in: directory) }
    }
}

// MARK: - Catalog

@Test func toolCatalogRegistersQRStudio() throws {
    let registry = try ToolRegistry(ToolCatalog.engines)
    #expect(registry.descriptor(for: "qrStudio")?.category == .media)
    for kind in [SharedItemKind.url, .text] {
        #expect(registry.tools(forShared: [kind], itemCount: 1).map(\.id).contains("qrStudio"))
        #expect(!registry.tools(forShared: [kind], itemCount: 2).map(\.id).contains("qrStudio"))
    }
}
