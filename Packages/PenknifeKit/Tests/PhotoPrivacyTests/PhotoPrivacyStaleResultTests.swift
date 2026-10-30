import Foundation
import Testing
@testable import PhotoPrivacy
@testable import PhotoMetadata

// Cleaned copies must always match the current photos and mode: a change
// discards them at once, and a run that started before the change never
// publishes. The slow run is made deterministic with a gate the stripper
// waits on, so no test sleeps.

/// Holds a stripper until the test opens it, and tells the test when the
/// stripper has been entered.
private actor Gate {
    private var isOpen = false
    private var hasEntered = false
    private var openWaiters: [CheckedContinuation<Void, Never>] = []
    private var enteredWaiters: [CheckedContinuation<Void, Never>] = []

    /// Called by the stripper: records the entry, then waits until open.
    func enter() async {
        hasEntered = true
        enteredWaiters.forEach { $0.resume() }
        enteredWaiters = []
        guard !isOpen else { return }
        await withCheckedContinuation { openWaiters.append($0) }
    }

    /// Returns once the stripper has been entered.
    func waitUntilEntered() async {
        guard !hasEntered else { return }
        await withCheckedContinuation { enteredWaiters.append($0) }
    }

    /// Lets every waiting and future stripper call continue.
    func open() {
        isOpen = true
        openWaiters.forEach { $0.resume() }
        openWaiters = []
    }
}

/// What the fake stripper was asked to do.
private actor StripLog {
    private(set) var calls: [(mode: StripMode, output: URL)] = []
    func record(_ mode: StripMode, _ output: URL) { calls.append((mode, output)) }
}

/// A stripper that waits on `gate`, then writes a small placeholder file
/// named after the mode, so tests can tell runs apart and check cleanup.
private func gatedStripper(_ gate: Gate, log: StripLog) -> PhotoPrivacyModel.Stripper {
    { input, mode, folder in
        await gate.enter()
        let output = folder.appending(path: "\(input.deletingPathExtension().lastPathComponent)-\(mode.rawValue).txt")
        try Data(mode.rawValue.utf8).write(to: output)
        await log.record(mode, output)
        let summary = ImageMetadataSummary(categories: [])
        return StripResult(outputURL: output, removed: [], wasReencoded: false, before: summary, after: summary)
    }
}

private func exists(_ url: URL) -> Bool {
    FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
}

/// A model with one real JPEG imported, so reading its metadata works.
@MainActor
private func makeModel(in directory: URL, stripper: PhotoPrivacyModel.Stripper? = nil) async throws -> PhotoPrivacyModel {
    let inputs = directory.appending(path: "Inputs")
    try FileManager.default.createDirectory(at: inputs, withIntermediateDirectories: true)
    let photo = try Fixture.write(.jpeg, named: "Photo", in: inputs)
    let model = PhotoPrivacyModel(workParent: directory.appending(path: "Work"), stripper: stripper)
    await model.importFiles([photo])
    return model
}

@MainActor
@Test func switchingModeClearsOutputsImmediately() async throws {
    try await withTemporaryDirectory { directory in
        let model = try await makeModel(in: directory)
        await model.clean()
        let copy = try #require(model.cleanedFiles.first)
        #expect(model.allCleaned)

        model.mode = model.mode == .allMetadata ? .locationOnly : .allMetadata

        // Nothing is shareable or saveable until the new run finishes, and
        // the old copy is gone from disk.
        #expect(model.cleanedFiles.isEmpty)
        #expect(!model.allCleaned)
        #expect(model.items.allSatisfy { $0.result == nil })
        #expect(!exists(copy))
    }
}

@MainActor
@Test func changingPhotosClearsOutputsImmediately() async throws {
    try await withTemporaryDirectory { directory in
        let model = try await makeModel(in: directory)
        await model.clean()
        let copy = try #require(model.cleanedFiles.first)

        let more = try Fixture.write(.png, named: "Second", in: directory.appending(path: "Inputs"))
        await model.importFiles([more])

        #expect(model.cleanedFiles.isEmpty)
        #expect(!model.allCleaned)
        #expect(!exists(copy))
    }
}

/// The old run is not cancelled here, as if its results arrived late: the
/// generation check alone must keep them out.
@MainActor
@Test func lateResultsFromOldModeAreDiscarded() async throws {
    try await withTemporaryDirectory { directory in
        let gate = Gate()
        let log = StripLog()
        let model = try await makeModel(in: directory, stripper: gatedStripper(gate, log: log))
        let oldMode = model.mode
        let newMode: StripMode = oldMode == .allMetadata ? .locationOnly : .allMetadata

        // Start a run and hold it inside the stripper.
        let oldRun = Task { await model.clean() }
        await gate.waitUntilEntered()

        model.mode = newMode
        #expect(model.cleanedFiles.isEmpty)

        // The old run now finishes, after the mode changed.
        await gate.open()
        await oldRun.value

        #expect(model.items.allSatisfy { $0.result == nil })
        #expect(model.cleanedFiles.isEmpty)
        let oldCalls = await log.calls
        #expect(oldCalls.map(\.mode) == [oldMode])
        // What it wrote was deleted.
        #expect(oldCalls.allSatisfy { !exists($0.output) })

        // A run for the current mode publishes.
        await model.clean()
        let calls = await log.calls
        #expect(calls.last?.mode == newMode)
        let published = try #require(model.cleanedFiles.first)
        #expect(published == calls.last?.output)
        #expect(published.lastPathComponent.contains(newMode.rawValue))
        #expect(exists(published))
        #expect(model.allCleaned)
        #expect(!model.isCleaning)
    }
}

/// A cancelled run, as when the screen's cleaning task restarts for new
/// inputs, publishes nothing and deletes its output.
@MainActor
@Test func cancelledRunDoesNotPublish() async throws {
    try await withTemporaryDirectory { directory in
        let gate = Gate()
        let log = StripLog()
        let model = try await makeModel(in: directory, stripper: gatedStripper(gate, log: log))

        let run = Task { await model.clean() }
        await gate.waitUntilEntered()
        run.cancel()
        await gate.open()
        await run.value

        #expect(model.cleanedFiles.isEmpty)
        let calls = await log.calls
        #expect(calls.allSatisfy { !exists($0.output) })
    }
}

/// Removing the last photo while a run is in progress leaves nothing in
/// progress and nothing published.
@MainActor
@Test func removingPhotoDuringRunDiscardsIt() async throws {
    try await withTemporaryDirectory { directory in
        let gate = Gate()
        let log = StripLog()
        let model = try await makeModel(in: directory, stripper: gatedStripper(gate, log: log))

        let run = Task { await model.clean() }
        await gate.waitUntilEntered()
        #expect(model.isCleaning)
        let item = try #require(model.items.first)
        model.remove(item)
        #expect(!model.isCleaning)

        await gate.open()
        await run.value
        #expect(model.items.isEmpty)
        #expect(!model.isCleaning)
        let calls = await log.calls
        #expect(calls.allSatisfy { !exists($0.output) })
    }
}
