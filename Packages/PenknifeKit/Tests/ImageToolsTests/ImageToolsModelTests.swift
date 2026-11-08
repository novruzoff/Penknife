import Foundation
import Testing
import UniformTypeIdentifiers
import PenknifeCore
@testable import ImageTools
@testable import ImageToolsUI

// The Image Tools model follows Photo Privacy's rules: outputs always match
// the current images and options, stale runs never publish, and the
// scratch folder lives exactly as long as the model. The slow run is made
// deterministic with a gate, so no test sleeps.

/// Holds a processor until the test opens it.
private actor Gate {
    private var isOpen = false
    private var hasEntered = false
    private var openWaiters: [CheckedContinuation<Void, Never>] = []
    private var enteredWaiters: [CheckedContinuation<Void, Never>] = []

    func enter() async {
        hasEntered = true
        enteredWaiters.forEach { $0.resume() }
        enteredWaiters = []
        guard !isOpen else { return }
        await withCheckedContinuation { openWaiters.append($0) }
    }

    func waitUntilEntered() async {
        guard !hasEntered else { return }
        await withCheckedContinuation { enteredWaiters.append($0) }
    }

    func open() {
        isOpen = true
        openWaiters.forEach { $0.resume() }
        openWaiters = []
    }
}

/// The options each processor call was given, and what it wrote.
private actor CallLog {
    private(set) var calls: [(options: ImageToolsOptions, output: URL)] = []
    func record(_ options: ImageToolsOptions, _ output: URL) { calls.append((options, output)) }
}

/// A processor that waits on `gate`, then runs the real one.
private func gatedProcessor(_ gate: Gate, log: CallLog) -> ImageToolsModel.Processor {
    { input, options, folder, budget, usedNames in
        await gate.enter()
        let result = try ImageProcessor.process(input, options: options, outputDirectory: folder, pixelBudget: budget, usedNames: &usedNames)
        await log.record(options, result.outputURL)
        return result
    }
}

private func exists(_ url: URL) -> Bool {
    FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
}

@MainActor
private func makeModel(in directory: URL, processor: ImageToolsModel.Processor? = nil) async throws -> ImageToolsModel {
    let inputs = directory.appending(path: "Inputs")
    try FileManager.default.createDirectory(at: inputs, withIntermediateDirectories: true)
    let photo = try ImageFixture.write(.jpeg, in: inputs)
    let model = ImageToolsModel(workParent: directory.appending(path: "Work"), processor: processor)
    await model.importFiles([photo])
    return model
}

@MainActor
@Test func changingAnOptionClearsOutputsImmediately() async throws {
    try await withTemporaryDirectory { directory in
        let model = try await makeModel(in: directory)
        await model.process()
        let copy = try #require(model.outputFiles.first)
        #expect(model.allProcessed)
        #expect(model.totals != nil)

        model.options.format = .png

        #expect(model.outputFiles.isEmpty)
        #expect(!model.allProcessed)
        #expect(model.totals == nil)
        #expect(!exists(copy))

        // The next run uses the new option.
        await model.process()
        #expect(model.items.first?.result?.format == .png)
    }
}

@MainActor
@Test func lateResultsForOldOptionsAreDiscarded() async throws {
    try await withTemporaryDirectory { directory in
        let gate = Gate()
        let log = CallLog()
        let model = try await makeModel(in: directory, processor: gatedProcessor(gate, log: log))

        let oldRun = Task { await model.process() }
        await gate.waitUntilEntered()
        model.options.resize = .percent(50)
        #expect(model.outputFiles.isEmpty)

        await gate.open()
        await oldRun.value
        #expect(model.items.allSatisfy { $0.result == nil })
        let oldCalls = await log.calls
        #expect(oldCalls.map(\.options.resize) == [.none])
        #expect(oldCalls.allSatisfy { !exists($0.output) })

        // A run for the current options publishes.
        await model.process()
        let result = try #require(model.items.first?.result)
        #expect(result.pixelWidth == 200)
        #expect(exists(result.outputURL))
        #expect(!model.isProcessing)
    }
}

@MainActor
@Test func releasingTheModelDeletesItsScratchFolder() async throws {
    try await withTemporaryDirectory { directory in
        var model: ImageToolsModel? = try await makeModel(in: directory)
        await model?.process()
        let work = try #require(model?.workDirectoryURL)
        #expect(exists(work))
        model = nil
        #expect(!exists(work))
    }
}

@MainActor
@Test func oneFailingImageDoesNotBlockTheOthers() async throws {
    try await withTemporaryDirectory { directory in
        let model = try await makeModel(in: directory)
        let corrupt = directory.appending(path: "Broken.jpg")
        try Data(repeating: 3, count: 128).write(to: corrupt)
        await model.importFiles([corrupt])
        await model.process()
        #expect(model.items[0].result != nil)
        #expect(model.items[1].result == nil)
        #expect(model.items[1].errorMessage != nil)
        // The actions need every image converted.
        #expect(!model.allProcessed)
    }
}

// MARK: - Saved options

private func makeStore() throws -> (SettingsStore, UserDefaults, String) {
    let suite = "ImageToolsTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    return (SettingsStore(defaults: defaults), defaults, suite)
}

