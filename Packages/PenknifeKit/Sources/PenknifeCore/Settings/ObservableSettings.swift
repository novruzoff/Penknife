import Observation

/// A `@MainActor` wrapper around ``SettingsStore`` that integrates with
/// Swift's `Observation` framework.
///
/// Because the underlying values live in `UserDefaults` (outside the
/// class), the Observation macro cannot track them automatically. A
/// private `revision` counter is read in every getter and incremented in
/// every setter so that `withObservationTracking` sees a change.
@MainActor
@Observable
public final class ObservableSettings {
    private let store: SettingsStore

    // Read in getters, incremented in setters, so Observation tracks changes.
    private var revision: Int = 0

    /// Creates an observable wrapper around the given store.
    public init(store: SettingsStore) {
        self.store = store
    }

    /// Reads or writes a setting through the underlying store.
    ///
    /// SwiftUI views can use this subscript directly; changes trigger
    /// view updates via the Observation framework.
    public subscript<V>(key: SettingKey<V>) -> V {
        get {
            _ = revision
            return store.value(for: key)
        }
        set {
            store.set(newValue, for: key)
            revision += 1
        }
    }

    /// Bumps the revision counter so that any tracked properties are
    /// re-evaluated.
    ///
    /// Call this when the app returns to the foreground and another
    /// process (e.g. the Share Extension) may have changed values.
    public func reload() {
        revision += 1
    }
}
