import Foundation
import Testing
@testable import ImageTools
@testable import ImageToolsUI

@Test func imageToolsStringsComeFromItsCatalog() throws {
    let catalog = try ModuleCatalog.english("Sources/Tools/ImageTools/Localizable.xcstrings")
    let error = ImageToolsError.tooLargeForShareSheet(name: "IMG_0001.HEIC", megapixels: 48).errorDescription
    #expect(error == (try ModuleCatalog.format(catalog, "\"%@\" would be %lld megapixels, more than the share sheet can process at once. Choose a smaller size, or use Image Tools in the Penknife app.", "IMG_0001.HEIC", 48)))
}

@MainActor
@Test func imageToolsUIStringsComeFromItsCatalog() async throws {
    let catalog = try ModuleCatalog.english("Sources/Tools/ImageToolsUI/Localizable.xcstrings")
    // "%1$@ to %2$@" keeps its English when filled in.
    #expect(try ModuleCatalog.format(catalog, "%@ to %@", "1 MB", "200 KB") == "1 MB to 200 KB")
    try await withTemporaryDirectory { directory in
        let files = try (0...ImageToolsEngine.maxImages).map { try ImageFixture.write(.png, named: "P\($0)", width: 8, height: 8, in: directory) }
        let model = ImageToolsModel(workParent: directory.appending(path: "Work"))
        await model.importFiles(files)
        // The first images up to the limit were added, so the limit is a
        // warning, not an error.
        let limit = try ModuleCatalog.format(catalog, "Only %lld images can be converted at a time, so some were left out.", ImageToolsEngine.maxImages)
        #expect(model.generalMessage == .warning(limit))
        model.tearDown()
    }
}
