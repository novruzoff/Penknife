import Foundation
import Observation

/// Counts successful exports and decides when the app may ask for an App
/// Store review. The one funnel every successful export reports to: Save to
/// Files and a complete Save to Photos in the tools, and the same in a
/// job's detail screen.
///
/// The rule (``shouldRequestReview(successfulExports:lastPromptedVersion:currentVersion:)``):
/// ask after the 3rd successful export; after that, only once the app's
/// version differs from the one last asked in, and at least 3 more exports
/// have succeeded since. The app itself adds the other conditions when it
/// asks: never in the first launch's session, never while a job is waiting
/// or running.
///
/// Stores two values only, in the app's own standard `UserDefaults` (not
/// the App Group): the number of successful exports since the last request
/// and the version last asked in. No analytics, nothing else.
///
/// Off until the app turns it on (``isEnabled``). The share extension and
/// tests never do, so their exports neither count nor write anything.
@MainActor
@Observable
public final class ReviewPrompt {
    /// The one instance the app and the tools report to.
    public static let shared = ReviewPrompt()

    /// Whether exports are counted. Set only by the app at launch; the
    /// share extension links this module but never sets it.
    @ObservationIgnored public var isEnabled = false

    /// Whether the rule says to ask now. The app's root view watches it,
    /// and asks once nothing else stands in the way.
    public private(set) var isDue = false

    /// The stored values' keys, in the app's standard defaults.
    static let exportCountKey = "penknife.review.successfulExports"
    static let lastPromptedVersionKey = "penknife.review.lastPromptedVersion"

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let currentVersion: String

    /// - Parameters:
    ///   - defaults: Where the two values are stored; the app's standard
    ///     defaults unless a test passes its own.
    ///   - currentVersion: The app's version; the bundle's
    ///     `CFBundleShortVersionString` unless a test passes one.
    init(defaults: UserDefaults = .standard, currentVersion: String? = nil) {
        self.defaults = defaults
        self.currentVersion = currentVersion
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? ""
    }

    /// Reports one successful export. Counts it and works out whether a
    /// review is now due; does nothing unless the app turned this on, and
    /// never inside an app extension, as a second guard.
    public func recordSuccessfulExport() {
        guard isEnabled, Bundle.main.bundleURL.pathExtension != "appex" else { return }
        let count = defaults.integer(forKey: Self.exportCountKey) + 1
        defaults.set(count, forKey: Self.exportCountKey)
        isDue = Self.shouldRequestReview(
            successfulExports: count,
            lastPromptedVersion: defaults.string(forKey: Self.lastPromptedVersionKey),
            currentVersion: currentVersion
        )
    }

    /// Records that the app asked: remembers this version and starts the
    /// count again, so the next request needs a new version and 3 more
    /// exports.
    public func didRequestReview() {
        defaults.set(currentVersion, forKey: Self.lastPromptedVersionKey)
        defaults.set(0, forKey: Self.exportCountKey)
        isDue = false
    }

    /// The rule, as a pure function.
    ///
    /// - Parameters:
    ///   - successfulExports: Successful exports since the last request
    ///     (since the first launch, before any request).
    ///   - lastPromptedVersion: The app version last asked in; nil if the
    ///     app has never asked.
    ///   - currentVersion: The running app's version.
    /// - Returns: Whether to ask now: at least 3 exports, and either never
    ///   asked before or last asked in another version.
    public nonisolated static func shouldRequestReview(successfulExports: Int, lastPromptedVersion: String?, currentVersion: String) -> Bool {
        // Fewer than 3 exports since the last request (or ever): too soon.
        guard successfulExports >= 3 else { return false }
        // Never asked: the 3rd export is the time. Asked before: only in a
        // newer version than the one asked in.
        return lastPromptedVersion != currentVersion
    }
}
