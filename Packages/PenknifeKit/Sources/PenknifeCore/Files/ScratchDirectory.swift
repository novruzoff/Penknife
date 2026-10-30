import Foundation

/// Deletes a ``WorkDirectory`` when the last reference to it goes away.
///
/// A screen's model keeps its work directory in one of these (Photo
/// Privacy, Image Tools), so the directory is deleted whenever the model
/// is released, without relying on `onDisappear`, which also runs when the
/// user only switches tabs.
///
/// The cleanup is not a `deinit` on the model itself. Such models are
/// `@MainActor`, and their plain `deinit` is nonisolated, so it could not
/// read the model's main-actor state. Swift 6.2 and later also offer an
/// `isolated deinit`, but when the last release happens off the main
/// actor, that deinit is scheduled to run later on the main actor, which
/// makes deletion asynchronous. This class is `Sendable` and holds only a
/// `Sendable` value, so its nonisolated `deinit` deletes the directory
/// synchronously on whichever thread releases it.
public final class ScratchDirectory: Sendable {
    /// The directory deleted when this object is released.
    public let directory: WorkDirectory

    public init(_ directory: WorkDirectory) {
        self.directory = directory
    }

    deinit {
        // Best effort: a directory that is already gone is fine, and the
        // launch-time purge removes anything left behind.
        try? directory.remove()
    }
}
