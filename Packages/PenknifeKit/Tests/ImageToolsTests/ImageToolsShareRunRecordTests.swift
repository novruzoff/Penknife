import Foundation
import PenknifeCore
import Testing
@testable import ImageTools
@testable import ImageToolsUI

// Options that end the share extension must not end it on every open: a
// run marks itself in the App Group while it converts, and the share
// screen saves options only after a run with them succeeded.

/// A store of its own, so nothing touches real settings.
private func withStore<T>(_ body: (SettingsStore) async throws -> T) async throws -> T {
    let suite = "ImageToolsRunRecordTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    return try await body(SettingsStore(defaults: defaults))
}

@Test func aRunThatNeverEndsIsFoundNextTime() async throws {
    try await withStore { store in
        let record = ImageToolsShareRunRecord(store: store)
        #expect(record.interruptedRun == nil)

        let png = ImageToolsOptions(format: .png)
        record.runStarted(png)
        // The extension ends here; the next open reads the same store.
        #expect(ImageToolsShareRunRecord(store: store).interruptedRun == png)
        // Nothing was saved for the app.
        #expect(ImageToolsSettings.load(from: store) == ImageToolsOptions())

        ImageToolsShareRunRecord(store: store).clearInterruptedRun()
        #expect(record.interruptedRun == nil)
    }
}

@Test func optionsAreSavedOnlyAfterASuccessfulRun() async throws {
    try await withStore { store in
        let record = ImageToolsShareRunRecord(store: store)
        let heic = ImageToolsOptions(format: .heic)
        record.runStarted(heic)
        record.runEnded(heic, succeeded: false)
        #expect(record.interruptedRun == nil)
        #expect(ImageToolsSettings.load(from: store) == ImageToolsOptions())

        record.runStarted(heic)
        record.runEnded(heic, succeeded: true)
        #expect(record.interruptedRun == nil)
        #expect(ImageToolsSettings.load(from: store) == heic)
    }
}

/// The model tells the screen when a run starts and how it ended, as the
/// share screen wires it to the record.
@MainActor
@Test func theModelReportsEachRun() async throws {
    try await withStore { store in
        try await withTemporaryDirectory { directory in
            let photo = try ImageFixture.write(.jpeg, named: "Photo", width: 16, height: 16, in: directory)
            let missing = directory.appending(path: "Missing.jpg")
            let record = ImageToolsShareRunRecord(store: store)
            var events: [String] = []

            let model = ImageToolsModel(files: [photo], workParent: directory.appending(path: "Work"), pixelBudget: ImageProcessor.shareExtensionPixelBudget)
            model.onRunStart = { options in
                events.append("start")
                record.runStarted(options)
                // While converting, the mark is in the store.
                #expect(record.interruptedRun == options)
            }
            model.onRunEnd = { options, succeeded in
                events.append(succeeded ? "succeeded" : "failed")
                record.runEnded(options, succeeded: succeeded)
            }

            model.options.format = .png
            await model.process()
            #expect(events == ["start", "succeeded"])
            #expect(record.interruptedRun == nil)
            #expect(ImageToolsSettings.load(from: store).format == .png)
            model.tearDown()

            // A run where an image fails does not save its options.
            let failing = ImageToolsModel(files: [missing], workParent: directory.appending(path: "Work2"), pixelBudget: ImageProcessor.shareExtensionPixelBudget)
            failing.onRunStart = { record.runStarted($0) }
            failing.onRunEnd = { record.runEnded($0, succeeded: $1) }
            failing.options.format = .heic
            await failing.process()
            #expect(record.interruptedRun == nil)
            #expect(ImageToolsSettings.load(from: store).format == .png)
            failing.tearDown()
        }
    }
}
