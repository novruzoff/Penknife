import Foundation
import Testing
@testable import PenknifeCore

// PenknifeCore's strings live in its own catalog and give the same English.
@Test func penknifeCoreStringsComeFromItsCatalog() throws {
    let catalog = try ModuleCatalog.english("Sources/PenknifeCore/Localizable.xcstrings")
    #expect(JobStoreError.notFound(UUID()).errorDescription == (try ModuleCatalog.format(catalog, "This job no longer exists.")))
    #expect(JobStoreError.noInputs.errorDescription == "There was nothing to hand off.")
    #expect(catalog["Tap to finish %@ in the Penknife app."] != nil)
}

// The app's and extension's catalogs keep only their own targets' strings.
@Test func appAndExtensionCatalogsHoldOnlyTheirOwnStrings() throws {
    let app = try ModuleCatalog.english("../../Penknife/Localizable.xcstrings")
    let share = try ModuleCatalog.english("../../ShareExtension/Localizable.xcstrings")
    #expect(app["How Penknife Works"] != nil)
    #expect(share["Finish in Penknife"] != nil)
    // Owned by PDFToolsUI and VideoCompressorUI, not by the app.
    #expect(app["Compress in Jobs"] == nil)
    #expect(share["Compress in Jobs"] == nil)
}
