import Foundation
import Testing
import PenknifeCore
import PenknifeTools
@testable import PasswordGenerator

private let context = ToolContext(host: .app, workDirectory: FileManager.default.temporaryDirectory)

private func run(_ inputs: [ToolInput] = [], _ options: [String: String] = [:]) async throws -> String {
    let output = try await PasswordGeneratorEngine().run(inputs, options: ToolOptions(options), context: context)
    guard case .text(let text) = output else {
        Issue.record("Expected text output")
        return ""
    }
    return text
}

@Test func engineDefaultsToPassword() async throws {
    #expect(try await run().count == 20)
    #expect(try await run([], ["mode": "password", "length": "8", "symbols": "false"]).count == 8)
}

@Test func engineGeneratesPassphrase() async throws {
    let value = try await run([], ["mode": "passphrase", "wordCount": "4", "separator": "space"])
    #expect(value.split(separator: " ").count == 4)
}

@Test(arguments: [
    ([ToolInput.text("x")], [String: String](), PasswordGeneratorError.unexpectedInputs(1)),
    ([.url(URL(string: "https://example.com")!), .text("y")], [:], .unexpectedInputs(2)),
    ([], ["mode": "pin"], .invalidOption(name: "mode", value: "pin")),
    ([], ["length": "long"], .invalidOption(name: "length", value: "long")),
    ([], ["digits": "yes"], .invalidOption(name: "digits", value: "yes")),
    ([], ["mode": "passphrase", "separator": "comma"], .invalidOption(name: "separator", value: "comma")),
])
func engineRejectsInputsAndInvalidOptions(inputs: [ToolInput], options: [String: String], expected: PasswordGeneratorError) async {
    await #expect(throws: expected) { try await run(inputs, options) }
}

@Test func toolCatalogContainsAllThreeTools() throws {
    let registry = try ToolRegistry(ToolCatalog.engines)
    let ids = registry.all.map(\.id)
    #expect(Set(ids) == ["linkCleaner", "textTools", "passwordGenerator"])
    #expect(ids.count == Set(ids).count)
    #expect(registry.descriptor(for: "passwordGenerator")?.share == nil)
}
