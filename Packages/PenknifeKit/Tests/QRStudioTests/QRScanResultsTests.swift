import Testing
@testable import QRStudio

// Removing scan results from the session's draft.

/// A draft with Create-mode fields filled in and three scan results, newest
/// first, as Scan mode leaves them.
@MainActor
private func draftWithScans() -> QRStudioDraft {
    let draft = QRStudioDraft(mode: .scan, kind: .wifi, link: "https://example.com", scanResults: ["Third", "Second", "First"])
    draft.text = "Some text"
    draft.ssid = "Home"
    draft.wifiPassword = "secret"
    draft.contactName = "Ada"
    draft.correction = .high
    return draft
}

@MainActor
@Test func clearScansEmptiesTheResultsAndLeavesCreateModeAlone() {
    let draft = draftWithScans()
    draft.clearScans()
    // Every result is gone.
    #expect(draft.scanResults.isEmpty)
    // Create mode's kind, fields and error correction are untouched.
    #expect(draft.mode == .scan)
    #expect(draft.kind == .wifi)
    #expect(draft.link == "https://example.com")
    #expect(draft.text == "Some text")
    #expect(draft.ssid == "Home")
    #expect(draft.wifiPassword == "secret")
    #expect(draft.contactName == "Ada")
    #expect(draft.correction == .high)
}

@MainActor
@Test func deletingOneResultRemovesExactlyThatOne() {
    let draft = draftWithScans()
    let middle = draft.scanResults[1]
    draft.removeScan(id: middle.id)
    // Only the swiped result went; the others keep their order.
    #expect(draft.scanResults.map(\.string) == ["Third", "First"])
    #expect(!draft.scanResults.contains { $0.id == middle.id })
}