@Test func optionsKeyKeepsItsName() {
    #expect(ImageToolsSettings.optionsKey.name == "penknife.imageTools.options")
}

@Test func savedOptionsReadBack() throws {
    let (store, defaults, suite) = try makeStore()
    defer { defaults.removePersistentDomain(forName: suite) }
    let options = ImageToolsOptions(format: .heic, resize: .longEdge(1024), compression: .targetSize(bytes: 300_000), removeLocation: false)
    store.set(options, for: ImageToolsSettings.optionsKey)
    #expect(ImageToolsSettings.load(from: store) == options)
}

@Test func missingOrCorruptOptionsFallBackToDefaults() throws {
    let (store, defaults, suite) = try makeStore()
    defer { defaults.removePersistentDomain(forName: suite) }
    #expect(ImageToolsSettings.load(from: store) == ImageToolsOptions())
    defaults.set(Data("not json".utf8), forKey: ImageToolsSettings.optionsKey.name)
    #expect(ImageToolsSettings.load(from: store) == ImageToolsOptions())
}

@Test func outOfRangeSavedOptionsAreClamped() throws {
    let (store, defaults, suite) = try makeStore()
    defer { defaults.removePersistentDomain(forName: suite) }
    store.set(ImageToolsOptions(resize: .percent(400), compression: .quality(-2)), for: ImageToolsSettings.optionsKey)
    let loaded = ImageToolsSettings.load(from: store)
    #expect(loaded.resize == .percent(100))
    #expect(loaded.compression == .quality(0))
}

// MARK: - Previous results while updating

/// Lets the first processor call through and holds later ones until opened.
private actor LaterRunGate {
    private var calls = 0
    private var isOpen = false
    private var heldWaiters: [CheckedContinuation<Void, Never>] = []
    private var enteredWaiters: [CheckedContinuation<Void, Never>] = []

    func enter() async {
        calls += 1
        guard calls > 1 else { return }
        enteredWaiters.forEach { $0.resume() }
        enteredWaiters = []
        guard !isOpen else { return }
        await withCheckedContinuation { heldWaiters.append($0) }
    }

    /// Returns once a later call is being held.
    func waitUntilHeld() async {
        guard calls < 2 else { return }
        await withCheckedContinuation { enteredWaiters.append($0) }
    }

    func open() {
        isOpen = true
        heldWaiters.forEach { $0.resume() }
        heldWaiters = []
    }
}

/// After an option change, each row and the Total row keep the previous
/// numbers, marked as updating, until the new run publishes; nothing stale
/// can be shared or saved meanwhile.
@MainActor
@Test func previousResultsAndTotalsStayUntilTheNewRunPublishes() async throws {
    try await withTemporaryDirectory { directory in
        let gate = LaterRunGate()
        let model = try await makeModel(in: directory) { input, options, folder, budget, usedNames in
            await gate.enter()
            return try ImageProcessor.process(input, options: options, outputDirectory: folder, pixelBudget: budget, usedNames: &usedNames)
        }
        await model.process()
        let first = try #require(model.items.first?.result)
        let firstTotals = try #require(model.totals)
        #expect(model.shownTotals?.isUpdating == false)
        #expect(model.items.first?.isUpdating == false)

        model.options.format = .png

        // Shown dimmed: the previous copy's numbers and totals.
        let item = try #require(model.items.first)
        #expect(item.result == nil)
        #expect(item.previousResult?.outputURL == first.outputURL)
        #expect(item.shownResult?.format == first.format)
        #expect(item.isUpdating)
        let stale = try #require(model.shownTotals)
        #expect(stale.isUpdating)
        #expect(stale.original == firstTotals.original)
        #expect(stale.output == firstTotals.output)
        // Never shared or saved: the actions read only current copies.
        #expect(model.totals == nil)
        #expect(model.outputFiles.isEmpty)
        #expect(!model.allProcessed)

        // Still shown while the new run converts.
        let run = Task { await model.process() }
        await gate.waitUntilHeld()
        #expect(model.items.first?.isUpdating == true)
        #expect(model.shownTotals?.isUpdating == true)

        await gate.open()
        await run.value

        // The new copy replaces the previous one.
        let updated = try #require(model.items.first)
        #expect(updated.result?.format == .png)
        #expect(updated.previousResult == nil)
        #expect(!updated.isUpdating)
        #expect(model.shownTotals?.isUpdating == false)
        #expect(model.shownTotals?.output == model.totals?.output)
        model.tearDown()
    }
}

@MainActor
@Test func aFailedImageShowsItsErrorNotThePreviousCopy() async throws {
    try await withTemporaryDirectory { directory in
        let model = try await makeModel(in: directory)
        await model.process()
        #expect(model.items.first?.result != nil)

        // The source disappears, so the next run fails for it.
        try FileManager.default.removeItem(at: try #require(model.items.first?.file))
        model.options.format = .png
        #expect(model.items.first?.isUpdating == true)
        await model.process()

        let item = try #require(model.items.first)
        #expect(item.errorMessage != nil)
        #expect(item.shownResult == nil)
        #expect(model.shownTotals == nil)
        model.tearDown()
    }
}
