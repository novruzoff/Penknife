import Foundation
import Testing
@testable import PenknifeUI
@testable import PhotoMetadata
@testable import PhotoPrivacy

@Test func photoPrivacyStringsComeFromItsCatalog() throws {
    let catalog = try ModuleCatalog.english("Sources/Tools/PhotoPrivacy/Localizable.xcstrings")
    #expect(String(localized: PhotoPrivacyEngine.descriptor.title) == (try ModuleCatalog.format(catalog, "Photo Privacy")))
}

@Test func photoMetadataStringsComeFromItsCatalog() throws {
    let catalog = try ModuleCatalog.english("Sources/PhotoMetadata/Localizable.xcstrings")
    // A positional key: "...between 1 and %1$lld images, but received %2$lld."
    let expected = try ModuleCatalog.format(catalog, "Photo Privacy needs between 1 and %lld images, but received %lld.", 10, 12)
    #expect(PhotoPrivacyError.wrongInputCount(12).errorDescription == expected)
    #expect(expected == "Photo Privacy needs between 1 and 10 images, but received 12.")
}

@Test func penknifeUIStringsComeFromItsCatalog() throws {
    let catalog = try ModuleCatalog.english("Sources/PenknifeUI/Localizable.xcstrings")
    // "Saved %1$lld of %2$lld items. %3$lld could not be saved."
    let message = PhotoLibrarySaver.Summary(saved: 2, failed: 1, media: .items).message
    #expect(message == (try ModuleCatalog.format(catalog, "Saved %lld of %lld items. %lld could not be saved.", 2, 3, 1)))
    #expect(message == "Saved 2 of 3 items. 1 could not be saved.")
    #expect(catalog["Copy"] != nil)
}
