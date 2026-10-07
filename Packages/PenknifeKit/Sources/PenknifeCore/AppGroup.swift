import Foundation

/// The App Group container shared between the main Penknife app and its
/// Share Extension, used for exchanging data through a common suite
/// (e.g. `UserDefaults`, shared file container).
public enum AppGroup {
    /// The App Group identifier configured in both targets' entitlements.
    public static let identifier = "group.com.novruzoff.penknife"

    /// Returns the shared container URL for the App Group.
    ///
    /// - Throws: ``AppGroupError/containerUnavailable`` if the entitlement
    ///   is missing or the system cannot provide a container.
    public static func containerURL() throws -> URL {
        guard let url = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: identifier
        ) else {
            throw AppGroupError.containerUnavailable
        }
        return url
    }

    /// Returns a `UserDefaults` suite backed by the App Group container.
    ///
    /// - Throws: ``AppGroupError/defaultsUnavailable`` if the suite cannot
    ///   be created (e.g. the App Group entitlement is missing).
    public static func userDefaults() throws -> UserDefaults {
        guard let defaults = UserDefaults(suiteName: identifier) else {
            throw AppGroupError.defaultsUnavailable
        }
        return defaults
    }
}

/// Errors thrown when accessing the App Group container or defaults.
public enum AppGroupError: Error, Equatable {
    /// The shared container URL could not be obtained, typically because
    /// the App Group entitlement is not configured.
    case containerUnavailable

    /// The `UserDefaults` suite for the App Group could not be created.
    case defaultsUnavailable
}
