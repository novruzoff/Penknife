import Foundation
import ImageTools
import PenknifeCore

/// Where Image Tools keeps its options, shared by the app and the share
/// extension through the App Group store.
enum ImageToolsSettings {
    /// The saved options. A missing or unreadable value gives the defaults
    /// (``SettingsStore`` falls back to the key's default).
    static let optionsKey = SettingKey("penknife.imageTools.options", default: ImageToolsOptions())

    /// The options of a share-sheet run that started and has not ended.
    /// A value found when the share screen opens means the extension was
    /// ended during that run, for example for using too much memory.
    static let shareRunInProgressKey = SettingKey<ImageToolsOptions?>("penknife.imageTools.shareRunInProgress", default: nil)

    /// The saved options with every number clamped into range, so a value
    /// written by an older version or edited by hand cannot ask for an
    /// impossible size or quality.
    static func load(from store: SettingsStore) -> ImageToolsOptions {
        store.value(for: optionsKey).sanitized
    }
}

/// What the share screen records in the App Group, so options that end the
/// extension can never start a crash loop:
/// - a "run in progress" marker with the run's options, written before a
///   run converts anything and cleared when it ends; found on the next
///   open, it stops that open from converting on its own;
/// - the options themselves, saved for the app and later shares only after
///   a run with them converted every image.
struct ImageToolsShareRunRecord {
    let store: SettingsStore

    /// The options of a run that never ended, if the last share-sheet
    /// session was ended during one.
    var interruptedRun: ImageToolsOptions? {
        store.value(for: ImageToolsSettings.shareRunInProgressKey)
    }

    /// Records that a run with `options` is starting.
    func runStarted(_ options: ImageToolsOptions) {
        store.set(options, for: ImageToolsSettings.shareRunInProgressKey)
    }

    /// Records that a run ended; its options are saved when it succeeded.
    func runEnded(_ options: ImageToolsOptions, succeeded: Bool) {
        store.reset(ImageToolsSettings.shareRunInProgressKey)
        if succeeded {
            store.set(options, for: ImageToolsSettings.optionsKey)
        }
    }

    /// Forgets an interrupted run, once the user chose to convert again or
    /// closed the screen normally.
    func clearInterruptedRun() {
        store.reset(ImageToolsSettings.shareRunInProgressKey)
    }
}
