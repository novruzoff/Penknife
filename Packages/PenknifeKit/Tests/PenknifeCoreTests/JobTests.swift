import Foundation
import Synchronization
import Testing
@testable import PenknifeCore

// The heavy job flow end to end with a fake engine: handoff from the
// extension, persistence, running with progress, cancel, failure and
// retry, purge, and damaged job files. Everything waits on gates and
// observer events, never on time.

private let movieKind = SharedItemKind.movie

/// A store, a runner using `FakeHeavyEngine`, and its change stream.
private struct Harness {
    let store: FileJobStore
    let runner: JobRunner
    let changes: JobChanges
    let control: FakeEngineControl
    let clock: TestClock

    init(root: URL, failures: Int = 0, clock: TestClock = TestClock()) async {
        let control = FakeEngineControl(failures: failures)
        let store = FileJobStore(root: root, now: { clock.now })
        let engine = FakeHeavyEngine(control: control)
        runner = JobRunner(
            store: store,
            engineLookup: { $0 == FakeHeavyEngine.descriptor.id ? engine : nil },
            now: { clock.now }
        )
        changes = JobChanges()
        self.store = store
        self.control = control
        self.clock = clock
        await runner.setObserver(changes.observer)
    }

    func makeJob(_ name: String = "Clip.mov", root: URL, note: String = "") async throws -> Job {
        let source = try makeSource(name, in: root)
        return try await store.create(
            toolID: FakeHeavyEngine.descriptor.id,
            options: ToolOptions(["note": note]),
            inputs: [JobInputSource(url: source, kind: movieKind)]
        )
    }

    /// Waits for the engine's next event.
    func nextEvent() async -> String? {
        var iterator = control.events.makeAsyncIterator()
        return await iterator.next()
    }
}

private func runFolders(of id: UUID, root: URL) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: root.appending(path: id.uuidString).path(percentEncoded: false))
        .filter { $0.hasPrefix("run-") }
}

// MARK: - Handoff

@Test func handoffCopiesInputsAndPostsTheReadyNotification() async throws {
    try await withJobRoot { root in
        let store = FileJobStore(root: root)
        let notifier = FakeNotifier(permission: .notDetermined, answer: true)
        let source = try makeSource("Clip.mov", in: root)

        let outcome = try await JobHandoff.handOff(
            toolID: FakeHeavyEngine.descriptor.id,
            toolTitle: "Fake Heavy Tool",
            inputs: [JobInputSource(url: source, kind: movieKind)],
            store: store,
            notifier: notifier
        )

        guard case .notificationPosted(let id) = outcome else {
            Issue.record("Expected a notification, got \(outcome)")
            return
        }
        #expect(notifier.requests == 1)
        #expect(notifier.posted == [id])

        let job = try await store.job(id)
        #expect(job.state == .pending)
        #expect(job.inputs.map(\.name) == ["Clip.mov"])
        #expect(job.inputs.first?.kind == .movie)
        #expect(job.inputs.first?.byteSize == 1024)
        // A copy: the source is untouched and the copy has the same bytes.
        #expect(FileManager.default.fileExists(atPath: source.path(percentEncoded: false)))
        #expect(try Data(contentsOf: store.inputURL(job.inputs[0], of: job)) == Data(contentsOf: source))
        // Nothing is left in staging.
        let staging = root.appending(path: ".staging")
        #expect(((try? FileManager.default.contentsOfDirectory(atPath: staging.path(percentEncoded: false))) ?? []).isEmpty)
    }
}

