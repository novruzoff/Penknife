import Foundation
import Synchronization
import Testing
import PenknifeCore
@testable import ImageTools
@testable import ImageToolsUI

// Runs never overlap, only the newest options run, and a quality drag
// converts once. Every wait is on a gate or on a clock the test advances,
// so no test sleeps.

// MARK: - Test doubles

/// A clock that only moves when the test advances it.
private final class ManualClock: Clock, Sendable {
    struct Instant: InstantProtocol {
        var offset: Duration
        func advanced(by duration: Duration) -> Instant { Instant(offset: offset + duration) }
        func duration(to other: Instant) -> Duration { other.offset - offset }
        static func < (lhs: Instant, rhs: Instant) -> Bool { lhs.offset < rhs.offset }
    }

    private struct Sleeper {
        let deadline: Instant
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct State {
        var now = Instant(offset: .zero)
        var sleepers: [UUID: Sleeper] = [:]
        var countWaiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []
    }

    private let state = Mutex(State())

    var now: Instant { state.withLock { $0.now } }
    var minimumResolution: Duration { .zero }

    /// How many sleeps are waiting for their deadline.
    var sleeperCount: Int { state.withLock { $0.sleepers.count } }

    func sleep(until deadline: Instant, tolerance: Duration?) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                enum Outcome { case wait, resume, cancel }
                let (outcome, ready) = state.withLock { state -> (Outcome, [CheckedContinuation<Void, Never>]) in
                    // Checked under the lock, so a cancel that came first is seen.
                    if Task.isCancelled { return (.cancel, []) }
                    if deadline <= state.now { return (.resume, []) }
                    state.sleepers[id] = Sleeper(deadline: deadline, continuation: continuation)
                    return (.wait, Self.takeReady(&state))
                }
                ready.forEach { $0.resume() }
                switch outcome {
                case .wait: break
                case .resume: continuation.resume()
                case .cancel: continuation.resume(throwing: CancellationError())
                }
            }
        } onCancel: {
            let sleeper = state.withLock { $0.sleepers.removeValue(forKey: id) }
            sleeper?.continuation.resume(throwing: CancellationError())
        }
    }

    /// Moves time forward and wakes every sleep whose deadline has passed.
    func advance(by duration: Duration) {
        let due = state.withLock { state -> [CheckedContinuation<Void, any Error>] in
            state.now = state.now.advanced(by: duration)
            let due = state.sleepers.filter { $0.value.deadline <= state.now }
            due.keys.forEach { state.sleepers[$0] = nil }
            return due.values.map(\.continuation)
        }
        due.forEach { $0.resume() }
    }

    /// Returns once `count` sleeps are waiting.
    func waitUntilSleeping(_ count: Int = 1) async {
        await withCheckedContinuation { continuation in
            let ready = state.withLock { state -> [CheckedContinuation<Void, Never>] in
                state.countWaiters.append((count, continuation))
                return Self.takeReady(&state)
            }
            ready.forEach { $0.resume() }
        }
    }

    private static func takeReady(_ state: inout State) -> [CheckedContinuation<Void, Never>] {
        let count = state.sleepers.count
        let ready = state.countWaiters.filter { $0.count <= count }.map(\.continuation)
        state.countWaiters.removeAll { $0.count <= count }
        return ready
    }
}

/// Watches the processor: which options each call got, how many calls
/// run at once, how each ended, and holds calls at a gate until opened.
private actor RunProbe {
    enum Outcome: Equatable { case finished, cancelled, failed }

    private(set) var started: [ImageToolsOptions] = []
    private(set) var outcomes: [Outcome] = []
    private(set) var maxInFlight = 0
    private var inFlight = 0
    private var isOpen: Bool
    private var gateWaiters: [CheckedContinuation<Void, Never>] = []
    private var startWaiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    init(open: Bool) { isOpen = open }

    func enter(_ options: ImageToolsOptions) async {
        started.append(options)
        inFlight += 1
        maxInFlight = max(maxInFlight, inFlight)
        let ready = startWaiters.filter { $0.count <= started.count }
        startWaiters.removeAll { $0.count <= started.count }
        ready.forEach { $0.continuation.resume() }
        guard !isOpen else { return }
        await withCheckedContinuation { gateWaiters.append($0) }
    }

    func leave(_ outcome: Outcome) {
        inFlight -= 1
        outcomes.append(outcome)
    }

    func open() {
        isOpen = true
        gateWaiters.forEach { $0.resume() }
        gateWaiters = []
    }

    /// Returns once `count` calls have started.
    func waitForStarts(_ count: Int) async {
        guard started.count < count else { return }
        await withCheckedContinuation { startWaiters.append((count, $0)) }
    }
}

