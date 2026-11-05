import Foundation

/// One piece of heavy work handed to the app, such as compressing a video
/// shared from Photos.
///
/// Stored as `job.json` in the job's folder (see ``FileJobStore``). The
/// creation and finish times are stored here, never read from file
/// timestamps, so cleanup needs no required-reason file APIs.
public struct Job: Codable, Sendable, Identifiable, Equatable {
    /// The `job.json` layout version this build writes. A file with a
    /// higher version was written by a newer Penknife and is reported as
    /// unreadable rather than guessed at.
    public static let currentSchemaVersion = 1

    /// Where a job is in its life.
    public enum State: String, Codable, Sendable, CaseIterable {
        /// Waiting for the app to run it.
        case pending
        /// Being processed now.
        case running
        /// Finished with outputs.
        case done
        /// Stopped with an error; can be retried.
        case failed
        /// Stopped by the user; can be retried.
        case cancelled

        /// Whether the job has stopped for good until the user retries it.
        public var isFinished: Bool {
            switch self {
            case .done, .failed, .cancelled: true
            case .pending, .running: false
            }
        }
    }

    /// A file in the job's `inputs` or `outputs` folder.
    public struct File: Codable, Sendable, Equatable, Hashable {
        /// The file name inside the folder.
        public let name: String
        /// What the file is, e.g. `public.mpeg-4`.
        public let contentType: String
        /// The size in bytes when the file was recorded.
        public let byteSize: Int
        /// For inputs, the shared kind the engine receives it as.
        public let kind: SharedItemKind?

        public init(name: String, contentType: String, byteSize: Int, kind: SharedItemKind? = nil) {
            self.name = name
            self.contentType = contentType
            self.byteSize = byteSize
            self.kind = kind
        }
    }

    public var schemaVersion: Int
    public let id: UUID
    /// The tool whose engine runs the job.
    public let toolID: ToolID
    public let createdAt: Date
    public var state: State
    /// From 0 to 1; meaningful while running and 1 when done.
    public var progress: Double
    /// The engine's options, as given at handoff.
    public var options: ToolOptions
    public var inputs: [File]
    public var outputs: [File]
    /// A short, user-facing reason when the job failed.
    public var errorSummary: String?
    /// When the job became done, failed or cancelled; finished jobs are
    /// purged a week after this.
    public var finishedAt: Date?

    public init(
        id: UUID = UUID(),
        toolID: ToolID,
        createdAt: Date,
        options: ToolOptions = .empty,
        inputs: [File]
    ) {
        self.schemaVersion = Self.currentSchemaVersion
        self.id = id
        self.toolID = toolID
        self.createdAt = createdAt
        self.state = .pending
        self.progress = 0
        self.options = options
        self.inputs = inputs
        self.outputs = []
        self.errorSummary = nil
        self.finishedAt = nil
    }

    /// The bytes of all inputs.
    public var inputByteSize: Int { inputs.reduce(0) { $0 + $1.byteSize } }

    /// The bytes of all outputs.
    public var outputByteSize: Int { outputs.reduce(0) { $0 + $1.byteSize } }
}

/// The `penknife://job/<id>` link that opens a job in the app, used by the
/// "Ready to finish" notification.
public enum JobLink {
    /// The URL scheme registered by the app.
    public static let scheme = "penknife"

    /// The link for the job with `id`.
    public static func url(for id: UUID) -> URL {
        // Built from fixed parts and a UUID string, so it is always valid.
        URL(string: "\(scheme)://job/\(id.uuidString)")!
    }

    /// The job ID in `url`, or `nil` when it is not a job link.
    public static func jobID(from url: URL) -> UUID? {
        guard url.scheme?.lowercased() == scheme,
              url.host()?.lowercased() == "job"
        else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count == 1 else { return nil }
        return UUID(uuidString: parts[0])
    }
}

/// Tells the app's job runner that a screen in the app queued a job, so
/// it starts without waiting for the next activation.
public enum JobQueueSignal {
    /// Posted on the default notification center after a job is created.
    public static let name = Notification.Name("penknife.jobs.queued")

    /// Posts ``name``.
    public static func post() {
        NotificationCenter.default.post(name: name, object: nil)
    }
}
