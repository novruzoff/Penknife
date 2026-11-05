import Foundation

/// Checks an input file before a framework such as ImageIO opens it.
///
/// ImageIO's error for a zero-byte or unreadable file differs between iOS
/// versions (iOS 27.2 reports a zero-byte file as unreadable, earlier
/// versions as not an image), so engines run this first and report the
/// same error everywhere.
public enum InputFileCheck {
    /// Why a file cannot be used as input.
    public enum Problem: Sendable, Equatable {
        /// The file is missing, is a folder, or cannot be read.
        case unreadable
        /// The file exists and is readable but holds no bytes.
        case empty
    }

    /// The problem with the file at `url`, or `nil` when it is a readable
    /// regular file with at least one byte.
    ///
    /// Only the file's existence, type, read permission and byte size are
    /// read; never its timestamps.
    public static func problem(at url: URL) -> Problem? {
        let path = url.path(percentEncoded: false)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
              !isDirectory.boolValue,
              FileManager.default.isReadableFile(atPath: path),
              let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        else { return .unreadable }
        return size == 0 ? .empty : nil
    }
}