/// The real processor, behind the probe.
private func probedProcessor(_ probe: RunProbe) -> ImageToolsModel.Processor {
    { input, options, folder, budget, usedNames in
        await probe.enter(options)
        do {
            let result = try ImageProcessor.process(input, options: options, outputDirectory: folder, pixelBudget: budget, usedNames: &usedNames)
            await probe.leave(.finished)
            return result
        } catch is CancellationError {
            await probe.leave(.cancelled)
            throw CancellationError()
        } catch {
            await probe.leave(.failed)
            throw error
        }
    }
}

/// Calls ``ImageToolsModel/process()`` the way `.task(id: model.runKey)`
/// does: when the key changes, the previous call is cancelled and a new
/// one starts.
@MainActor
private final class TaskIDDriver {
    let model: ImageToolsModel
    private(set) var task: Task<Void, Never>?
    private var key: ImageToolsModel.RunKey?

    init(_ model: ImageToolsModel) { self.model = model }

    func update() {
        guard model.runKey != key else { return }
        key = model.runKey
        task?.cancel()
        let model = model
        task = Task { await model.process() }
    }

    func settle() async { await task?.value }
}

/// The first file a processor wrote.
private final class FirstOutput: Sendable {
    private let state = Mutex<URL?>(nil)
    var url: URL? { state.withLock { $0 } }
    func record(_ url: URL) { state.withLock { $0 = $0 ?? url } }
}

/// The quality the slider sets at `step` twentieths.
private func quality(_ step: Int) -> ImageToolsOptions.Compression { .quality(Double(step) / 20) }

@MainActor
private func makeModel(in directory: URL, probe: RunProbe, clock: ManualClock) throws -> ImageToolsModel {
    let photo = try ImageFixture.write(.jpeg, in: directory)
    return ImageToolsModel(
        files: [photo],
        options: ImageToolsOptions(compression: quality(16)),
        workParent: directory.appending(path: "Work"),
        processor: probedProcessor(probe),
        clock: clock
    )
}

private func exists(_ url: URL) -> Bool {
    FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
}

// MARK: - One run at a time

/// A fast drag sends 10 quality steps while the first run is still going.
@MainActor
@Test func rapidQualityChangesRunOneAtATimeAndOnlyTheLast() async throws {
    try await withTemporaryDirectory { directory in
        let probe = RunProbe(open: false)
        let clock = ManualClock()
        let model = try makeModel(in: directory, probe: probe, clock: clock)
        let driver = TaskIDDriver(model)

        driver.update()
        await probe.waitForStarts(1)

        // 75% down to 30%, 40 ms apart.
        for step in stride(from: 15, through: 6, by: -1) {
            model.options.compression = quality(step)
            driver.update()
            await clock.waitUntilSleeping()
            clock.advance(by: .milliseconds(40))
        }
        clock.advance(by: ImageToolsModel.qualityDebounce)
        await probe.open()
        await driver.settle()

        #expect(await probe.maxInFlight == 1)
        let started = await probe.started
        #expect(started.count <= 2)
        #expect(started.last?.compression == quality(6))
        #expect(await probe.outcomes == [.cancelled, .finished])
        let result = try #require(model.items.first?.result)
        #expect(result.quality == 0.3)
        #expect(exists(result.outputURL))
        #expect(!model.isProcessing)
        model.tearDown()
    }
}

/// A change while a run is converting: that run stops at a checkpoint,
/// then exactly one run with the newest options starts.
@MainActor
@Test func aChangeMidRunStartsOneRunWithTheNewestOptions() async throws {
    try await withTemporaryDirectory { directory in
        let probe = RunProbe(open: false)
        let clock = ManualClock()
        let model = try makeModel(in: directory, probe: probe, clock: clock)
        let driver = TaskIDDriver(model)

        driver.update()
        await probe.waitForStarts(1)
        model.options.format = .png
        driver.update()
        model.options.resize = .percent(50)
        driver.update()

        await probe.open()
        await driver.settle()

        #expect(await probe.maxInFlight == 1)
        let started = await probe.started
        #expect(started.map(\.format) == [.original, .png])
        #expect(started.last?.resize == .percent(50))
        #expect(await probe.outcomes == [.cancelled, .finished])
        let result = try #require(model.items.first?.result)
        #expect(result.format == .png)
        #expect(result.pixelWidth == 200)
        // Only the published run's folder is left.
        let outputs = try FileManager.default.contentsOfDirectory(at: result.outputURL.deletingLastPathComponent().deletingLastPathComponent(), includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("Output-") }
        #expect(outputs.count == 1)
        model.tearDown()
    }
}

// MARK: - Waiting for the slider to settle

