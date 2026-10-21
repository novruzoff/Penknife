import Foundation
import Testing
import PenknifeCore
import PenknifeTools
@testable import TextTools

private let context = ToolContext(host: .app, workDirectory: FileManager.default.temporaryDirectory)

private func run(_ inputs: [ToolInput], operation: String?) async throws -> ToolOutput {
    var options = ToolOptions()
    options[TextToolsEngine.operationOptionKey] = operation
    return try await TextToolsEngine().run(inputs, options: options, context: context)
}

/// A valid input for each operation.
private func sampleInput(for operation: TextOperation) -> String {
    switch operation {
    case .jsonPretty, .jsonMinify: #"{"b": 1, "a": [true]}"#
    case .base64Decode: "aGVsbG8="
    case .jwtDecode: "eyJhbGciOiJub25lIn0.eyJzdWIiOiJ4In0."
    default: "hello world"
    }
}

@Test(arguments: TextOperation.allCases)
func everyOperationReturnsText(_ operation: TextOperation) async throws {
    let output = try await run([.text(sampleInput(for: operation))], operation: operation.rawValue)
    guard case .text(let text) = output else {
        Issue.record("Expected text output")
        return
    }
    #expect(!text.isEmpty)
}

@Test func engineRunsTypedOperations() async throws {
    guard case .text(let upper) = try await run([.text("abc")], operation: "upperCase"),
          case .text(let hash) = try await run([.text("abc")], operation: "sha256"),
          case .text(let stats) = try await run([.text("one two")], operation: "statistics"),
          case .text(let jwt) = try await run([.text(sampleInput(for: .jwtDecode))], operation: "jwtDecode")
    else {
        Issue.record("Expected text output")
        return
    }
    #expect(upper == "ABC")
    #expect(hash == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    #expect(stats.contains("Words: 2"))
    #expect(jwt.hasPrefix("Signature not verified."))
}

@Test(arguments: [
    ([ToolInput.text("x")], nil as String?, TextToolsError.missingOperation),
    ([.text("x")], "reverse", .unknownOperation("reverse")),
    ([.url(URL(string: "https://example.com")!)], "upperCase", .unsupportedInput(.url)),
    ([.text("a"), .text("b")], "upperCase", .wrongInputCount(2)),
    ([], "upperCase", .wrongInputCount(0)),
])
func invalidRequestsThrowTextToolsError(inputs: [ToolInput], operation: String?, expected: TextToolsError) async {
    await #expect(throws: expected) { try await run(inputs, operation: operation) }
}

@Test func operationErrorsPassThrough() async {
    await #expect(throws: JSONSyntaxError.self) { try await run([.text("{a:1}")], operation: "jsonPretty") }
}

@Test func toolCatalogContainsLinkCleanerAndTextTools() throws {
    let registry = try ToolRegistry(ToolCatalog.engines)
    #expect(registry.descriptor(for: "linkCleaner") != nil)
    #expect(registry.descriptor(for: "textTools")?.category == .text)
    #expect(registry.tools(forShared: [.text], itemCount: 1).map(\.id) == ["textTools"])
}
