import Foundation
import Synchronization
import Testing
@testable import PenknifeCore

/// A gate a fake engine waits at until the test opens it. Waiting throws
/// `CancellationError` when the waiting task is cancelled, as a real
/// engine checking cancellation would.
actor Gate {
    private var isOpen = false
    private var waiters: [UUID: CheckedContinuation<Void, any Error>] = [:]

    func open() {
        isOpen = true
        for waiter in waiters.values { waiter.resume() }
        waiters = [:]
    }

    func wait() async throws {
        if isOpen { return }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                if isOpen {
                    continuation.resume()
                } else if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                } else {
                    waiters[id] = continuation
                }
            }
        } onCancel: {
            Task { await self.cancelWaiter(id) }
        }
    }

    private func cancelWaiter(_ id: UUID) {
        waiters.removeValue(forKey: id)?.resume(throwing: CancellationError())
    }
}

/// What a ``FakeHeavyEngine`` does and has done, shared with the test.
final class FakeEngineControl: Sendable {
    /// Each run waits here after reporting half its progress.
    let gate = Gate()
    /// The test reads "started <input>" and "finished <input>" from here.
    let events: AsyncStream<String>
    private let continuation: AsyncStream<String>.Continuation
    private let state = Mutex(State())

    private struct State {
        var failuresLeft = 0
        var running = 0
        var maxConcurrent = 0
        var runs = 0
    }

    init(failures: Int = 0) {
        (events, continuation) = AsyncStream.makeStream()
        state.withLock { $0.failuresLeft = failures }
    }

    var maxConcurrent: Int { state.withLock { $0.maxConcurrent } }
    var runs: Int { state.withLock { $0.runs } }

    func begin(_ name: String) -> Bool {
        let shouldFail = state.withLock { state in
            state.runs += 1
            state.running += 1
            state.maxConcurrent = max(state.maxConcurrent, state.running)
            guard state.failuresLeft > 0 else { return false }
            state.failuresLeft -= 1
            return true
        }
        continuation.yield("started \(name)")
        return shouldFail
    }

    func end(_ name: String) {
        state.withLock { $0.running -= 1 }
        continuation.yield("finished \(name)")
    }
}

struct FakeEngineError: LocalizedError {
    var errorDescription: String? { "The fake engine failed on purpose." }
}

/// A test-only heavy engine: reports 25% and 50%, writes a partial file,
/// waits at the control's gate, then writes "<input>-done.txt".
struct FakeHeavyEngine: ToolEngine {
    static let descriptor = ToolDescriptor(
        id: "fake.heavy",
        title: "Fake Heavy Tool",
        summary: "A test-only tool whose work is handed to the app.",
        systemImage: "film",
        category: .media,
        tier: .free,
        hasInAppScreen: false,
        share: ShareCapability(acceptedKinds: [.movie, .pdf], maxItems: 2, weight: .heavy),
        hasAppIntent: false
    )

    let control: FakeEngineControl

    func run(_ inputs: [ToolInput], options: ToolOptions, context: ToolContext) async throws -> ToolOutput {
        guard case .movieFile(let input)? = inputs.first else { throw FakeEngineError() }
        let name = input.deletingPathExtension().lastPathComponent
        let shouldFail = control.begin(name)
        defer { control.end(name) }

        context.reportProgress(0.25)
        let partial = context.workDirectory.appending(path: "\(name)-partial.txt")
        try Data("partial".utf8).write(to: partial)
        context.reportProgress(0.5)
        try await control.gate.wait()
        if shouldFail { throw FakeEngineError() }

        try Task.checkCancellation()
        try FileManager.default.removeItem(at: partial)
        let output = context.workDirectory.appending(path: "\(name)-done.txt")
        try Data("done \(options["note"] ?? "")".utf8).write(to: output)
        context.reportProgress(1)
        return .file(output, contentType: .plainText)
    }
}

/// A clock the test moves by hand.
final class TestClock: Sendable {
    private let date = Mutex(Date(timeIntervalSince1970: 1_800_000_000))

    var now: Date { date.withLock { $0 } }

    func advance(by interval: TimeInterval) {
        date.withLock { $0 = $0.addingTimeInterval(interval) }
    }
}

/// A notifier whose permission the test sets, recording what it is asked.
final class FakeNotifier: JobNotifying {
    private struct State {
        var permission: JobNotificationPermission
        var answer: Bool
        var failPosting: Bool
        var requests = 0
        var posted: [UUID] = []
    }
    private let state: Mutex<State>

    init(permission: JobNotificationPermission, answer: Bool = true, failPosting: Bool = false) {
        state = Mutex(State(permission: permission, answer: answer, failPosting: failPosting))
    }

    var requests: Int { state.withLock { $0.requests } }
    var posted: [UUID] { state.withLock { $0.posted } }

    func permission() async -> JobNotificationPermission { state.withLock { $0.permission } }

    func requestPermission() async -> Bool {
        state.withLock { state in
            state.requests += 1
            state.permission = state.answer ? .allowed : .denied
            return state.answer
        }
    }

    func postReady(jobID: UUID, toolTitle: String) async throws {
        let fail = state.withLock { state in
            if !state.failPosting { state.posted.append(jobID) }
            return state.failPosting
        }
        if fail { throw FakeEngineError() }
    }
}

/// Collects a runner's observer calls so a test can wait for a state
/// without sleeping.
final class JobChanges: Sendable {
    let stream: AsyncStream<Job?>
    let continuation: AsyncStream<Job?>.Continuation

    init() {
        (stream, continuation) = AsyncStream.makeStream()
    }

    var observer: JobRunner.Observer {
        { [continuation] _, job in continuation.yield(job) }
    }

    /// Waits for the first change that satisfies `condition`.
    func first(where condition: (Job) -> Bool) async -> Job? {
        for await job in stream {
            if let job, condition(job) { return job }
        }
        return nil
    }
}

/// A fresh store root that is deleted afterwards.
func withJobRoot<T>(_ body: (URL) async throws -> T) async throws -> T {
    let root = FileManager.default.temporaryDirectory.appending(path: "JobTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    return try await body(root)
}

/// Writes a small "movie" file to hand off.
func makeSource(_ name: String, in root: URL) throws -> URL {
    // A dot folder, which the store's listing never reads.
    let folder = root.appending(path: ".sources-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appending(path: name)
    try Data(repeating: 7, count: 1024).write(to: url)
    return url
}