@Test func permissionIsAskedForOnlyAtTheFirstHandoff() async throws {
    try await withJobRoot { root in
        let store = FileJobStore(root: root)
        let notifier = FakeNotifier(permission: .notDetermined, answer: false)
        for _ in 0..<2 {
            let outcome = try await JobHandoff.handOff(
                toolID: FakeHeavyEngine.descriptor.id,
                toolTitle: "Fake",
                inputs: [JobInputSource(url: try makeSource("Clip.mov", in: root), kind: movieKind)],
                store: store,
                notifier: notifier
            )
            guard case .openAppToFinish = outcome else {
                Issue.record("Expected open-the-app, got \(outcome)")
                return
            }
        }
        #expect(notifier.requests == 1)
        #expect(notifier.posted.isEmpty)
        #expect(await store.listing().jobs.count == 2)
    }
}

@Test(arguments: [
    FakeNotifier(permission: .denied),
    FakeNotifier(permission: .allowed, failPosting: true),
])
func withoutANotificationTheUserIsToldToOpenPenknife(notifier: FakeNotifier) async throws {
    try await withJobRoot { root in
        let store = FileJobStore(root: root)
        let outcome = try await JobHandoff.handOff(
            toolID: FakeHeavyEngine.descriptor.id,
            toolTitle: "Fake",
            inputs: [JobInputSource(url: try makeSource("Clip.mov", in: root), kind: movieKind)],
            store: store,
            notifier: notifier
        )
        #expect(outcome == .openAppToFinish(jobID: outcome.jobID))
        #expect(notifier.requests == 0)
        #expect(try await store.job(outcome.jobID).state == .pending)
    }
}

@Test func aFailedCopyLeavesNoJob() async throws {
    try await withJobRoot { root in
        let store = FileJobStore(root: root)
        let missing = root.appending(path: ".sources/Missing.mov")
        await #expect(throws: (any Error).self) {
            _ = try await JobHandoff.handOff(
                toolID: FakeHeavyEngine.descriptor.id,
                toolTitle: "Fake",
                inputs: [JobInputSource(url: missing, kind: movieKind)],
                store: store,
                notifier: FakeNotifier(permission: .allowed)
            )
        }
        #expect(await store.listing() == .empty)
        await #expect(throws: JobStoreError.noInputs) {
            _ = try await store.create(toolID: "fake.heavy", inputs: [])
        }
    }
}

@Test func duplicateInputNamesAreMadeUnique() async throws {
    try await withJobRoot { root in
        let store = FileJobStore(root: root)
        let job = try await store.create(toolID: "fake.heavy", inputs: [
            JobInputSource(url: try makeSource("Clip.mov", in: root), kind: movieKind),
            JobInputSource(url: try makeSource("clip.MOV", in: root), kind: movieKind),
        ])
        #expect(job.inputs.map(\.name) == ["Clip.mov", "clip-2.MOV"])
    }
}

// MARK: - Persistence

@Test func jobsSurviveReopeningTheStore() async throws {
    try await withJobRoot { root in
        let clock = TestClock()
        let job = try await FileJobStore(root: root, now: { clock.now }).create(
            toolID: "fake.heavy",
            options: ToolOptions(["quality": "small"]),
            inputs: [JobInputSource(url: try makeSource("Clip.mov", in: root), kind: movieKind)]
        )

        let reopened = FileJobStore(root: root)
        let loaded = try await reopened.job(job.id)
        #expect(loaded == job)
        #expect(loaded.createdAt == clock.now)
        #expect(loaded.options["quality"] == "small")
        #expect(loaded.schemaVersion == Job.currentSchemaVersion)
        #expect(await reopened.listing().jobs == [job])
    }
}

@Test func listingIsNewestFirst() async throws {
    try await withJobRoot { root in
        let clock = TestClock()
        let store = FileJobStore(root: root, now: { clock.now })
        let first = try await store.create(toolID: "fake.heavy", inputs: [JobInputSource(url: try makeSource("A.mov", in: root), kind: movieKind)])
        clock.advance(by: 60)
        let second = try await store.create(toolID: "fake.heavy", inputs: [JobInputSource(url: try makeSource("B.mov", in: root), kind: movieKind)])
        #expect(await store.listing().jobs.map(\.id) == [second.id, first.id])
    }
}

// MARK: - Running

