import NetworkTools
import PenknifeCore
import PenknifeUI
import Testing
@testable import NetworkToolsUI

// A width change rebuilds Network Tools' screens: the same session must
// come back with the open check, the hosts typed and the last results. A
// check still running is stopped, keeping its input. Leaving the tool
// releases the session.

@MainActor
@Test func aWidthChangeKeepsTheOpenCheckHostsAndResults() async {
    let store = ToolSessionStore()
    let id = NetworkToolsEngine.descriptor.id
    let session = store.session(for: id) { NetworkToolsSession() }
    session.openCheck = .tcp
    session.https.address = "https://example.com"
    session.dns.host = "example.org"
    session.dns.types = [.mx]
    session.tcp.host = "example.net"
    session.tcp.port = "8443"
    session.dns.run.start { [DNSTypeResult(type: .mx, records: [])] }
    await session.dns.run.wait()

    store.containerDidChange()
    let again = store.session(for: id) { NetworkToolsSession() }
    #expect(again === session)
    #expect(again.openCheck == .tcp)
    #expect(again.https.address == "https://example.com")
    #expect(again.dns.host == "example.org")
    #expect(again.dns.types == [.mx])
    #expect(again.tcp.host == "example.net")
    #expect(again.tcp.port == "8443")
    // A finished result is kept, not cleared.
    #expect(again.dns.run.value?.map(\.type) == [.mx])
    #expect(again.dns.run.error == nil)
}

@MainActor
@Test func aWidthChangeStopsARunningCheckAndKeepsItsInput() async {
    let store = ToolSessionStore()
    let session = store.session(for: NetworkToolsEngine.descriptor.id) { NetworkToolsSession() }
    session.https.address = "https://example.com"
    let gate = AsyncStream<Void>.makeStream()
    session.https.run.start {
        // Holds the check open until cancelled.
        for await _ in gate.stream { break }
        throw CancellationError()
    }
    #expect(session.https.run.isRunning)

    store.containerDidChange()
    #expect(!session.https.run.isRunning)
    #expect(session.https.run.error == "Stopped because the screen size changed. Start the check again to see its result.")
    #expect(session.https.run.value == nil)
    #expect(session.https.address == "https://example.com")
    // Checks that were not running are untouched.
    #expect(session.dns.run.error == nil)

    // Whatever the stopped check does afterwards is not shown.
    gate.continuation.finish()
    for _ in 0..<5 { await Task.yield() }
    #expect(!session.https.run.isRunning)
    #expect(session.https.run.value == nil)
}

@MainActor
@Test func leavingNetworkToolsReleasesItsSession() {
    let store = ToolSessionStore()
    weak var released: NetworkToolsSession?
    do {
        let session = store.session(for: NetworkToolsEngine.descriptor.id) { NetworkToolsSession() }
        session.dns.host = "example.org"
        released = session
    }
    #expect(released != nil)
    store.retainOnly("qrStudio")
    #expect(released == nil)
}
