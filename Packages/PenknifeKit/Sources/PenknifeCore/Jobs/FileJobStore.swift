import Foundation
import UniformTypeIdentifiers

/// A file to copy into a new job.
public struct JobInputSource: Sendable {
    public let url: URL
    public let kind: SharedItemKind

    public init(url: URL, kind: SharedItemKind) {
        self.url = url
        self.kind = kind
    }
}

/// A job folder whose `job.json` could not be read. It is moved aside so
/// it never stops the other jobs from loading, and is listed so the user
/// can delete it.
public struct UnreadableJob: Sendable, Equatable, Identifiable {
    /// The folder's name inside the unreadable area.
    public let id: String
    /// Why it could not be read, for the screen.
    public let reason: String
}

/// Every job, plus the folders that could not be read.
public struct JobListing: Sendable, Equatable {
    /// Newest first, by ``Job/createdAt``.
    public var jobs: [Job]
    public var unreadable: [UnreadableJob]

    public static let empty = JobListing(jobs: [], unreadable: [])
}

/// Errors from ``FileJobStore``.
public enum JobStoreError: Error, Equatable, LocalizedError {
    /// No job has this ID.
    case notFound(UUID)
    /// `job.json` was written by a newer version of Penknife.
    case unsupportedSchema(Int)
    /// A job needs at least one input.
    case noInputs

    public var errorDescription: String? {
        switch self {
        case .notFound:
            String(localized: "This job no longer exists.", bundle: .module)
        case .unsupportedSchema:
            String(localized: "This job was made by a newer version of Penknife.", bundle: .module)
        case .noInputs:
            String(localized: "There was nothing to hand off.", bundle: .module)
        }
    }
}