@Test func aPendingJobRunsWithProgressAndKeepsItsOutput() async throws {
    try await withJobRoot { root in
        let harness = await Harness(root: root)
        let job = try await harness.makeJob(root: root, note: "hello")

        let run = Task { await harness.runner.runPending() }
        #expect(await harness.nextEvent() == "started Clip")
        // Progress reported before the gate reaches the saved job.
        let halfway = await harness.changes.first { $0.progress >= 0.5 }
        #expect(halfway?.state == .running)
        #expect(try await harness.store.job(job.id).progress == 0.5)

        await harness.control.gate.open()
        await run.value

        let done = try await harness.store.job(job.id)
        #expect(done.state == .done)
        #expect(done.progress == 1)
        #expect(done.finishedAt == harness.clock.now)
        #expect(done.outputs.map(\.name) == ["Clip-done.txt"])
        #expect(done.outputs.first?.contentType == "public.plain-text")
        let output = try #require(harness.store.outputURLs(of: done).first)
        #expect(try String(contentsOf: output, encoding: .utf8) == "done hello")
        // The run folder and its partial file are gone.
        #expect(try runFolders(of: job.id, root: root).isEmpty)
    }
}

@Test func jobsRunOneAtATimeOldestFirst() async throws {
    try await withJobRoot { root in
        let harness = await Harness(root: root)
        _ = try await harness.makeJob("First.mov", root: root)
        harness.clock.advance(by: 1)
        _ = try await harness.makeJob("Second.mov", root: root)

        await harness.control.gate.open()
        await harness.runner.runPending()

        var events: [String] = []
        for await event in harness.control.events {
            events.append(event)
            if events.count == 4 { break }
        }
        #expect(events == ["started First", "finished First", "started Second", "finished Second"])
        #expect(harness.control.maxConcurrent == 1)
        #expect(await harness.store.listing().jobs.allSatisfy { $0.state == .done })
    }
}

@Test func cancellingARunningJobDeletesItsPartialOutput() async throws {
    try await withJobRoot { root in
        let harness = await Harness(root: root)
        let job = try await harness.makeJob(root: root)

        let run = Task { await harness.runner.runPending() }
        #expect(await harness.nextEvent() == "started Clip")
        _ = await harness.changes.first { $0.progress >= 0.5 }
        // The partial file exists in the run folder now.
        #expect(try runFolders(of: job.id, root: root).count == 1)

        await harness.runner.cancel(job.id)
        await run.value

        let cancelled = try await harness.store.job(job.id)
        #expect(cancelled.state == .cancelled)
        #expect(cancelled.outputs.isEmpty)
        #expect(cancelled.finishedAt != nil)
        #expect(try runFolders(of: job.id, root: root).isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: harness.store.outputsFolder(for: job.id).path(percentEncoded: false)).isEmpty)
    }
}

@Test func cancellingAPendingJobMeansItNeverRuns() async throws {
    try await withJobRoot { root in
        let harness = await Harness(root: root)
        let job = try await harness.makeJob(root: root)
        await harness.runner.cancel(job.id)
        await harness.runner.runPending()
        #expect(try await harness.store.job(job.id).state == .cancelled)
        #expect(harness.control.runs == 0)
    }
}

@Test func aFailedJobReportsWhyAndCanBeRetried() async throws {
    try await withJobRoot { root in
        let harness = await Harness(root: root, failures: 1)
        let job = try await harness.makeJob(root: root)
        await harness.control.gate.open()

        await harness.runner.runPending()
        let failed = try await harness.store.job(job.id)
        #expect(failed.state == .failed)
        #expect(failed.errorSummary == "The fake engine failed on purpose.")
        #expect(failed.outputs.isEmpty)
        #expect(try runFolders(of: job.id, root: root).isEmpty)

        try await harness.runner.retry(job.id)
        let retried = try await harness.store.job(job.id)
        #expect(retried.state == .done)
        #expect(retried.errorSummary == nil)
        #expect(retried.outputs.count == 1)
        #expect(harness.control.runs == 2)
    }
}

