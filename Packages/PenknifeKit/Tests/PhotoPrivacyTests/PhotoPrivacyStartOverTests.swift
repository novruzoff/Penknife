import Foundation
import Photos
import Testing
@testable import PenknifeUI
@testable import PhotoMetadata
@testable import PhotoPrivacy

// Start Over and the saving state the Photo Privacy model keeps.

/// A photo library that saves every file except those in `failingFiles`,
/// or refuses access, with no permission prompt and no real library.
@MainActor
private final class FakeLibrary: PhotoLibraryWriting {
    var status: PHAuthorizationStatus
    var failingFiles: Set<URL> = []

    init(status: PHAuthorizationStatus = .authorized) {
        self.status = status
    }

    func authorizationStatus() -> PHAuthorizationStatus { status }

    func requestAuthorization() async -> PHAuthorizationStatus { status }

    func addPhoto(at url: URL) async throws {
        if failingFiles.contains(url) { throw CocoaError(.fileWriteUnknown) }
    }
}

/// A model with `count` real JPEGs imported and cleaned, saving through
/// `library`.
@MainActor
private func cleanedModel(in directory: URL, count: Int = 1, library: FakeLibrary) async throws -> PhotoPrivacyModel {
    let inputs = directory.appending(path: "Inputs")
    try FileManager.default.createDirectory(at: inputs, withIntermediateDirectories: true)
    let photos = try (1...count).map { try Fixture.write(.jpeg, named: "Photo \($0)", in: inputs) }
    let model = PhotoPrivacyModel(workParent: directory.appending(path: "Work"), saver: PhotoLibrarySaver(library: library))
    await model.importFiles(photos)
    await model.clean()
    try #require(model.cleanedFiles.count == count)
    return model
}

@MainActor
@Test func startOverClearsCopiesMessagesAndSavingStateAndKeepsTheMode() async throws {
    try await withTemporaryDirectory { directory in
        let library = FakeLibrary()
        let model = try await cleanedModel(in: directory, library: library)
        // A mode other than the one the model started with, to check it stays.
        let mode: StripMode = model.mode == .allMetadata ? .locationOnly : .allMetadata
        model.mode = mode
        await model.clean()
        let copy = try #require(model.cleanedFiles.first)
        await model.saveToPhotos()
        #expect(model.resultsWereSaved)
        #expect(model.saver.summary != nil)

        model.startOver()

        // Photos, cleaned copies and their files are gone.
        #expect(model.items.isEmpty)
        #expect(model.cleanedFiles.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: copy.path(percentEncoded: false)))
        // Messages and the saving state are gone.
        #expect(model.generalMessage == nil)
        #expect(model.saver.summary == nil)
        #expect(model.saver.outcomes.isEmpty)
        #expect(model.saver.accessProblem == nil)
        #expect(!model.resultsWereSaved)
        // The mode, the user's choice, stays.
        #expect(model.mode == mode)
        #expect(!model.startOverNeedsConfirmation)
    }
}

@MainActor
@Test func theSavedFlagNeedsEveryCopySavedAndClearsWhenCopiesChange() async throws {
    try await withTemporaryDirectory { directory in
        let library = FakeLibrary()
        let model = try await cleanedModel(in: directory, count: 2, library: library)

        // A partial save does not count as saved.
        library.failingFiles = [model.cleanedFiles[0]]
        await model.saveToPhotos()
        #expect(model.saver.summary?.failed == 1)
        #expect(!model.resultsWereSaved)

        // No access saves nothing.
        library.failingFiles = []
        library.status = .denied
        await model.saveToPhotos()
        #expect(model.saver.accessProblem != nil)
        #expect(!model.resultsWereSaved)

        // Every copy saved: saved.
        library.status = .authorized
        await model.saveToPhotos()
        #expect(model.resultsWereSaved)

        // A new mode replaces the copies: no longer saved, and the earlier
        // outcomes are forgotten.
        model.mode = model.mode == .allMetadata ? .locationOnly : .allMetadata
        #expect(!model.resultsWereSaved)
        #expect(model.saver.outcomes.isEmpty)
        #expect(model.saver.summary == nil)

        // Saved again, then a photo removed: the copies changed again.
        await model.clean()
        await model.saveToPhotos()
        #expect(model.resultsWereSaved)
        model.remove(model.items[0])
        #expect(!model.resultsWereSaved)
    }
}

@MainActor
@Test func startOverAsksOnlyWhenCopiesAreUnsaved() async throws {
    try await withTemporaryDirectory { directory in
        // Nothing cleaned yet: nothing to lose.
        #expect(!PhotoPrivacyModel(workParent: directory.appending(path: "Empty")).startOverNeedsConfirmation)

        let model = try await cleanedModel(in: directory, library: FakeLibrary())
        // Copies not saved (sharing would not change this): ask.
        #expect(model.startOverNeedsConfirmation)
        // Saved to Photos: don't ask.
        await model.saveToPhotos()
        #expect(!model.startOverNeedsConfirmation)
    }
}
