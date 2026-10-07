import Foundation
import Testing
@testable import PenknifeCore

/// A small Codable struct used to test round-tripping complex values.
private struct Preference: Codable, Equatable, Sendable {
    let name: String
    let count: Int
}

/// Creates a fresh `UserDefaults` suite and returns it along with a
/// cleanup closure that removes the persistent domain.
private func makeTestDefaults() -> (UserDefaults, cleanup: @Sendable () -> Void) {
    let suiteName = "test.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    let cleanup: @Sendable () -> Void = {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }
    return (defaults, cleanup)
}

// MARK: - SettingsStore

@Test func missingValueReturnsDefault() {
    let (defaults, cleanup) = makeTestDefaults()
    defer { cleanup() }
    let store = SettingsStore(defaults: defaults)
    let key = SettingKey<Int>("penknife.test.missing", default: 42)
    #expect(store.value(for: key) == 42)
}

@Test func roundTripBool() {
    let (defaults, cleanup) = makeTestDefaults()
    defer { cleanup() }
    let store = SettingsStore(defaults: defaults)
    let key = SettingKey<Bool>("penknife.test.bool", default: false)
    store.set(true, for: key)
    #expect(store.value(for: key) == true)
}

@Test func roundTripInt() {
    let (defaults, cleanup) = makeTestDefaults()
    defer { cleanup() }
    let store = SettingsStore(defaults: defaults)
    let key = SettingKey<Int>("penknife.test.int", default: 0)
    store.set(99, for: key)
    #expect(store.value(for: key) == 99)
}

@Test func roundTripString() {
    let (defaults, cleanup) = makeTestDefaults()
    defer { cleanup() }
    let store = SettingsStore(defaults: defaults)
    let key = SettingKey<String>("penknife.test.string", default: "")
    store.set("hello", for: key)
    #expect(store.value(for: key) == "hello")
}

@Test func roundTripCodableStruct() {
    let (defaults, cleanup) = makeTestDefaults()
    defer { cleanup() }
    let store = SettingsStore(defaults: defaults)
    let key = SettingKey<Preference>("penknife.test.struct", default: Preference(name: "", count: 0))
    let pref = Preference(name: "dark", count: 3)
    store.set(pref, for: key)
    #expect(store.value(for: key) == pref)
}

@Test func resetRestoresDefault() {
    let (defaults, cleanup) = makeTestDefaults()
    defer { cleanup() }
    let store = SettingsStore(defaults: defaults)
    let key = SettingKey<Int>("penknife.test.reset", default: 7)
    store.set(100, for: key)
    #expect(store.value(for: key) == 100)
    store.reset(key)
    #expect(store.value(for: key) == 7)
}

@Test func corruptDataReturnsDefault() {
    let (defaults, cleanup) = makeTestDefaults()
    defer { cleanup() }
    let store = SettingsStore(defaults: defaults)
    let key = SettingKey<Int>("penknife.test.corrupt", default: 5)
    // Write non-JSON data directly under the key.
    defaults.set(Data([0xFF, 0xFE]), forKey: key.name)
    #expect(store.value(for: key) == 5)
}

// MARK: - ObservableSettings

import Synchronization

@MainActor
@Test func observableSettingsSubscriptTriggersChange() async {
    let (defaults, cleanup) = makeTestDefaults()
    defer { cleanup() }
    let store = SettingsStore(defaults: defaults)
    let settings = ObservableSettings(store: store)
    let key = SettingKey<String>("penknife.test.obs", default: "none")

    let changed = Mutex(false)
    withObservationTracking {
        _ = settings[key]
    } onChange: {
        changed.withLock { $0 = true }
    }
    settings[key] = "updated"
    #expect(changed.withLock { $0 })
    #expect(settings[key] == "updated")
}

@MainActor
@Test func observableSettingsReloadTriggersChange() async {
    let (defaults, cleanup) = makeTestDefaults()
    defer { cleanup() }
    let store = SettingsStore(defaults: defaults)
    let settings = ObservableSettings(store: store)
    let key = SettingKey<Int>("penknife.test.reload", default: 0)

    let changed = Mutex(false)
    withObservationTracking {
        _ = settings[key]
    } onChange: {
        changed.withLock { $0 = true }
    }
    settings.reload()
    #expect(changed.withLock { $0 })
}