@MainActor
@Test func qualityChangesStartOneRunAfterTheLastSettles() async throws {
    try await withTemporaryDirectory { directory in
        let probe = RunProbe(open: true)
        let clock = ManualClock()
        let model = try makeModel(in: directory, probe: probe, clock: clock)
        let driver = TaskIDDriver(model)
        driver.update()
        await driver.settle()
        #expect(await probe.started.count == 1)

        for step in [15, 14, 13, 12] {
            model.options.compression = quality(step)
            driver.update()
            await clock.waitUntilSleeping()
            clock.advance(by: .milliseconds(40))
        }
        // 40 ms have passed since the last change: 259 more is not enough.
        clock.advance(by: .milliseconds(259))
        #expect(clock.sleeperCount == 1)
        #expect(await probe.started.count == 1)
        #expect(model.items.first?.result == nil)

        clock.advance(by: .milliseconds(1))
        await driver.settle()
        let started = await probe.started
        #expect(started.count == 2)
        #expect(started.last?.compression == quality(12))
        #expect(model.items.first?.result?.quality == 0.6)
        model.tearDown()
    }
}

@MainActor
@Test func endingTheDragStartsTheRunAtOnce() async throws {
    try await withTemporaryDirectory { directory in
        let probe = RunProbe(open: true)
        let clock = ManualClock()
        let model = try makeModel(in: directory, probe: probe, clock: clock)
        let driver = TaskIDDriver(model)
        driver.update()
        await driver.settle()

        // The drag ends while the run waits.
        model.qualityEditingChanged(true)
        model.options.compression = quality(14)
        driver.update()
        await clock.waitUntilSleeping()
        model.qualityEditingChanged(false)
        await driver.settle()
        #expect(model.items.first?.result?.quality == 0.7)

        // The drag ends before the run is asked for.
        model.qualityEditingChanged(true)
        model.options.compression = quality(13)
        model.qualityEditingChanged(false)
        driver.update()
        await driver.settle()
        #expect(model.items.first?.result?.quality == 0.65)

        #expect(clock.now.offset == .zero)
        #expect(await probe.started.count == 3)
        model.tearDown()
    }
}

@MainActor
@Test func otherChangesStartTheRunAtOnce() async throws {
    try await withTemporaryDirectory { directory in
        let probe = RunProbe(open: true)
        let clock = ManualClock()
        let model = try makeModel(in: directory, probe: probe, clock: clock)
        let driver = TaskIDDriver(model)
        driver.update()
        await driver.settle()

        model.options.format = .heic
        driver.update()
        await driver.settle()
        #expect(model.items.first?.result?.format == .heic)

        // A format change also ends a quality change's wait.
        model.options.compression = quality(10)
        driver.update()
        await clock.waitUntilSleeping()
        model.options.format = .jpeg
        driver.update()
        await driver.settle()
        let result = try #require(model.items.first?.result)
        #expect(result.format == .jpeg)
        #expect(result.quality == 0.5)

        // So does adding a photo.
        model.options.compression = quality(9)
        driver.update()
        await clock.waitUntilSleeping()
        await model.importFiles([try ImageFixture.write(.png, named: "Second", in: directory)])
        driver.update()
        await driver.settle()
        #expect(model.allProcessed)
        #expect(model.items.count == 2)

        #expect(clock.now.offset == .zero)
        model.tearDown()
    }
}

// MARK: - Cancellation

/// A run cancelled after writing part of its output deletes it and
/// publishes nothing.
@MainActor
@Test func aCancelledRunDeletesItsPartialOutput() async throws {
    try await withTemporaryDirectory { directory in
        let gate = RunProbe(open: false)
        let written = FirstOutput()
        let photo = try ImageFixture.write(.jpeg, in: directory)
        let model = ImageToolsModel(
            files: [photo, photo],
            workParent: directory.appending(path: "Work"),
            processor: { input, options, folder, budget, usedNames in
                // The first image finishes; the second stops at a checkpoint.
                let result = try ImageProcessor.process(input, options: options, outputDirectory: folder, pixelBudget: budget, usedNames: &usedNames)
                written.record(result.outputURL)
                await gate.enter(options)
                try Task.checkCancellation()
                return result
            }
        )
        let driver = TaskIDDriver(model)
        driver.update()
        await gate.waitForStarts(1)
        let partial = try #require(written.url)
        #expect(exists(partial))

        driver.task?.cancel()
        await gate.open()
        await driver.settle()

        #expect(!exists(partial))
        #expect(!exists(partial.deletingLastPathComponent()))
        #expect(model.items.allSatisfy { $0.result == nil })
        #expect(!model.isProcessing)
        model.tearDown()
    }
}

/// The processor itself stops when its task is cancelled and leaves
/// nothing in the output folder.
@Test func cancelledProcessingLeavesNothingBehind() async throws {
    try await withTemporaryDirectory { directory in
        let photo = try ImageFixture.write(.jpeg, in: directory)
        for options in [ImageToolsOptions(), ImageToolsOptions(compression: .targetSize(bytes: 2_000))] {
            let output = directory.appending(path: "Output-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            let task = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                var usedNames: Set<String> = []
                return try ImageProcessor.process(photo, options: options, outputDirectory: output, usedNames: &usedNames)
            }
            await #expect(throws: CancellationError.self) { try await task.value }
            #expect(try FileManager.default.contentsOfDirectory(atPath: output.path(percentEncoded: false)).isEmpty)
        }
    }
}
