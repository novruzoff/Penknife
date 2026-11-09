@testable import PenknifeAppIntents
import AppIntents
import Foundation
import PenknifeIntents
import Testing
@testable import ColorTools

@Test func theColorIntentsUseColorTools() async throws {
    #expect(try await ConvertColorIntent(color: "#FF8800").perform().value?.contains("RGB rgb(255 136 0)") == true)
    await #expect(throws: ColorParseError.unrecognized) { _ = try await ConvertColorIntent(color: "nope").perform() }

    try await withFolder { folder in
        let url = try writePNG(width: 2, height: 2, in: folder) { _, _ in (0x33, 0x66, 0x99) }
        let summary = try await IntentEnvironment.$workParent.withValue(folder.appending(path: "Work")) {
            try await PickColorFromImageIntent(image: IntentFile(fileURL: url, filename: "Swatch.png")).perform().value
        }
        #expect(summary?.contains("HEX #336699") == true)
    }
}