@Test func aJobForAMissingToolFails() async throws {
    try await withJobRoot { root in
        let harness = await Harness(root: root)
        let source = try makeSource("Clip.mov", in: root)
        let job = try await harness.store.create(toolID: "gone.tool", inputs: [JobInputSource(url: source, kind: movieKind)])
        await harness.runner.runPending()
        let failed = try await harness.store.job(job.id)
        #expect(failed.state == .failed)
        #expect(failed.errorSummary?.isEmpty == false)
    }
}

@Test func aJobInterruptedByTheSystemGoesBackToPending() async throws {
    try await withJobRoot { root in
        let harness = await Harness(root: root)
        let job = try await harness.makeJob(root: root)

        let run = Task { await harness.runner.runPending() }
        #expect(await harness.nextEvent() == "started Clip")
        await harness.runner.interrupt()
        await run.value

        let interrupted = try await harness.store.job(job.id)
        #expect(interrupted.state == .pending)
        #expect(interrupted.progress == 0)
        #expect(try runFolders(of: job.id, root: root).isEmpty)

        // The next activation runs it to the end.
        await harness.control.gate.open()
        await harness.runner.runPending()
        #expect(try await harness.store.job(job.id).state == .done)
    }
}

@Test func aJobLeftRunningByATerminatedAppRunsAgain() async throws {
    try await withJobRoot { root in
        let harness = await Harness(root: root)
        let job = try await harness.makeJob(root: root)
        // As if the app was terminated mid-run.
        try await harness.store.update(job.id) {
            $0.state = .running
            $0.progress = 0.4
        }
        _ = try await harness.store.makeRunFolder(for: job.id)

        await harness.control.gate.open()
        await harness.runner.runPending()
        #expect(try await harness.store.job(job.id).state == .done)
        #expect(try runFolders(of: job.id, root: root).isEmpty)
    }
}

@Test func deletingARunningJobStopsItAndRemovesItsFiles() async throws {
    try await withJobRoot { root in
        let harness = await Harness(root: root)
        let job = try await harness.makeJob(root: root)

        let run = Task { await harness.runner.runPending() }
        #expect(await harness.nextEvent() == "started Clip")
        try await harness.runner.delete(job.id)
        await run.value

        await #expect(throws: JobStoreError.notFound(job.id)) {
            _ = try await harness.store.job(job.id)
        }
        #expect(!FileManager.default.fileExists(atPath: root.appending(path: job.id.uuidString).path(percentEncoded: false)))
    }
}

// MARK: - Purge

@Test func finishedJobsArePurgedAfterSevenDays() async throws {
    try await withJobRoot { root in
        let harness = await Harness(root: root)
        let old = try await harness.makeJob("Old.mov", root: root)
        let recent = try await harness.makeJob("Recent.mov", root: root)
        let pending = try await harness.makeJob("Waiting.mov", root: root)
        let finishedAt = harness.clock.now
        try await harness.store.update(old.id) { $0.state = .done; $0.finishedAt = finishedAt }
        try await harness.store.update(recent.id) { $0.state = .failed; $0.finishedAt = finishedAt.addingTimeInterval(2 * 24 * 60 * 60) }

        harness.clock.advance(by: 8 * 24 * 60 * 60)
        #expect(await harness.store.purge() == 1)

        let remaining = Set(await harness.store.listing().jobs.map(\.id))
        #expect(remaining == [recent.id, pending.id])
    }
}

@Test func abandonedStagingFoldersArePurged() async throws {
    try await withJobRoot { root in
        let clock = TestClock()
        let store = FileJobStore(root: root, now: { clock.now })
        let staging = root.appending(path: ".staging", directoryHint: .isDirectory)
        let abandoned = try WorkDirectory.create(in: staging, createdAt: clock.now.addingTimeInterval(-2 * 24 * 60 * 60))
        await store.purge()
        #expect(!FileManager.default.fileExists(atPath: abandoned.url.path(percentEncoded: false)))
    }
}

