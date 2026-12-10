import Foundation
import Photos
import Testing
import UniformTypeIdentifiers
@testable import ImageToolsUI
@testable import PenknifeUI

// Start Over and the saving state the Image Tools model keeps.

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

/// A model with `count` real JPEGs imported and converted, saving through
/// `library`.
@MainActor
private func convertedModel(in directory: URL, count: Int = 1, library: FakeLibrary) async throws -> ImageToolsModel {
    let inputs = directory.appending(path: "Inputs")
    try FileManager.default.createDirectory(at: inputs, withIntermediateDirectories: true)
    let photos = try (1...count).map { try ImageFixture.write(.jpeg, named: "Photo \($0)", in: inputs) }
    let model = ImageToolsModel(workParent: directory.appending(path: "Work"), saver: PhotoLibrarySaver(library: library))
    await model.importFiles(photos)
    await model.process()
    try #require(model.outputFiles.count == count)
    return model
}

@MainActor
@Test func startOverClearsResultsMessagesAndSavingStateAndKeepsOptions() async throws {
    try await withTemporaryDirectory { directory in
        // No access: a save leaves an access problem to show.
        let library = FakeLibrary(status: .denied)
        let model = try await convertedModel(in: directory, library: library)
        model.options.format = .png
        await model.process()
        let copy = try #require(model.outputFiles.first)
        await model.saveToPhotos()
        #expect(model.saver.accessProblem != nil)
        model.recordFilesExport(.success([copy]))
        #expect(model.exportMessage != nil)
        #expect(model.resultsWereSaved)

        model.startOver()

        // Images, copies and their files are gone.
        #expect(model.items.isEmpty)
        #expect(model.outputFiles.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: copy.path(percentEncoded: false)))
        // Messages and the saving state are gone.
        #expect(model.generalMessage == nil)
        #expect(model.exportMessage == nil)
        #expect(model.saver.accessProblem == nil)
        #expect(model.saver.summary == nil)
        #expect(model.saver.outcomes.isEmpty)
        #expect(!model.resultsWereSaved)
        // The options, the user's settings, stay.
        #expect(model.options.format == .png)
        #expect(!model.startOverNeedsConfirmation)
    }
}

@MainActor
@Test func theSavedFlagNeedsEveryCopySavedAndClearsWhenCopiesChange() async throws {
    try await withTemporaryDirectory { directory in
        let library = FakeLibrary()
        let model = try await convertedModel(in: directory, count: 2, library: library)

        // A partial Save to Photos does not count as saved.
        library.failingFiles = [model.outputFiles[0]]
        await model.saveToPhotos()
        #expect(model.saver.summary?.failed == 1)
        #expect(!model.resultsWereSaved)

        // Every copy saved: saved.
        library.failingFiles = []
        await model.saveToPhotos()
        #expect(model.resultsWereSaved)

        // New options replace the copies: no longer saved, and the earlier
        // outcomes are forgotten.
        model.options.format = .png
        #expect(!model.resultsWereSaved)
        #expect(model.saver.outcomes.isEmpty)
        #expect(model.saver.summary == nil)
        await model.process()

        // A failed Save to Files shows why but saves nothing.
        model.recordFilesExport(.failure(CocoaError(.fileWriteNoPermission)))
        #expect(model.exportMessage != nil)
        #expect(!model.resultsWereSaved)
        // A successful one saves; removing an image changes the copies.
        model.recordFilesExport(.success(model.outputFiles))
        #expect(model.resultsWereSaved)
        model.remove(model.items[0])
        #expect(!model.resultsWereSaved)
        #expect(model.exportMessage == nil)
    }
}

@MainActor
@Test func startOverAsksOnlyWhenCopiesAreUnsaved() async throws {
    try await withTemporaryDirectory { directory in
        // Nothing converted yet: nothing to lose.
        #expect(!ImageToolsModel(workParent: directory.appending(path: "Empty")).startOverNeedsConfirmation)

        let model = try await convertedModel(in: directory, library: FakeLibrary())
        // Copies not saved (sharing would not change this): ask.
        #expect(model.startOverNeedsConfirmation)
        // Saved to Photos: don't ask.
        await model.saveToPhotos()
        #expect(!model.startOverNeedsConfirmation)
    }
}
