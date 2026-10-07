/// A typed key for a value stored in ``SettingsStore``.
///
/// Key names are namespaced as `penknife.<area>.<name>` by convention,
/// for example `penknife.privacy.stripMetadata`.
public struct SettingKey<Value: Codable & Sendable>: Sendable {
    /// The string used as the `UserDefaults` key.
    public let name: String

    /// The value returned when nothing is stored under this key.
    public let defaultValue: Value

    /// Creates a setting key.
    ///
    /// - Parameters:
    ///   - name: The `UserDefaults` key, conventionally namespaced as
    ///     `penknife.<area>.<name>`.
    ///   - default: The fallback value when the key is absent or corrupt.
    public init(_ name: String, default defaultValue: Value) {
        self.name = name
        self.defaultValue = defaultValue
    }
}
