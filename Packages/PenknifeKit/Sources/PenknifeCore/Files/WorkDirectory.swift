import Foundation

/// A scratch directory for one run of a tool, such as the copies of shared
/// photos and the files a tool writes.
///
/// Each work directory is a uniquely named subdirectory of a parent folder.
/// Its contents are protected until the device is first unlocked and are
/// never included in backups. The owner removes it with ``remove()`` when
/// the run ends; ``purge(in:olderThan:)`` removes directories left behind
/// by runs that never got that far, for example after a crash.
///
/// The creation time is part of the directory name, so finding old
/// directories never reads file timestamps.
public struct WorkDirectory: Sendable, Hashable {
    /// The directory's location on disk.
    public let url: URL

    /// Separates the creation time from the unique part of a name.
    private static let separator: Character = "-"

    /// Creates a new, empty work directory inside `parent`, creating
    /// `parent` first when it does not exist.
    ///
    /// The directory uses the `completeUntilFirstUserAuthentication` file
    /// protection class and is excluded from backups.
    ///
    /// - Throws: Any file system error raised while creating the directory
    ///   or setting its attributes.
    public static func create(in parent: URL) throws -> WorkDirectory {
        try create(in: parent, createdAt: .now)
    }

    /// Creates a work directory whose name records `createdAt` as its
    /// creation time; tests use this to make directories that look old.
    static func create(in parent: URL, createdAt: Date) throws -> WorkDirectory {
        // The name is the creation time in whole seconds since 1970, then a
        // UUID, e.g. "1767225600-0D5B...". The UUID makes it unique.
        let seconds = Int(createdAt.timeIntervalSince1970.rounded(.down))
        let name = "\(seconds)\(separator)\(UUID().uuidString)"
        let url = parent.appending(path: name, directoryHint: .isDirectory)

        let protection: [FileAttributeKey: Any] = [
            .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication,
        ]
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true, attributes: protection)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false, attributes: protection)

        // Scratch files can always be recreated, so they never go into
        // iCloud or computer backups.
        var excluded = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try excluded.setResourceValues(values)

        return WorkDirectory(url: url)
    }

    /// Deletes the directory and everything in it.
    ///
    /// - Throws: Any file system error raised while deleting, including
    ///   when the directory no longer exists.
    public func remove() throws {
        try FileManager.default.removeItem(at: url)
    }

    /// Deletes every work directory in `parent` created before `date`.
    ///
    /// Only entries named like work directories are considered; any other
    /// file or folder in `parent` is left alone. A missing `parent` means
    /// there is nothing to purge.
    ///
    /// - Throws: Any file system error raised while listing `parent` or
    ///   deleting a directory.
    public static func purge(in parent: URL, olderThan date: Date) throws {
        let entries: [URL]
        do {
            entries = try FileManager.default.contentsOfDirectory(at: parent, includingPropertiesForKeys: nil)
        } catch CocoaError.fileReadNoSuchFile {
            return
        }

        for entry in entries {
            guard let created = creationDate(fromName: entry.lastPathComponent), created < date else { continue }
            try FileManager.default.removeItem(at: entry)
        }
    }

    /// The "PenknifeWork" folder inside this process's temporary
    /// directory, the usual parent for work directories.
    public static func temporaryParent() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "PenknifeWork", directoryHint: .isDirectory)
    }

    /// Reads the creation time back from a work directory name, or returns
    /// `nil` when the name was not made by ``create(in:)``.
    static func creationDate(fromName name: String) -> Date? {
        let parts = name.split(separator: separator, maxSplits: 1)
        guard parts.count == 2,
              let seconds = Int(parts[0]),
              UUID(uuidString: String(parts[1])) != nil
        else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(seconds))
    }
}