// MARK: - Damaged files

@Test func aDamagedJobFileIsIsolatedAndReported() async throws {
    try await withJobRoot { root in
        let harness = await Harness(root: root)
        let good = try await harness.makeJob("Good.mov", root: root)
        let bad = try await harness.makeJob("Bad.mov", root: root)
        try Data("{ not json".utf8).write(to: root.appending(path: bad.id.uuidString).appending(path: "job.json"))

        let listing = await harness.store.listing()
        #expect(listing.jobs.map(\.id) == [good.id])
        #expect(listing.unreadable.map(\.id) == [bad.id.uuidString])
        #expect(listing.unreadable.first?.reason.isEmpty == false)
        // Isolated: listed again without being read as a job.
        #expect(await harness.store.listing() == listing)

        // The runner is not stopped by it.
        await harness.control.gate.open()
        await harness.runner.runPending()
        #expect(try await harness.store.job(good.id).state == .done)

        try await harness.store.deleteUnreadable(bad.id.uuidString)
        #expect(await harness.store.listing().unreadable.isEmpty)
    }
}

@Test func aJobFromANewerVersionIsReportedNotGuessed() async throws {
    try await withJobRoot { root in
        let store = FileJobStore(root: root)
        let job = try await store.create(toolID: "fake.heavy", inputs: [JobInputSource(url: try makeSource("Clip.mov", in: root), kind: movieKind)])
        let file = root.appending(path: job.id.uuidString).appending(path: "job.json")
        var object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        object["schemaVersion"] = Job.currentSchemaVersion + 1
        try JSONSerialization.data(withJSONObject: object).write(to: file)

        await #expect(throws: JobStoreError.unsupportedSchema(Job.currentSchemaVersion + 1)) {
            _ = try await store.job(job.id)
        }
        let listing = await store.listing()
        #expect(listing.jobs.isEmpty)
        #expect(listing.unreadable.first?.reason == "This job was made by a newer version of Penknife.")
    }
}

@Test func aFolderWithoutAJobFileIsReported() async throws {
    try await withJobRoot { root in
        let store = FileJobStore(root: root)
        let stray = root.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: stray, withIntermediateDirectories: true)
        #expect(await store.listing().unreadable.map(\.id) == [stray.lastPathComponent])
    }
}

// MARK: - Links and outputs

@Test func jobLinksRoundTrip() throws {
    let id = UUID()
    let url = JobLink.url(for: id)
    #expect(url.absoluteString == "penknife://job/\(id.uuidString)")
    #expect(JobLink.jobID(from: url) == id)
    #expect(JobLink.jobID(from: try #require(URL(string: "PENKNIFE://JOB/\(id.uuidString)"))) == id)
}

@Test(arguments: ["penknife://job/", "penknife://job/not-a-uuid", "https://job/\(UUID().uuidString)", "penknife://tool/\(UUID().uuidString)", "penknife://job/\(UUID().uuidString)/extra"])
func otherLinksAreNotJobLinks(string: String) throws {
    #expect(JobLink.jobID(from: try #require(URL(string: string))) == nil)
}

@Test func textOutputsBecomeFiles() async throws {
    try await withJobRoot { root in
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let files = try JobRunner.outputFiles(from: .text("hello"), in: root)
        #expect(files.map(\.lastPathComponent) == ["Result.txt"])
        #expect(try String(contentsOf: files[0], encoding: .utf8) == "hello")
    }
}

@Test func progressReportsAreClamped() {
    let received = Mutex<[Double]>([])
    let reporter = ProgressReporter { value in received.withLock { $0.append(value) } }
    reporter(-1)
    reporter(0.5)
    reporter(2)
    reporter(.nan)
    #expect(received.withLock { $0 } == [0, 0.5, 1])
}
