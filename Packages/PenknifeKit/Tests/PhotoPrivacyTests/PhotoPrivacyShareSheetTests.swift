import Foundation
import Synchronization
import Testing
@testable import PhotoPrivacy
@testable import PhotoMetadata

// In the share sheet a photo that has to be encoded again is cleaned only
// up to a pixel limit, decided before anything is decoded; larger ones are
// marked for the app, never reduced. Runs never overlap, and only the
// newest request runs.

// MARK: - The stripper's limit

@Test func aReencodeOverTheLimitIsRefusedBeforeDecoding() async throws {
    try await withTemporaryDirectory { directory in
        // PNG cannot be cleaned losslessly, so Remove All re-encodes it.
        let input = try Fixture.write(.png, named: "Large", in: directory)
        let output = directory.appending(path: "Out", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

        #expect(throws: PhotoPrivacyError.needsAppToClean(name: "Large.png")) {
            try PhotoMetadataStripper.strip(input, mode: .allMetadata, outputDirectory: output, maxReencodePixels: 1000)
        }
        // Nothing is left behind, not even the staging folder.
        #expect(try FileManager.default.contentsOfDirectory(atPath: output.path(percentEncoded: false)).isEmpty)

        // The same photo within the limit is re-encoded as before.
        let result = try PhotoMetadataStripper.strip(input, mode: .allMetadata, outputDirectory: output, maxReencodePixels: 48 * 32)
        #expect(result.wasReencoded)
    }
}

@Test func aLosslessCopyIgnoresTheLimit() async throws {
    try await withTemporaryDirectory { directory in
        // JPEG is cleaned without decoding, so the limit never applies.
        let input = try Fixture.write(.jpeg, in: directory)
        let result = try PhotoMetadataStripper.strip(input, mode: .allMetadata, outputDirectory: directory, maxReencodePixels: 1)
        #expect(!result.wasReencoded)
    }
}

@Test func theShareSheetLimitIsFourMegapixels() {
    #expect(PhotoMetadataStripper.shareExtensionReencodePixelLimit == 4_000_000)
}

// MARK: - The model

@MainActor
@Test func photosOverTheLimitAreMarkedForTheApp() async throws {
    try await withTemporaryDirectory { directory in
        let png = try Fixture.write(.png, named: "Needs", in: directory)
        let jpeg = try Fixture.write(.jpeg, named: "Fits", in: directory)
        let model = PhotoPrivacyModel(files: [png, jpeg], workParent: directory.appending(path: "Work"), reencodePixelLimit: 1000)
        model.mode = .allMetadata
        await model.clean()

        #expect(model.needsApp)
        #expect(model.items[0].needsApp)
        #expect(model.items[0].result == nil)
        #expect(model.items[0].errorMessage == PhotoPrivacyError.needsAppToClean(name: "Needs.png").errorDescription)
        #expect(!model.items[1].needsApp)
        #expect(model.items[1].result != nil)
        #expect(!model.allCleaned)

        // A change discards the mark with the results.
        model.mode = .locationOnly
        #expect(!model.needsApp)
        model.tearDown()
    }
}

@MainActor
@Test func theAppHasNoLimit() async throws {
    try await withTemporaryDirectory { directory in
        let png = try Fixture.write(.png, in: directory)
        let model = PhotoPrivacyModel(files: [png], workParent: directory.appending(path: "Work"))
        model.mode = .allMetadata
        await model.clean()
        #expect(!model.needsApp)
        #expect(model.allCleaned)
        model.tearDown()
    }
}

// MARK: - One run at a time

/// Holds stripper calls until opened, and counts how many run at once.
private final class StripProbe: Sendable {
    private struct State {
        var modes: [StripMode] = []
        var inFlight = 0
        var maxInFlight = 0
        var isOpen = false
        var gate: [CheckedContinuation<Void, Never>] = []
        var startWaiters: [(Int, CheckedContinuation<Void, Never>)] = []
    }

    private let state = Mutex(State())

    var modes: [StripMode] { state.withLock { $0.modes } }
    var maxInFlight: Int { state.withLock { $0.maxInFlight } }

    func enter(_ mode: StripMode) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let (open, ready) = state.withLock { state -> (Bool, [CheckedContinuation<Void, Never>]) in
                state.modes.append(mode)
                state.inFlight += 1
                state.maxInFlight = max(state.maxInFlight, state.inFlight)
                let ready = state.startWaiters.filter { $0.0 <= state.modes.count }.map(\.1)
                state.startWaiters.removeAll { $0.0 <= state.modes.count }
                if !state.isOpen { state.gate.append(continuation) }
                return (state.isOpen, ready)
            }
            ready.forEach { $0.resume() }
            if open { continuation.resume() }
        }
    }

    func leave() {
        state.withLock { $0.inFlight -= 1 }
    }

    func open() {
        let waiting = state.withLock { state -> [CheckedContinuation<Void, Never>] in
            state.isOpen = true
            defer { state.gate = [] }
            return state.gate
        }
        waiting.forEach { $0.resume() }
    }

    /// Returns once `count` calls have started.
    func waitForStarts(_ count: Int) async {
        await withCheckedContinuation { continuation in
            let ready = state.withLock { state -> Bool in
                if state.modes.count >= count { return true }
                state.startWaiters.append((count, continuation))
                return false
            }
            if ready { continuation.resume() }
        }
    }
}

@MainActor
@Test func runsNeverOverlapAndOnlyTheNewestModeRuns() async throws {
    try await withTemporaryDirectory { directory in
        let photo = try Fixture.write(.jpeg, in: directory)
        let probe = StripProbe()
        let model = PhotoPrivacyModel(files: [photo], workParent: directory.appending(path: "Work")) { input, mode, folder in
            await probe.enter(mode)
            defer { probe.leave() }
            let output = folder.appending(path: "\(mode.rawValue).txt")
            try Data(mode.rawValue.utf8).write(to: output)
            let summary = ImageMetadataSummary(categories: [])
            return StripResult(outputURL: output, removed: [], wasReencoded: false, before: summary, after: summary)
        }
        model.mode = .locationOnly

        // The first run is held inside the stripper.
        let first = Task { await model.clean() }
        await probe.waitForStarts(1)

        // Two more changes while it runs, each with its own request, as
        // `.task(id:)` makes them.
        model.mode = .allMetadata
        let second = Task { await model.clean() }
        model.mode = .locationOnly
        model.mode = .allMetadata
        let third = Task { await model.clean() }
        await Task.yield()

        probe.open()
        _ = await (first.value, second.value, third.value)

        #expect(probe.maxInFlight == 1)
        // The first run, then only the newest request; the second request
        // was overtaken while it waited.
        #expect(probe.modes == [.locationOnly, .allMetadata])
        #expect(model.allCleaned)
        #expect(model.cleanedFiles.map(\.lastPathComponent) == ["allMetadata.txt"])
        model.tearDown()
    }
}

// MARK: - Wording

@Test func theNeedsAppMessageComesFromItsCatalog() throws {
    let catalog = try ModuleCatalog.english("Sources/PhotoMetadata/Localizable.xcstrings")
    let message = PhotoPrivacyError.needsAppToClean(name: "IMG_0001.HEIC").errorDescription
    #expect(message == (try ModuleCatalog.format(catalog, "\"%@\" has to be encoded again to remove all metadata, which needs more memory than the share sheet has. Finish in Penknife to clean it at full size.", "IMG_0001.HEIC")))
}
