import Foundation
import Testing
@testable import PhotoPrivacy
@testable import PhotoMetadata

// The model's scratch folder lives exactly as long as the model, so a
// screen that only disappears (tab switch) keeps it and a screen that is
// closed (model released) deletes it.

/// Creates a model whose work directory goes inside `directory`, imports
/// one JPEG fixture so the work directory exists, and returns both.
@MainActor
private func makeModelWithImport(in directory: URL) async throws -> (PhotoPrivacyModel, URL) {
    let inputs = directory.appending(path: "Inputs")
    try FileManager.default.createDirectory(at: inputs, withIntermediateDirectories: true)
    let photo = try Fixture.write(.jpeg, named: "Photo", in: inputs)

    let model = PhotoPrivacyModel(workParent: directory.appending(path: "Work"))
    await model.importFiles([photo])
    let workDirectory = try #require(model.workDirectoryURL)
    return (model, workDirectory)
}

private func exists(_ url: URL) -> Bool {
    FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
}

@MainActor
@Test func workDirectoryPersistsWhileModelIsAlive() async throws {
    try await withTemporaryDirectory { directory in
        let (model, workDirectory) = try await makeModelWithImport(in: directory)

        // Cleaning writes into the same directory and keeps it.
        await model.clean()
        #expect(model.allCleaned)

        withExtendedLifetime(model) {
            #expect(exists(workDirectory))
            #expect(model.items.count == 1)
        }
    }
}

@MainActor
@Test func releasingModelDeletesWorkDirectory() async throws {
    try await withTemporaryDirectory { directory in
        var model: PhotoPrivacyModel?
        let workDirectory: URL
        (model, workDirectory) = try await makeModelWithImport(in: directory)
        await model?.clean()
        #expect(exists(workDirectory))

        // The last reference goes away, as when a screen is closed.
        model = nil
        #expect(!exists(workDirectory))
    }
}

@MainActor
@Test func tearDownDeletesWorkDirectoryAndForgetsPhotos() async throws {
    try await withTemporaryDirectory { directory in
        let (model, workDirectory) = try await makeModelWithImport(in: directory)
        model.tearDown()
        #expect(!exists(workDirectory))
        #expect(model.items.isEmpty)
        #expect(model.workDirectoryURL == nil)
    }
}

/// Coming back to the screen restarts the cleaning task. Results that
/// still match the photos and mode are kept, not written again.
@MainActor
@Test func cleaningAgainWithSameInputsKeepsResults() async throws {
    try await withTemporaryDirectory { directory in
        let (model, _) = try await makeModelWithImport(in: directory)
        await model.clean()
        let first = try #require(model.cleanedFiles.first)

        await model.clean()
        #expect(model.cleanedFiles == [first])
        #expect(exists(first))

        // A new mode is a new run with new copies.
        model.mode = model.mode == .allMetadata ? .locationOnly : .allMetadata
        await model.clean()
        let second = try #require(model.cleanedFiles.first)
        #expect(second != first)
        #expect(!exists(first))
    }
}
