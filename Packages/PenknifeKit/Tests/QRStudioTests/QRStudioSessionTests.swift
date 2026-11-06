import PenknifeCore
import PenknifeUI
import Testing
@testable import QRStudio

// A width change rebuilds QR Studio's screen; the new screen asks the
// session store again and must get the same draft with every field.
// Leaving the tool must release it.

@MainActor
@Test func aWidthChangeKeepsQRStudiosFields() {
    let store = ToolSessionStore()
    let id = QRStudioEngine.descriptor.id
    let draft = store.session(for: id) { QRStudioDraft() }
    draft.mode = .create
    draft.kind = .wifi
    draft.ssid = "Home"
    draft.wifiPassword = "correct-horse"
    draft.security = .wpa
    draft.hiddenNetwork = true
    draft.link = "https://example.com"
    draft.contactName = "Jane"
    draft.correction = .high
    draft.scanResults = [QRStudioView.ScanResult(string: "Hello")]

    // What the rebuilt screen does.
    store.containerDidChange()
    let again = store.session(for: id) { QRStudioDraft() }
    #expect(again === draft)
    #expect(again.kind == .wifi)
    #expect(again.ssid == "Home")
    #expect(again.wifiPassword == "correct-horse")
    #expect(again.hiddenNetwork)
    #expect(again.link == "https://example.com")
    #expect(again.contactName == "Jane")
    #expect(again.correction == .high)
    #expect(again.scanResults.map(\.string) == ["Hello"])
}

@MainActor
@Test func leavingQRStudioReleasesItsDraft() {
    let store = ToolSessionStore()
    weak var released: QRStudioDraft?
    do {
        let draft = store.session(for: QRStudioEngine.descriptor.id) { QRStudioDraft() }
        draft.wifiPassword = "secret"
        released = draft
    }
    #expect(released != nil)
    store.retainOnly(nil)
    #expect(released == nil)
}
