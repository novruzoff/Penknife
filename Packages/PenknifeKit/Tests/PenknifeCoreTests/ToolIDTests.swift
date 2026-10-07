import Foundation
import Testing
@testable import PenknifeCore

@Test func toolIDStringLiteralInit() {
    let id: ToolID = "my.tool"
    #expect(id.rawValue == "my.tool")
}

@Test func toolIDCodableRoundTrip() throws {
    let original = ToolID(rawValue: "round.trip")
    let data = try JSONEncoder().encode(original)
    let decoded = try JSONDecoder().decode(ToolID.self, from: data)
    #expect(decoded == original)
}
