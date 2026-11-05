import Foundation
import UniformTypeIdentifiers

/// Runs pending jobs from a ``FileJobStore``, one at a time, with the
/// engine registered for each job's tool.
///
/// - Progress from the engine (``ToolContext/progress``) is saved to
///   `job.json` in steps of ``progressStep`` and sent to ``setObserver(_:)``.
/// - The engine writes into a run folder inside the job. On success its
///   files move to `outputs/`; on failure or cancellation the run folder
///   is deleted, so no partial output is ever kept.
/// - A job left `running` by an app that was terminated is put back to
///   `pending` by ``recoverInterrupted()`` and runs again from the start.
/// - ``interrupt()`` stops the current job and puts it back to `pending`,
///   for when the system ends background time; ``cancel(_:)`` is the
///   user's choice and leaves it `cancelled`.
public actor JobRunner {
    /// Finds the engine for a tool, e.g. `ToolRegistry.engine(for:)`.
    public typealias EngineLookup = @Sendable (ToolID) -> (any ToolEngine)?

    /// Told about every change to a job; `nil` means it was deleted.
    public typealias Observer = @Sendable (_ id: UUID, _ job: Job?) -> Void

    private let store: FileJobStore
    private let engineLookup: EngineLookup
    private let now: @Sendable () -> Date
    private var observer: Observer?

    /// Saved progress changes at least this much before it is written.
    public static let progressStep = 0.01

    /// Why the current job is being stopped.
    private enum StopReason { case cancelledByUser, interrupted, deleted }

    private var currentID: UUID?
    private var currentTask: Task<ToolOutput, any Error>?
    private var stopReason: StopReason?
    private var lastSavedProgress = 0.0
    private var isDraining = false
    /// Jobs already tried in the current run of the queue, so a job that
    /// fails is not retried in a loop.
    private var attempted: Set<UUID> = []

    public init(store: FileJobStore, engineLookup: @escaping EngineLookup, now: @escaping @Sendable () -> Date = { .now }) {
        self.store = store
        self.engineLookup = engineLookup
        self.now = now
    }

    /// Sets the one observer told about job changes.
    public func setObserver(_ observer: Observer?) {
        self.observer = observer
    }

    /// The job being run, if any.
    public var runningJobID: UUID? { currentID }

    /// Whether ``runPending()`` is working through the queue.
    public var isRunning: Bool { isDraining }

    // MARK: - Running

    /// Runs every pending job, oldest first, one at a time, until none is
    /// left or ``interrupt()`` is called. Returns at once when a run is
    /// already in progress.
    public func runPending() async {
        guard !isDraining else { return }
        isDraining = true
        stopReason = nil
        defer { isDraining = false }
        await recoverInterrupted()

        attempted = []
        while stopReason != .interrupted {
            let pending = await store.listing().jobs
                .filter { $0.state == .pending && !attempted.contains($0.id) }
                .sorted { $0.createdAt < $1.createdAt }
            guard let job = pending.first else { break }
            attempted.insert(job.id)
            await run(job)
        }
    }

    /// Puts back to `pending` any job saved as `running` that this runner
    /// is not running: its app was terminated mid-run. Leftover run files
    /// are deleted.
    public func recoverInterrupted() async {
        for job in await store.listing().jobs where job.state == .running && job.id != currentID {
            try? await store.clearOutputs(of: job.id)
            await save(job.id) {
                $0.state = .pending
                $0.progress = 0
                $0.outputs = []
            }
        }
    }

    private func run(_ job: Job) async {
        let id = job.id
        guard let engine = engineLookup(job.toolID) else {
            await finish(id, state: .failed, error: String(localized: "This tool is not available in this version of Penknife.", bundle: .module))
            return
        }

        let runFolder: URL
        let inputs: [ToolInput]
        do {
            try await store.clearOutputs(of: id)
            runFolder = try await store.makeRunFolder(for: id)
            inputs = try job.inputs.map { try Self.toolInput(for: $0, at: store.inputURL($0, of: job)) }
        } catch {
            await finish(id, state: .failed, error: error.localizedDescription)
            return
        }

        currentID = id
        lastSavedProgress = 0
        await save(id) {
            $0.state = .running
            $0.progress = 0
            $0.errorSummary = nil
            $0.outputs = []
            $0.finishedAt = nil
        }

        let reporter = EngineProgress { [weak self] fraction in
            guard let self else { return }
            Task { await self.receiveProgress(fraction, for: id) }
        }
        let context = ToolContext(host: .app, workDirectory: runFolder, progress: reporter)
        let options = job.options
        let task = Task {
            try await engine.run(inputs, options: options, context: context)
        }
        currentTask = task
        let result = await task.result
        currentTask = nil
        currentID = nil
        let reason = stopReason
        // A user's cancel or delete applies to this job only; an
        // interruption also stops the queue, so it is kept.
        if reason != .interrupted { stopReason = nil }

        switch (result, reason) {
        case (_, .deleted?):
            // The job folder is already gone.
            break
        case (_, .interrupted?):
            try? FileManager.default.removeItem(at: runFolder)
            await save(id) {
                $0.state = .pending
                $0.progress = 0
            }
        case (_, .cancelledByUser?), (.failure(is CancellationError), nil):
            try? FileManager.default.removeItem(at: runFolder)
            await finish(id, state: .cancelled, error: nil)
        case (.failure(let error), nil):
            try? FileManager.default.removeItem(at: runFolder)
            await finish(id, state: .failed, error: error.localizedDescription)
        case (.success(let output), nil):
            do {
                let files = try Self.outputFiles(from: output, in: runFolder)
                let adopted = try await store.adoptOutputs(files, for: id)
                try? FileManager.default.removeItem(at: runFolder)
                let finished = now()
                await save(id) {
                    $0.state = .done
                    $0.progress = 1
                    $0.outputs = adopted
                    $0.errorSummary = nil
                    $0.finishedAt = finished
                }
            } catch {
                try? await store.clearOutputs(of: id)
                await finish(id, state: .failed, error: error.localizedDescription)
            }
        }
    }

    private func receiveProgress(_ fraction: Double, for id: UUID) async {
        // Late reports from a job that has ended, and reports that would
        // move backwards, are dropped.
        guard currentID == id, fraction >= lastSavedProgress + Self.progressStep || (fraction == 1 && lastSavedProgress < 1) else { return }
        lastSavedProgress = fraction
        await save(id) { $0.progress = fraction }
    }

    // MARK: - User actions

    /// Stops `id`: a running job is cancelled (its partial output deleted)
    /// and a pending one is marked cancelled without running.
    public func cancel(_ id: UUID) async {
        if currentID == id {
            stopReason = .cancelledByUser
            currentTask?.cancel()
            return
        }
        guard let job = try? await store.job(id), job.state == .pending else { return }
        await finish(id, state: .cancelled, error: nil)
    }

    /// Stops the current job and puts it back to `pending`, and stops the
    /// queue, e.g. when the system ends the background task.
    public func interrupt() {
        // Only meaningful while the queue runs; an idle runner has nothing
        // to stop, and the next run starts afresh.
        guard isDraining else { return }
        stopReason = .interrupted
        currentTask?.cancel()
    }

    /// Puts a failed or cancelled job back in the queue and runs the queue.
    public func retry(_ id: UUID) async throws {
        let job = try await store.job(id)
        guard job.state == .failed || job.state == .cancelled else { return }
        try await store.clearOutputs(of: id)
        await save(id) {
            $0.state = .pending
            $0.progress = 0
            $0.outputs = []
            $0.errorSummary = nil
            $0.finishedAt = nil
        }
        // A queue already running picks it up; otherwise run it now.
        attempted.remove(id)
        await runPending()
    }

    /// Deletes `id`, stopping it first when it is running.
    public func delete(_ id: UUID) async throws {
        if currentID == id {
            stopReason = .deleted
            currentTask?.cancel()
        }
        try await store.delete(id)
        observer?(id, nil)
    }

    // MARK: - Helpers

    private func finish(_ id: UUID, state: Job.State, error: String?) async {
        let finished = now()
        await save(id) {
            $0.state = state
            $0.errorSummary = error
            $0.outputs = []
            $0.finishedAt = finished
        }
    }

    /// Saves a change and tells the observer. A job deleted meanwhile is
    /// ignored.
    private func save(_ id: UUID, _ change: @escaping @Sendable (inout Job) -> Void) async {
        guard let job = try? await store.update(id, change) else { return }
        observer?(id, job)
    }

    /// The engine input for a stored file.
    static func toolInput(for file: Job.File, at url: URL) throws -> ToolInput {
        switch file.kind ?? .pdf {
        case .image: return .imageFile(url)
        case .pdf: return .pdfFile(url)
        case .movie: return .movieFile(url)
        case .text: return .text(try String(contentsOf: url, encoding: .utf8))
        case .url:
            let text = try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let link = URL(string: text) else { throw CocoaError(.fileReadCorruptFile) }
            return .url(link)
        }
    }

    /// The files an engine's output stands for. Text and links are written
    /// to a text file, so every job's result can be shared and saved.
    static func outputFiles(from output: ToolOutput, in folder: URL) throws -> [URL] {
        switch output {
        case .file(let url, _):
            return [url]
        case .files(let urls):
            return urls
        case .text(let text):
            let url = folder.appending(path: String(localized: "Result", bundle: .module) + ".txt")
            try text.write(to: url, atomically: true, encoding: .utf8)
            return [url]
        case .url(let link):
            let url = folder.appending(path: String(localized: "Link", bundle: .module) + ".txt")
            try link.absoluteString.write(to: url, atomically: true, encoding: .utf8)
            return [url]
        }
    }
}
