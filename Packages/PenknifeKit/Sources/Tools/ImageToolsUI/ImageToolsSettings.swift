import Foundation
import ImageTools
import PenknifeCore

/// Where Image Tools keeps its options, shared by the app and the share
/// extension through the App Group store.
enum ImageToolsSettings {
    /// The saved options. A missing or unreadable value gives the defaults
    /// (``SettingsStore`` falls back to the key's default).
    static let optionsKey = SettingKey("penknife.imageTools.options", default: ImageToolsOptions())

    /// The saved options with every number clamped into range, so a value
    /// written by an older version or edited by hand cannot ask for an
    /// impossible size or quality.
    static func load(from store: SettingsStore) -> ImageToolsOptions {
        store.value(for: optionsKey).sanitized
    }
}
