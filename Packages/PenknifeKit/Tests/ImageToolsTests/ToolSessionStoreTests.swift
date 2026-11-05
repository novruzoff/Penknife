import Foundation
import PenknifeCore
import PenknifeUI
import Testing
@testable import ImageToolsUI

// Folding or unfolding swaps a stack for a split view and rebuilds the
// tool's screen. The screen then asks the session store for its model
// again: it must get the same model, with its scratch folder and files.
// Choosing another tool must release the model and delete the folder.

@MainActor
@Test func aRebuiltScreenGetsTheSameModelAndScratchFolder() async throws {
    try await withTemporaryDirectory { directory in
        let store = ToolSessionStore()
        let id = ToolID("imageTools")
        let photo = try ImageFixture.write(.jpeg, named: "Trip", in: directory)
        let model = store.session(for: id) { ImageToolsModel(workParent: directory.appending(path: "Work")) }
        await model.importFiles([photo])
        let scratch = try #require(model.workDirectoryURL)

        // What the new container's screen does after a width change.
        let again = store.session(for: id) { ImageToolsModel(workParent: directory.appending(path: "Other")) }
        #expect(again === model)
        #expect(again.items.count == 1)
        #expect(FileManager.default.fileExists(atPath: scratch.path(percentEncoded: false)))
    }
}

@MainActor
@Test func choosingAnotherToolReleasesThePreviousModel() async throws {
    try await withTemporaryDirectory { directory in
        let store = ToolSessionStore()
        let photo = try ImageFixture.write(.jpeg, named: "Trip", in: directory)
        weak var released: ImageToolsModel?
        var scratch: URL?
        do {
            let model = store.session(for: "imageTools") { ImageToolsModel(workParent: directory.appending(path: "Work")) }
            await model.importFiles([photo])
            scratch = model.workDirectoryURL
            released = model
        }
        #expect(released != nil)

        store.retainOnly("photoPrivacy")
        #expect(released == nil)
        #expect(store.sessionIDs.isEmpty)
        let folder = try #require(scratch)
        #expect(!FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)))
    }
}

@MainActor
@Test func retainOnlyKeepsTheSelectedToolsSession() {
    let store = ToolSessionStore()
    let kept = store.session(for: "a") { NSObject() }
    _ = store.session(for: "b") { NSObject() }
    store.retainOnly("a")
    #expect(store.sessionIDs == ["a"])
    #expect(store.session(for: "a") { NSObject() } === kept)
    store.retainOnly(nil)
    #expect(store.sessionIDs.isEmpty)
}
