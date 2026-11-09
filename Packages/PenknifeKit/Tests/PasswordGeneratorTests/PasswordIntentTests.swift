@testable import PenknifeAppIntents
import AppIntents
import Foundation
import PenknifeCore
import PenknifeIntents
import Testing
@testable import PasswordGenerator

/// A settings store of its own, so the real one is never touched.
private func withStore<T>(_ body: (SettingsStore) async throws -> T) async throws -> T {
    let suite = "PasswordIntentTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    return try await body(SettingsStore(defaults: defaults))
}

@Test func theIntentUsesTheSavedPasswordOptions() async throws {
    try await withStore { store in
        store.set(PasswordOptions(length: 32, includeSymbols: false), for: PasswordGeneratorSettings.passwordOptionsKey)
        let password = try await IntentEnvironment.$settings.withValue(store) {
            try await GeneratePasswordIntent(kind: .password).perform().value
        }
        let value = try #require(password)
        #expect(value.count == 32)
        #expect(value.allSatisfy { $0.isLetter || $0.isNumber })
    }
}

@Test func theIntentUsesTheSavedPassphraseOptions() async throws {
    try await withStore { store in
        store.set(PassphraseOptions(wordCount: 4, separator: .hyphen), for: PasswordGeneratorSettings.passphraseOptionsKey)
        let phrase = try await IntentEnvironment.$settings.withValue(store) {
            try await GeneratePasswordIntent(kind: .passphrase).perform().value
        }
        #expect(try #require(phrase).split(separator: "-").count == 4)
    }
}

@Test func theSettingNamesAreUnchanged() {
    #expect(PasswordGeneratorSettings.passwordOptionsKey.name == "penknife.passwordGenerator.passwordOptions")
    #expect(PasswordGeneratorSettings.passphraseOptionsKey.name == "penknife.passwordGenerator.passphraseOptions")
}
