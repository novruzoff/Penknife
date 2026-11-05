import AppIntents
import Foundation
import PenknifeCore
import UniformTypeIdentifiers

/// What intents read and write, replaceable in tests through task-local
/// values, so `perform()` can run against fakes.
public enum IntentEnvironment {
    /// Settings; the App Group store unless a test sets its own.
    @TaskLocal public static var settings: SettingsStore? = try? SettingsStore.appGroup()

    /// Where intents write their output files.
    @TaskLocal public static var workParent: URL = WorkDirectory.temporaryParent()

    /// The job store for intents that run jobs; the App Group store unless
    /// a test sets its own.
    @TaskLocal public static var jobStore: FileJobStore? = try? FileJobStore.appGroup()
}

/// Errors common to Penknife's intents.
public enum IntentInputError: Error, LocalizedError {
    case noFiles
    case unreadableFile(String)

    public var errorDescription: String? {
        switch self {
        case .noFiles: String(localized: "Give at least one file.", bundle: .module)
        case .unreadableFile(let name): String(localized: "\"\(name)\" could not be read.", bundle: .module)
        }
    }
}

/// Files in and out of intents.
public enum IntentFiles {
    /// A fresh output folder for one intent run. Folders are named like
    /// work directories, so the app's launch purge removes leftovers.
    public static func makeFolder() throws -> URL {
        try WorkDirectory.create(in: IntentEnvironment.workParent).url
    }

    /// Each file on disk in `folder`: files the system passes by URL are
    /// copied (they may be security-scoped or temporary), and files passed
    /// as data are written out.
    public static func materialize(_ files: [IntentFile], in folder: URL) throws -> [URL] {
        guard !files.isEmpty else { throw IntentInputError.noFiles }
        var used: Set<String> = []
        return try files.enumerated().map { position, file in
            var name = file.filename.isEmpty ? "File-\(position + 1)" : file.filename
            if used.contains(name.lowercased()) { name = "\(position + 1)-" + name }
            used.insert(name.lowercased())
            let subfolder = folder.appending(path: "in-\(position + 1)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: subfolder, withIntermediateDirectories: true)
            let destination = subfolder.appending(path: name)
            if let url = file.fileURL {
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                do {
                    try FileManager.default.copyItem(at: url, to: destination)
                } catch {
                    throw IntentInputError.unreadableFile(name)
                }
            } else {
                try file.data.write(to: destination)
            }
            return destination
        }
    }

    /// An intent file for a result on disk.
    public static func file(_ url: URL, type: UTType? = nil) -> IntentFile {
        IntentFile(fileURL: url, filename: url.lastPathComponent, type: type ?? UTType(filenameExtension: url.pathExtension))
    }
}
