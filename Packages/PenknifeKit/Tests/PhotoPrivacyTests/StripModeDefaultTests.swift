import Foundation
import Testing
import PenknifeCore
@testable import PhotoPrivacy
@testable import PhotoMetadata

// The starting mode for new users, and that a choice of "all metadata"
// still reads back as itself after the default changed.

@Test func defaultModeIsLocationOnly() {
    #expect(StripMode.default == .locationOnly)
}

/// The app and share extension screens both start from the model's mode,
/// so checking the model covers both.
@MainActor
@Test func newModelStartsInDefaultMode() {
    #expect(PhotoPrivacyModel().mode == .locationOnly)
}

/// The mode is not persisted today. This checks the stored form anyway:
/// a saved "allMetadata" value decodes as all metadata through
/// ``SettingsStore`` even though the key's default is now location only,
/// so persisting the mode later can never turn an existing choice into
/// the new default.
@Test func storedAllMetadataReadsBackAsAllMetadata() throws {
    let suiteName = "PhotoPrivacyTests.mode.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let key = SettingKey("penknife.photoPrivacy.test.mode", default: StripMode.default)
    defaults.set(try JSONEncoder().encode("allMetadata"), forKey: key.name)

    let store = SettingsStore(defaults: defaults)
    #expect(store.value(for: key) == .allMetadata)
}

/// Nothing stored means the new default.
@Test func missingStoredModeReadsAsDefault() throws {
    let suiteName = "PhotoPrivacyTests.mode.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let key = SettingKey("penknife.photoPrivacy.test.mode", default: StripMode.default)
    #expect(SettingsStore(defaults: defaults).value(for: key) == .locationOnly)
}
