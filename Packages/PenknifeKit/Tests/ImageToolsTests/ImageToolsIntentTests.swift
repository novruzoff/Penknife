@testable import PenknifeAppIntents
import AppIntents
import Foundation
import PenknifeIntents
import Testing
import UniformTypeIdentifiers
@testable import ImageTools

@Test func theConvertImageIntentConvertsAndResizes() async throws {
    try await withTemporaryDirectory { directory in
        let image = try ImageFixture.write(.png, named: "Diagram", width: 400, height: 200, in: directory)
        let files = try await IntentEnvironment.$workParent.withValue(directory.appending(path: "Work")) {
            try await ConvertImageIntent(images: [IntentFile(fileURL: image, filename: "Diagram.png")], format: .jpeg, longEdge: 100).perform().value
        }
        let output = try #require(files?.first?.fileURL)
        #expect(output.lastPathComponent == "Diagram-penknife.jpg")
        #expect(ImageProcessor.pixelSize(of: output) == ImagePixelSize(width: 100, height: 50))
    }
}

@Test func theConvertImageIntentNeedsImages() async throws {
    await #expect(throws: IntentInputError.self) {
        _ = try await ConvertImageIntent(images: [], format: .jpeg).perform()
    }
}
