import Foundation
import Testing
@testable import PenknifeCore

@Test func toolOptionsCodableRoundTrip() throws {
    var options = ToolOptions(["key": "value", "count": "3"])
    options["extra"] = "yes"
    let data = try JSONEncoder().encode(options)
    let decoded = try JSONDecoder().decode(ToolOptions.self, from: data)
    #expect(decoded == options)
    #expect(decoded["key"] == "value")
    #expect(decoded["count"] == "3")
    #expect(decoded["extra"] == "yes")
}

@Test func toolOptionsSubscript() {
    var options = ToolOptions.empty
    #expect(options["missing"] == nil)
    options["key"] = "val"
    #expect(options["key"] == "val")
    options["key"] = nil
    #expect(options["key"] == nil)
}
