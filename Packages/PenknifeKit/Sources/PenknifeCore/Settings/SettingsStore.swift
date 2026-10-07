import Foundation

/// A thin, thread-safe wrapper around `UserDefaults` that stores every
/// value as JSON-encoded `Data`.
///
/// `SettingsStore` is `Sendable` because `UserDefaults` is documented as
/// thread-safe (its Objective-C implementation serializes access
/// internally). The Swift SDK does not yet mark `UserDefaults` as
/// `Sendable`, so the conformance is declared `@unchecked`.
public final class SettingsStore: @unchecked Sendable {
    private let defaults: UserDefaults

    /// Creates a store backed by the given `UserDefaults` instance.
    ///
    /// Use this initializer for tests and dependency injection.
    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// Creates a store backed by the App Group shared defaults.
    ///
    /// - Throws: ``AppGroupError/defaultsUnavailable`` if the App Group
    ///   suite cannot be created.
    public static func appGroup() throws -> SettingsStore {
        SettingsStore(defaults: try AppGroup.userDefaults())
    }

    /// Returns the stored value for the given key, or the key's default
    /// value if nothing is stored or the stored data is corrupt.
    public func value<V>(for key: SettingKey<V>) -> V {
        guard let data = defaults.data(forKey: key.name) else {
            return key.defaultValue
        }
        do {
            return try JSONDecoder().decode(V.self, from: data)
        } catch {
            return key.defaultValue
        }
    }

    /// Stores a value for the given key as JSON-encoded data.
    public func set<V>(_ value: V, for key: SettingKey<V>) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key.name)
    }

    /// Removes the stored value for the given key so subsequent reads
    /// return the default.
    public func reset<V>(_ key: SettingKey<V>) {
        defaults.removeObject(forKey: key.name)
    }
}