/// Stores jobs as folders in the App Group container, shared by the share
/// extension (which creates jobs) and the app (which runs them).
///
/// Layout, under ``root``:
/// - `<uuid>/job.json`, `<uuid>/inputs/`, `<uuid>/outputs/` for each job;
/// - `.staging/` where a new job is assembled before it appears;
/// - `.unreadable/` where folders with a damaged `job.json` are moved.
///
/// A new job is built completely in `.staging` and then renamed into
/// place, so the app never sees a job whose inputs are still being
/// copied. `job.json` is always written atomically. Folders use the
/// `completeUntilFirstUserAuthentication` protection class and are
/// excluded from backups. Times come from `job.json`, never from file
/// timestamps.
public actor FileJobStore {
    public nonisolated let root: URL
    private let now: @Sendable () -> Date

    /// The name of each job's description file.
    static let jobFileName = "job.json"
    static let inputsFolder = "inputs"
    static let outputsFolder = "outputs"
    static let stagingFolder = ".staging"
    static let unreadableFolder = ".unreadable"

    /// How long a finished job is kept.
    public static let finishedJobLifetime: TimeInterval = 7 * 24 * 60 * 60

    /// Staging folders older than this are left over from a handoff that
    /// never finished, e.g. when the extension was ended mid-copy.
    static let stagingLifetime: TimeInterval = 24 * 60 * 60

    /// Creates a store in `root`; `now` is injectable for tests.
    public init(root: URL, now: @escaping @Sendable () -> Date = { .now }) {
        self.root = root
        self.now = now
    }

    /// The store in the App Group container's "Jobs" folder.
    ///
    /// - Throws: ``AppGroupError/containerUnavailable``.
    public static func appGroup() throws -> FileJobStore {
        FileJobStore(root: try AppGroup.containerURL().appending(path: "Jobs", directoryHint: .isDirectory))
    }

    // MARK: - Creating

    /// Copies `inputs` into a new pending job and returns it.
    ///
    /// The sources are only read. Input names are made unique within the
    /// job.
    public func create(toolID: ToolID, options: ToolOptions = .empty, inputs: [JobInputSource]) throws -> Job {
        guard !inputs.isEmpty else { throw JobStoreError.noInputs }
        let manager = FileManager.default
        try Self.makeProtectedDirectory(root)

        let staging = try WorkDirectory.create(in: root.appending(path: Self.stagingFolder, directoryHint: .isDirectory))
        do {
            let inputsFolder = staging.url.appending(path: Self.inputsFolder, directoryHint: .isDirectory)
            try Self.makeProtectedDirectory(inputsFolder)
            try Self.makeProtectedDirectory(staging.url.appending(path: Self.outputsFolder, directoryHint: .isDirectory))

            var files: [Job.File] = []
            var used: Set<String> = []
            for input in inputs {
                let name = Self.uniqueName(input.url.lastPathComponent, used: &used)
                let destination = inputsFolder.appending(path: name)
                try manager.copyItem(at: input.url, to: destination)
                files.append(Job.File(
                    name: name,
                    contentType: Self.contentType(of: destination),
                    byteSize: Self.byteSize(of: destination),
                    kind: input.kind
                ))
            }

            let job = Job(toolID: toolID, createdAt: now(), options: options, inputs: files)
            try Self.write(job, to: staging.url)
            // The rename is atomic, so the job appears complete or not at all.
            try manager.moveItem(at: staging.url, to: folder(for: job.id))
            return job
        } catch {
            try? staging.remove()
            throw error
        }
    }

    // MARK: - Reading

    /// The job with `id`.
    ///
    /// - Throws: ``JobStoreError/notFound(_:)`` when there is no such job,
    ///   or the decoding error when `job.json` is damaged.
    public func job(_ id: UUID) throws -> Job {
        let file = folder(for: id).appending(path: Self.jobFileName)
        guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else {
            throw JobStoreError.notFound(id)
        }
        return try Self.read(file)
    }

    /// Every job, newest first. Folders whose `job.json` is missing or
    /// damaged are moved to the unreadable area and reported there; they
    /// never stop the listing.
    public func listing() -> JobListing {
        let manager = FileManager.default
        let entries = (try? manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        var jobs: [Job] = []
        for entry in entries where !entry.lastPathComponent.hasPrefix(".") {
            guard UUID(uuidString: entry.lastPathComponent) != nil else { continue }
            do {
                jobs.append(try Self.read(entry.appending(path: Self.jobFileName)))
            } catch {
                isolate(entry)
            }
        }
        jobs.sort { $0.createdAt > $1.createdAt }
        return JobListing(jobs: jobs, unreadable: unreadableJobs())
    }

    /// The URL of an input file of `job`.
    public nonisolated func inputURL(_ file: Job.File, of job: Job) -> URL {
        folder(for: job.id).appending(path: Self.inputsFolder).appending(path: file.name)
    }

    /// The URLs of `job`'s outputs, in order.
    public nonisolated func outputURLs(of job: Job) -> [URL] {
        let folder = outputsFolder(for: job.id)
        return job.outputs.map { folder.appending(path: $0.name) }
    }

    /// The folder holding `id`'s outputs.
    public nonisolated func outputsFolder(for id: UUID) -> URL {
        folder(for: id).appending(path: Self.outputsFolder, directoryHint: .isDirectory)
    }

    // MARK: - Changing

    /// Applies `change` to the stored job and writes it back atomically.
    ///
    /// - Throws: ``JobStoreError/notFound(_:)`` when the job was deleted.
    @discardableResult
    public func update(_ id: UUID, _ change: @Sendable (inout Job) -> Void) throws -> Job {
        var job = try job(id)
        change(&job)
        try Self.write(job, to: folder(for: id))
        return job
    }

    /// A new, empty folder inside the job for one run's engine output. The
    /// runner moves the results into `outputs/` and deletes this folder.
    public func makeRunFolder(for id: UUID) throws -> URL {
        guard FileManager.default.fileExists(atPath: folder(for: id).path(percentEncoded: false)) else {
            throw JobStoreError.notFound(id)
        }
        let run = folder(for: id).appending(path: "run-\(UUID().uuidString)", directoryHint: .isDirectory)
        try Self.makeProtectedDirectory(run)
        return run
    }

    /// Deletes every output file and every leftover run folder of `id`,
    /// leaving an empty `outputs/` folder.
    public func clearOutputs(of id: UUID) throws {
        let manager = FileManager.default
        let outputs = outputsFolder(for: id)
        try? manager.removeItem(at: outputs)
        try Self.makeProtectedDirectory(outputs)
        let entries = (try? manager.contentsOfDirectory(at: folder(for: id), includingPropertiesForKeys: nil)) ?? []
        for entry in entries where entry.lastPathComponent.hasPrefix("run-") {
            try? manager.removeItem(at: entry)
        }
    }

    /// Moves `files` from a run folder into `id`'s outputs, keeping their
    /// names unless two collide, and returns their descriptions.
    public func adoptOutputs(_ files: [URL], for id: UUID) throws -> [Job.File] {
        let outputs = outputsFolder(for: id)
        try Self.makeProtectedDirectory(outputs)
        var used: Set<String> = []
        return try files.map { file in
            let name = Self.uniqueName(file.lastPathComponent, used: &used)
            let destination = outputs.appending(path: name)
            try FileManager.default.moveItem(at: file, to: destination)
            return Job.File(name: name, contentType: Self.contentType(of: destination), byteSize: Self.byteSize(of: destination))
        }
    }

    /// Deletes the job and all its files.
    public func delete(_ id: UUID) throws {
        do {
            try FileManager.default.removeItem(at: folder(for: id))
        } catch CocoaError.fileNoSuchFile {
            throw JobStoreError.notFound(id)
        }
    }

    /// Deletes one unreadable folder.
    public func deleteUnreadable(_ id: String) throws {
        try FileManager.default.removeItem(at: unreadableRoot.appending(path: id, directoryHint: .isDirectory))
    }

    /// Deletes finished jobs older than ``finishedJobLifetime`` and
    /// staging folders left by handoffs that never finished. Pending and
    /// running jobs are never purged. Returns how many jobs were deleted.
    @discardableResult
    public func purge() -> Int {
        let cutoff = now().addingTimeInterval(-Self.finishedJobLifetime)
        var deleted = 0
        for job in listing().jobs where job.state.isFinished {
            guard (job.finishedAt ?? job.createdAt) < cutoff else { continue }
            if (try? delete(job.id)) != nil { deleted += 1 }
        }
        try? WorkDirectory.purge(
            in: root.appending(path: Self.stagingFolder, directoryHint: .isDirectory),
            olderThan: now().addingTimeInterval(-Self.stagingLifetime)
        )
        return deleted
    }

    // MARK: - Helpers

    private nonisolated func folder(for id: UUID) -> URL {
        root.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    private var unreadableRoot: URL {
        root.appending(path: Self.unreadableFolder, directoryHint: .isDirectory)
    }

    /// Moves a damaged job folder out of the way so it is never read again.
    private func isolate(_ folder: URL) {
        let manager = FileManager.default
        do {
            try Self.makeProtectedDirectory(unreadableRoot)
            try manager.moveItem(at: folder, to: unreadableRoot.appending(path: folder.lastPathComponent))
        } catch {
            // Already moved by an earlier listing, or the move failed: a
            // folder name collision gets a unique suffix.
            try? manager.moveItem(at: folder, to: unreadableRoot.appending(path: "\(folder.lastPathComponent)-\(UUID().uuidString)"))
        }
    }

    private func unreadableJobs() -> [UnreadableJob] {
        let entries = (try? FileManager.default.contentsOfDirectory(at: unreadableRoot, includingPropertiesForKeys: nil)) ?? []
        return entries
            .map { entry in
                let reason: String
                do {
                    _ = try Self.read(entry.appending(path: Self.jobFileName))
                    reason = String(localized: "The job's details could not be read.", bundle: .module)
                } catch JobStoreError.unsupportedSchema {
                    reason = String(localized: "This job was made by a newer version of Penknife.", bundle: .module)
                } catch {
                    reason = String(localized: "The job's details are missing or damaged.", bundle: .module)
                }
                return UnreadableJob(id: entry.lastPathComponent, reason: reason)
            }
            .sorted { $0.id < $1.id }
    }

    static func read(_ file: URL) throws -> Job {
        let data = try Data(contentsOf: file)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        // The version is checked before the rest, so a newer layout is
        // reported as such rather than as damage.
        struct Version: Decodable { let schemaVersion: Int }
        let version = try decoder.decode(Version.self, from: data).schemaVersion
        guard version <= Job.currentSchemaVersion else { throw JobStoreError.unsupportedSchema(version) }
        return try decoder.decode(Job.self, from: data)
    }

    static func write(_ job: Job, to folder: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(job)
        try data.write(to: folder.appending(path: jobFileName), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Creates `url` (and parents) with the job protection class and
    /// excludes it from backups.
    static func makeProtectedDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        )
        var excluded = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try excluded.setResourceValues(values)
    }

    /// `name`, or "name-2.ext", "name-3.ext"... when already used,
    /// comparing without case. Empty or path-like names become "File".
    static func uniqueName(_ name: String, used: inout Set<String>) -> String {
        let safe = name.replacingOccurrences(of: "/", with: "-")
        let base = safe.isEmpty || safe.hasPrefix(".") ? "File" + safe : safe
        let url = URL(filePath: base)
        let stem = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var candidate = base
        var number = 2
        while used.contains(candidate.lowercased()) {
            candidate = ext.isEmpty ? "\(stem)-\(number)" : "\(stem)-\(number).\(ext)"
            number += 1
        }
        used.insert(candidate.lowercased())
        return candidate
    }

    static func contentType(of url: URL) -> String {
        (UTType(filenameExtension: url.pathExtension) ?? .data).identifier
    }

    static func byteSize(of url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }
}
