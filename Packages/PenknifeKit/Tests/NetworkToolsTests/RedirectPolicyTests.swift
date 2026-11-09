import Foundation
import Testing
@testable import NetworkTools

// A redirect may only go where a typed address could: every redirect
// target is checked like the first request, so a public site can't send
// the HTTPS Inspector to a local name or an address on the local network.

/// Resolves each host to its own addresses.
private struct MapResolver: HostResolving {
    let map: [String: [IPAddress]]

    func addresses(of host: String) async throws(NetworkToolsError) -> [IPAddress] {
        guard let found = map[host] else { throw .nameNotFound(host) }
        return found
    }
}

private func subject(_ replies: [String: StubProtocol.Reply], resolver: MapResolver) -> HTTPInspector {
    StubProtocol.replies.withLock { $0.merge(replies) { $1 } }
    return HTTPInspector(resolver: resolver, configuration: { StubProtocol.configuration() })
}

private let publicAddress = [IPAddress("93.184.215.14")!]

@Test func aRedirectToAPrivateAddressLiteralIsRefused() async {
    let inspector = subject(
        ["https://public-a.example/": .redirect(status: 302, to: "https://192.168.1.1/admin")],
        resolver: MapResolver(map: ["public-a.example": publicAddress])
    )
    await #expect(throws: NetworkToolsError.localHost("192.168.1.1")) {
        _ = try await inspector.inspect("https://public-a.example/")
    }
}

@Test func aRedirectToALocalNameIsRefused() async {
    let inspector = subject(
        ["https://public-b.example/": .redirect(status: 301, to: "https://printer.local/")],
        resolver: MapResolver(map: ["public-b.example": publicAddress])
    )
    await #expect(throws: NetworkToolsError.localHost("printer.local")) {
        _ = try await inspector.inspect("https://public-b.example/")
    }
}

@Test func aRedirectToANameOnTheLocalNetworkIsRefused() async {
    // The name looks public but resolves to a private address.
    let inspector = subject(
        ["https://public-c.example/": .redirect(status: 307, to: "https://intranet.example/")],
        resolver: MapResolver(map: ["public-c.example": publicAddress, "intranet.example": [IPAddress("10.0.0.5")!]])
    )
    await #expect(throws: NetworkToolsError.localHost("intranet.example")) {
        _ = try await inspector.inspect("https://public-c.example/")
    }
}

@Test func aLaterRedirectInAChainIsCheckedToo() async {
    let inspector = subject(
        [
            "https://hop-one.example/": .redirect(status: 301, to: "https://hop-two.example/"),
            "https://hop-two.example/": .redirect(status: 302, to: "https://[::1]/"),
        ],
        resolver: MapResolver(map: ["hop-one.example": publicAddress, "hop-two.example": publicAddress])
    )
    await #expect(throws: NetworkToolsError.self) {
        _ = try await inspector.inspect("https://hop-one.example/")
    }
}

@Test func aRedirectToAnotherPublicHostStillWorks() async throws {
    let inspector = subject(
        [
            "https://public-d.example/": .redirect(status: 301, to: "https://www.public-d.example/"),
            "https://www.public-d.example/": .response(status: 200, headers: [:]),
        ],
        resolver: MapResolver(map: ["public-d.example": publicAddress, "www.public-d.example": publicAddress])
    )
    let result = try await inspector.inspect("https://public-d.example/")
    #expect(result.statusCode == 200)
    #expect(result.redirects.count == 1)
}
