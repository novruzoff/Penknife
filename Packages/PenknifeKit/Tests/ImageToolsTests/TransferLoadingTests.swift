import Foundation
import Testing
@testable import ImageToolsUI

// Image Tools shows its loading row from the moment photos are picked, as
// Video Compressor does: before the picker's transfer ends, not only
// while the arrived files are copied. A photo that doesn't arrive is
// reported, not dropped.

@MainActor
@Test func loadingShowsFromThePickUntilTheTransferEnds() async throws {
    try await withTemporaryDirectory { directory in
        let model = ImageToolsModel(workParent: directory.appending(path: "Work"))
        #expect(!model.isImporting)
        let token = model.beginTransfer()
        #expect(model.isImporting, "Nothing shows while the picker transfers")
        model.transferFinished(token: token, failed: 0, total: 2)
        #expect(!model.isImporting)
        #expect(model.generalMessage == nil)
        model.tearDown()
    }
}

@MainActor
@Test func photosThatDontArriveAreReported() async throws {
    try await withTemporaryDirectory { directory in
        let model = ImageToolsModel(workParent: directory.appending(path: "Work"))
        let all = model.beginTransfer()
        model.transferFinished(token: all, failed: 3, total: 3)
        // None arrived: nothing usable happened, so an error.
        #expect(model.generalMessage == .error("The photos couldn't be loaded. Try again, or choose them from Files."))

        let some = model.beginTransfer()
        #expect(model.generalMessage == nil, "A new pick clears the last problem")
        model.transferFinished(token: some, failed: 1, total: 3)
        // Two of three arrived: a partial success, so a warning.
        #expect(model.generalMessage == .warning("1 photo couldn't be loaded. Try again, or choose from Files."))
        model.tearDown()
    }
}

@MainActor
@Test func aLateTransferNeverEndsANewerOne() async throws {
    try await withTemporaryDirectory { directory in
        let model = ImageToolsModel(workParent: directory.appending(path: "Work"))
        let first = model.beginTransfer()
        let second = model.beginTransfer()
        #expect(!model.isCurrentTransfer(first))
        model.transferFinished(token: first, failed: 2, total: 2)
        #expect(model.isImporting, "The older transfer ended the newer one's loading")
        #expect(model.generalMessage == nil)
        model.transferFinished(token: second, failed: 0, total: 1)
        #expect(!model.isImporting)
        model.tearDown()
    }
}
