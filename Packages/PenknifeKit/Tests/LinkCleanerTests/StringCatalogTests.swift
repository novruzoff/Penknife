import Foundation
import PenknifeIntents
import Testing
@testable import LinkCleaner

@Test func linkCleanerStringsComeFromItsCatalog() throws {
    let catalog = try ModuleCatalog.english("Sources/Tools/LinkCleaner/Localizable.xcstrings")
    #expect(String(localized: LinkCleanerEngine.descriptor.title) == (try ModuleCatalog.format(catalog, "Link Cleaner")))
    #expect(String(localized: LinkCleanerEngine.descriptor.summary) == (try ModuleCatalog.format(catalog, "Remove tracking parameters from links.")))
}

@Test func penknifeIntentsStringsComeFromItsCatalog() throws {
    let catalog = try ModuleCatalog.english("Sources/PenknifeIntents/Localizable.xcstrings")
    #expect(IntentInputError.unreadableFile("Scan.pdf").errorDescription == (try ModuleCatalog.format(catalog, "\"%@\" could not be read.", "Scan.pdf")))
}
