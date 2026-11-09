import Foundation
import PenknifeCore
import Synchronization
import Testing
@testable import NetworkTools

// Network Tools with fakes only: no test touches the network. HTTP goes
// through a stub URLProtocol, DNS and TCP through fake querier, resolver
// and connector.

// MARK: - Fakes

/// Resolves every name to the addresses given, or fails.
struct FakeResolver: HostResolving {
    var addresses: [IPAddress] = [IPAddress("93.184.215.14")!]
    var error: NetworkToolsError?

    func addresses(of host: String) async throws(NetworkToolsError) -> [IPAddress] {
        if let error { throw error }
        return addresses
    }
}

/// Answers DNS queries from a table.
struct FakeQuerier: DNSQuerying {
    var answers: [DNSRecordType: [RawDNSAnswer]] = [:]
    var error: NetworkToolsError?

    func query(_ name: String, type: DNSRecordType, timeout: Duration) async throws(NetworkToolsError) -> [RawDNSAnswer] {
        if let error { throw error }
        return answers[type] ?? []
    }
}

/// Returns the given connection times in turn; `nil` means that sample
/// fails.
final class FakeConnector: TCPConnecting {
    private let times: Mutex<[Duration?]>
    let error: NetworkToolsError

    init(_ times: [Duration?], error: NetworkToolsError = .connectionRefused) {
        self.times = Mutex(times)
        self.error = error
    }

    func connectTime(to address: IPAddress, port: UInt16, timeout: Duration) async throws(NetworkToolsError) -> Duration {
        let next = times.withLock { $0.isEmpty ? nil : $0.removeFirst() }
        guard let next else { throw error }
        return next
    }
}

/// Serves canned HTTP responses for URLs, without a network.
final class StubProtocol: URLProtocol, @unchecked Sendable {
    enum Reply: Sendable {
        case response(status: Int, headers: [String: String])
        case redirect(status: Int, to: String)
        case failure(URLError.Code)
    }

    static let replies = Mutex<[String: Reply]>([:])

    static func configuration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return configuration
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let reply = Self.replies.withLock({ $0[url.absoluteString] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        switch reply {
        case .response(let status, let headers):
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data("hello".utf8))
            client?.urlProtocolDidFinishLoading(self)
        case .redirect(let status, let location):
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Location": location])!
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: URL(string: location)!), redirectResponse: response)
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        }
    }

    override func stopLoading() {}
}

private func inspector(_ replies: [String: StubProtocol.Reply], resolver: FakeResolver = FakeResolver()) -> HTTPInspector {
    StubProtocol.replies.withLock { $0.merge(replies) { $1 } }
    return HTTPInspector(resolver: resolver, configuration: { StubProtocol.configuration() })
}

// MARK: - Hosts

@Test(arguments: [
    ("example.com", "example.com", nil),
    ("  EXAMPLE.com. ", "example.com", nil),
    ("https://www.example.com/path?q=1", "www.example.com", nil),
    ("example.com:8443", "example.com", 8443),
    ("[2001:db8::1]:443", "2001:db8::1", 443),
    ("2606:4700:4700::1111", "2606:4700:4700::1111", nil),
    ("93.184.215.14", "93.184.215.14", nil),
    ("xn--bcher-kva.example", "xn--bcher-kva.example", nil),
    // Internationalized names are read in their ASCII form.
    ("bücher.example", "xn--bcher-kva.example", nil),
] as [(String, String, Int?)])
func validHostsAreRead(text: String, host: String, port: Int?) throws {
    let input = try HostInput(text)
    #expect(input.host == host)
    #expect(input.port == port)
}

@Test(arguments: ["", "   ", "exa mple.com", "-bad.example", "a..b.example", "example.com:99999", "example.com:abc", "router"])
func invalidHostsAreRejected(text: String) {
    #expect(throws: NetworkToolsError.self) { try HostInput(text) }
}

@Test(arguments: ["localhost", "printer.local", "192.168.1.1", "10.0.0.5", "172.20.1.1", "169.254.3.4", "127.0.0.1", "::1", "fe80::1", "fd00::5", "224.0.0.251"])
func localHostsAreRefused(text: String) {
    do {
        _ = try HostInput(text)
        Issue.record("\(text) was accepted")
    } catch {
        guard case .localHost = error else {
            Issue.record("Expected localHost for \(text), got \(error)")
            return
        }
    }
}

@Test func addressPolicyKeepsInternetAddresses() {
    for text in ["8.8.8.8", "1.1.1.1", "100.64.0.1", "2606:4700:4700::1111"] {
        #expect(AddressPolicy.isInternet(IPAddress(text)!), "\(text)")
    }
    for text in ["::ffff:192.168.0.1", "0.0.0.0", "255.255.255.255", "ff02::1", "::"] {
        #expect(!AddressPolicy.isInternet(IPAddress(text)!), "\(text)")
    }
    #expect(IPAddress("2001:db8::1")?.description == "2001:db8::1")
}

// IPv6 addresses that carry an IPv4 address follow the IPv4 rules: NAT64
// (as on App Review's IPv6-only network), 6to4 and IPv4-compatible.
@Test(arguments: [
    "64:ff9b::5db8:d70e",        // 93.184.215.14, well-known prefix
    "64:ff9b:1::5db8:d70e",      // local-use prefix, last 4 bytes
    "64:ff9b:1:5db8:d7:e00::",   // local-use prefix, RFC 6052 /48 layout
    "2002:5db8:d70e::",          // 6to4
])
func ipv6WithAPublicIPv4IsAllowed(text: String) throws {
    #expect(AddressPolicy.isInternet(try #require(IPAddress(text))), "\(text)")
    #expect(throws: Never.self) { try HostInput(text) }
}

@Test(arguments: [
    "64:ff9b::c0a8:101",         // 192.168.1.1
    "64:ff9b::a00:1",            // 10.0.0.1
    "64:ff9b:1::c0a8:101",       // local-use prefix, last 4 bytes
    "64:ff9b:1:c0a8:1:100::",    // local-use prefix, RFC 6052 /48 layout
    "2002:c0a8:0101::",          // 6to4
    "::c0a8:101",                // IPv4-compatible
])
func ipv6WithAPrivateIPv4IsRefused(text: String) throws {
    #expect(!AddressPolicy.isInternet(try #require(IPAddress(text))), "\(text)")
    do {
        _ = try HostInput(text)
        Issue.record("\(text) was accepted")
    } catch {
        guard case .localHost = error else {
            Issue.record("Expected localHost for \(text), got \(error)")
            return
        }
    }
}

@Test func theEmbeddedIPv4IsReadFromEachLayout() throws {
    func embedded(_ text: String) throws -> [UInt8]? {
        guard case .v6(let bytes) = try #require(IPAddress(text)) else { return nil }
        return AddressPolicy.embeddedIPv4(bytes)
    }
    #expect(try embedded("64:ff9b::c0a8:101") == [192, 168, 1, 1])
    #expect(try embedded("64:ff9b:1::c0a8:101") == [192, 168, 1, 1])
    #expect(try embedded("64:ff9b:1:c0a8:1:100::") == [192, 168, 1, 1])
    #expect(try embedded("2002:c0a8:0101::") == [192, 168, 1, 1])
    #expect(try embedded("::c0a8:101") == [192, 168, 1, 1])
    #expect(try embedded("2606:4700:4700::1111") == nil)
}

// MARK: - DNS

private func name(_ labels: String...) -> [UInt8] {
    labels.flatMap { [UInt8($0.utf8.count)] + Array($0.utf8) } + [0]
}

@Test func recordDataIsReadAsText() {
    #expect(DNSRecordParser.value(of: [93, 184, 215, 14], type: .a) == "93.184.215.14")
    #expect(DNSRecordParser.value(of: [0x20, 0x01, 0x0d, 0xb8] + Array(repeating: 0, count: 11) + [1], type: .aaaa) == "2001:db8::1")
    #expect(DNSRecordParser.value(of: name("www", "example", "com"), type: .cname) == "www.example.com")
    #expect(DNSRecordParser.value(of: name("ns1", "example", "com"), type: .ns) == "ns1.example.com")
    #expect(DNSRecordParser.value(of: [0, 10] + name("mail", "example", "com"), type: .mx) == "10 mail.example.com")
    let txt: [UInt8] = [11] + Array("v=spf1 -all".utf8) + [3] + Array("abc".utf8)
    #expect(DNSRecordParser.value(of: txt, type: .txt) == "\"v=spf1 -all\" \"abc\"")
}

@Test func damagedRecordDataIsSkipped() {
    #expect(DNSRecordParser.value(of: [1, 2, 3], type: .a) == nil)
    #expect(DNSRecordParser.value(of: [5, 65, 66], type: .cname) == nil)
    #expect(DNSRecordParser.value(of: [0], type: .mx) == nil)
    #expect(DNSRecordParser.value(of: [9, 65], type: .txt) == nil)
}

@Test func lookUpReportsEachTypeAndMissingOnes() async throws {
    let lookup = DNSLookup(querier: FakeQuerier(answers: [
        .a: [RawDNSAnswer(data: [93, 184, 215, 14], ttl: 300)],
        .mx: [RawDNSAnswer(data: [0, 10] + name("mail", "example", "com"), ttl: 3600)],
    ]))
    let results = try await lookup.lookUp(try HostInput("example.com"), types: [.a, .mx, .txt])
    #expect(results.map(\.0) == [.a, .mx, .txt])
    #expect(results[0].1 == [DNSRecord(type: .a, value: "93.184.215.14", ttl: 300)])
    #expect(results[1].1.first?.value == "10 mail.example.com")
    #expect(results[2].1.isEmpty)
    let report = DNSLookup.report(host: "example.com", results: results)
    #expect(report.contains("A 93.184.215.14 (TTL 300)"))
    #expect(report.contains("TXT: none"))
}

@Test func aMissingNameNamesTheHost() async throws {
    let lookup = DNSLookup(querier: FakeQuerier(error: .nameNotFound("")))
    await #expect(throws: NetworkToolsError.nameNotFound("nope.example")) {
        _ = try await lookup.lookUp(try HostInput("nope.example"), types: [.a])
    }
    let timeout = DNSLookup(querier: FakeQuerier(error: .timedOut))
    await #expect(throws: NetworkToolsError.timedOut) {
        _ = try await timeout.lookUp(try HostInput("slow.example"), types: [.a])
    }
}

// MARK: - HTTP

@Test func plainHTTPIsExplainedNotFetched() async throws {
    let subject = inspector([:])
    await #expect(throws: NetworkToolsError.insecureHTTP) { _ = try await subject.inspect("http://example.com") }
    await #expect(throws: NetworkToolsError.self) { _ = try await subject.inspect("ftp://example.com") }
    #expect(try HTTPInspector.url(from: "example.com").absoluteString == "https://example.com")
}

@Test func hostsOnTheLocalNetworkAreNeverContacted() async {
    let subject = inspector([:], resolver: FakeResolver(addresses: [IPAddress("192.168.0.20")!]))
    await #expect(throws: NetworkToolsError.localHost("intranet.example.com")) {
        _ = try await subject.inspect("https://intranet.example.com")
    }
    await #expect(throws: NetworkToolsError.localHost("10.1.2.3")) {
        _ = try await inspector([:]).inspect("https://10.1.2.3")
    }
}

@Test func statusHeadersAndRedirectsAreReported() async throws {
    let subject = inspector([
        "https://start.example/": .redirect(status: 301, to: "https://end.example/home"),
        "https://end.example/home": .response(status: 200, headers: ["Server": "Fake", "Content-Type": "text/html"]),
    ])
    let result = try await subject.inspect("https://start.example/")
    #expect(result.statusCode == 200)
    #expect(result.finalURL.absoluteString == "https://end.example/home")
    #expect(result.redirects == [HTTPInspection.Hop(url: URL(string: "https://start.example/")!, statusCode: 301, location: URL(string: "https://end.example/home")!)])
    #expect(result.headers.contains(HTTPInspection.Header(name: "Server", value: "Fake")))
    #expect(result.headers.map(\.name) == result.headers.map(\.name).sorted { $0.lowercased() < $1.lowercased() })
    #expect(result.report.contains("301 https://start.example/ → https://end.example/home"))
    #expect(result.report.contains("Server: Fake"))
}

@Test func aRedirectToPlainHTTPIsExplained() async {
    let subject = inspector(["https://downgrade.example/": .redirect(status: 302, to: "http://downgrade.example/")])
    await #expect(throws: NetworkToolsError.redirectToHTTP("http://downgrade.example/")) {
        _ = try await subject.inspect("https://downgrade.example/")
    }
}

@Test(arguments: [
    (URLError.Code.timedOut, NetworkToolsError.timedOut),
    (.notConnectedToInternet, .offline),
    (.cannotConnectToHost, .connectionRefused),
])
func failuresAreExplainedInPlainLanguage(code: URLError.Code, expected: NetworkToolsError) async {
    let subject = inspector(["https://fails-\(code.rawValue).example/": .failure(code)])
    await #expect(throws: expected) {
        _ = try await subject.inspect("https://fails-\(code.rawValue).example/")
    }
}

@Test func untrustedCertificatesAreReportedAsSuch() {
    let error = HTTPInspector.map(URLError(.serverCertificateUntrusted), certificates: [])
    guard case .untrustedCertificate = error else {
        Issue.record("Expected untrustedCertificate, got \(error)")
        return
    }
}

// MARK: - Certificates

/// DER: tag, length (short or long form), contents.
private func der(_ tag: UInt8, _ contents: [UInt8]) -> [UInt8] {
    let count = contents.count
    let length: [UInt8]
    if count < 128 {
        length = [UInt8(count)]
    } else if count < 256 {
        length = [0x81, UInt8(count)]
    } else {
        length = [0x82, UInt8(count >> 8), UInt8(count & 0xFF)]
    }
    return [tag] + length + contents
}

private func rdn(_ oid: [UInt8], _ value: String, tag: UInt8 = 0x0C) -> [UInt8] {
    der(0x31, der(0x30, der(0x06, oid) + der(tag, Array(value.utf8))))
}

/// A certificate's structure, built in code: issuer, subject, a long
/// organizational unit (so lengths use the long form) and alternative
/// names. The signature is a placeholder; only the reading is tested.
private func certificateDER(withSAN: Bool = true) -> [UInt8] {
    let cn: [UInt8] = [0x55, 0x04, 0x03], o: [UInt8] = [0x55, 0x04, 0x0A], ou: [UInt8] = [0x55, 0x04, 0x0B]
    let issuer = der(0x30, rdn(cn, "Test CA") + rdn(o, "Penknife Tests", tag: 0x13))
    let subject = der(0x30, rdn(cn, "example.test") + rdn(ou, String(repeating: "Long unit ", count: 20)))
    let algorithm = der(0x30, der(0x06, [0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x04, 0x03, 0x02]))
    let validity = der(0x30, der(0x17, Array("250101000000Z".utf8)) + der(0x17, Array("260101000000Z".utf8)))
    let key = der(0x30, algorithm + der(0x03, [0, 1, 2, 3]))
    var tbs = der(0xA0, der(0x02, [2])) + der(0x02, [0x01, 0x23]) + algorithm + issuer + validity + subject + key
    if withSAN {
        let names = der(0x30, der(0x82, Array("example.test".utf8)) + der(0x82, Array("www.example.test".utf8)) + der(0x87, [203, 0, 113, 7]))
        let extensionEntry = der(0x30, der(0x06, [0x55, 0x1D, 0x11]) + der(0x04, names))
        tbs += der(0xA3, der(0x30, extensionEntry))
    }
    return der(0x30, der(0x30, tbs) + algorithm + der(0x03, [0, 9, 9]))
}

@Test func certificateNamesAndAlternativeNamesAreRead() throws {
    let fields = try #require(X509Reader.read(certificateDER()))
    #expect(fields.issuer == "CN=Test CA, O=Penknife Tests")
    #expect(fields.subject.hasPrefix("CN=example.test, OU=Long unit"))
    #expect(fields.alternativeNames == ["example.test", "www.example.test", "203.0.113.7"])
    #expect(try #require(X509Reader.read(certificateDER(withSAN: false))).alternativeNames.isEmpty)
}

@Test func damagedCertificatesAreNotRead() {
    let whole = certificateDER()
    #expect(X509Reader.read(Array(whole.prefix(40))) == nil)
    #expect(X509Reader.read([]) == nil)
    #expect(X509Reader.read([0x04, 0x01, 0x00]) == nil)
    #expect(X509Reader.oidString([0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D]) == "1.2.840.113549")
}

// MARK: - TCP latency

@Test func latencyReportsMinimumAverageAndMaximum() async throws {
    let latency = TCPLatency(resolver: FakeResolver(), connector: FakeConnector([.milliseconds(20), .milliseconds(30), .milliseconds(40)]))
    let result = try await latency.measure(try HostInput("example.com"), port: 443, samples: 3)
    #expect(result.minimum == .milliseconds(20))
    #expect(result.average == .milliseconds(30))
    #expect(result.maximum == .milliseconds(40))
    #expect(result.failures == 0)
    #expect(result.report.contains("min 20.0 ms, avg 30.0 ms, max 40.0 ms"))
    #expect(result.address == IPAddress("93.184.215.14"))
}

@Test func failedSamplesAreCountedAndAllFailingThrows() async throws {
    let some = TCPLatency(resolver: FakeResolver(), connector: FakeConnector([.milliseconds(10), nil, .milliseconds(30)]))
    let result = try await some.measure(try HostInput("example.com"), port: 443, samples: 3)
    #expect(result.failures == 1)
    #expect(result.average == .milliseconds(20))

    let none = TCPLatency(resolver: FakeResolver(), connector: FakeConnector([], error: .connectionRefused))
    await #expect(throws: NetworkToolsError.connectionRefused) {
        _ = try await none.measure(try HostInput("example.com"), port: 81)
    }
    await #expect(throws: NetworkToolsError.invalidPort) {
        _ = try await none.measure(try HostInput("example.com"), port: 0)
    }
    let local = TCPLatency(resolver: FakeResolver(addresses: [IPAddress("10.0.0.2")!]), connector: FakeConnector([]))
    await #expect(throws: NetworkToolsError.localHost("nas.example.com")) {
        _ = try await local.measure(try HostInput("nas.example.com"), port: 443)
    }
}

// MARK: - Status and engine

@Test func networkStatusReadsPlainly() {
    let snapshot = NetworkStatusSnapshot(status: .satisfied, interfaces: [.init(name: "en0", type: .wifi), .init(name: "pdp_ip0", type: .cellular)], supportsIPv4: true, supportsIPv6: false, supportsDNS: true, isExpensive: false, isConstrained: true)
    #expect(snapshot.report.contains("Network: Connected"))
    #expect(snapshot.report.contains("Interface: Wi-Fi"))
    #expect(snapshot.report.contains("Interfaces: Wi-Fi (en0), Cellular (pdp_ip0)"))
    #expect(snapshot.report.contains("IPv4: Yes, IPv6: No"))
    #expect(snapshot.report.contains("Low Data Mode: Yes"))
}

@Test func theEngineLooksUpTextAndInspectsLinks() async throws {
    let engine = NetworkToolsEngine(
        inspector: inspector(["https://engine.example/": .response(status: 204, headers: [:])]),
        lookup: DNSLookup(querier: FakeQuerier(answers: [.a: [RawDNSAnswer(data: [1, 2, 3, 4], ttl: 60)]]))
    )
    let context = ToolContext(host: .shareExtension, workDirectory: FileManager.default.temporaryDirectory)
    guard case .text(let dns) = try await engine.run([.text("example.com")], options: .empty, context: context) else {
        Issue.record("Expected text")
        return
    }
    #expect(dns.contains("A 1.2.3.4"))
    guard case .text(let http) = try await engine.run([.url(URL(string: "https://engine.example/")!)], options: .empty, context: context) else {
        Issue.record("Expected text")
        return
    }
    #expect(http.contains("Status: 204"))
    await #expect(throws: NetworkToolsError.self) {
        _ = try await engine.run([.text("localhost")], options: .empty, context: context)
    }
}

@Test func theDescriptorMatchesThePlan() {
    let descriptor = NetworkToolsEngine.descriptor
    #expect(descriptor.category == .network)
    #expect(descriptor.share?.acceptedKinds == [.url, .text])
    #expect(descriptor.share?.maxItems == 1)
    #expect(descriptor.share?.weight == .light)
    #expect(descriptor.tier == .free)
}

// MARK: - Screens

@testable import NetworkToolsUI
@testable import PenknifeAppIntents

@MainActor
@Test func aCancelledCheckNeverShowsItsResult() async {
    let run = NetworkRun<Int>()
    let release = AsyncStream<Void>.makeStream()
    run.start {
        for await _ in release.stream { break }
        return 42
    }
    #expect(run.isRunning)
    run.cancel()
    release.continuation.yield()
    await run.wait()
    #expect(run.value == nil)
    #expect(!run.isRunning)

    run.start { 7 }
    await run.wait()
    #expect(run.value == 7)
}

@MainActor
@Test func aFailedCheckShowsItsReason() async {
    let run = NetworkRun<Int>()
    run.start { throw NetworkToolsError.offline }
    await run.wait()
    #expect(run.error == NetworkToolsError.offline.errorDescription)
}

// MARK: - Intent

import AppIntents

@Test func theDNSIntentLooksUpOneType() async throws {
    let lookup = DNSLookup(querier: FakeQuerier(answers: [.mx: [RawDNSAnswer(data: [0, 5] + [4] + Array("mail".utf8) + [7] + Array("example".utf8) + [3] + Array("com".utf8) + [0], ttl: 60)]]))
    let report = try await LookUpDNSIntent(host: "example.com", type: .mx, lookup: lookup).perform().value
    #expect(report?.contains("MX 5 mail.example.com") == true)
    await #expect(throws: NetworkToolsError.self) {
        _ = try await LookUpDNSIntent(host: "printer.local", type: .a, lookup: lookup).perform()
    }
}

// MARK: - Validation before running

/// What each kind of entry gives: a full address, "Enter a full address",
/// or the local-network refusal, which only valid local names and private
/// or loopback addresses get.
private enum Expected: Sendable, CustomStringConvertible {
    case valid(String)
    case notFullAddress
    case local

    var description: String {
        switch self {
        case .valid(let host): "valid \(host)"
        case .notFullAddress: "not a full address"
        case .local: "local"
        }
    }
}

@Test(arguments: [
    ("hello", Expected.notFullAddress),
    ("apple", .notFullAddress),
    ("apple.com", .valid("apple.com")),
    ("sub.example.co.uk", .valid("sub.example.co.uk")),
    ("192.168.1.1", .local),
    ("8.8.8.8", .valid("8.8.8.8")),
    ("::1", .local),
    ("2001:4860:4860::8888", .valid("2001:4860:4860::8888")),
    ("  apple.com ", .valid("apple.com")),
    ("http://example.com", .valid("example.com")),
    ("exa mple.com", .notFullAddress),
    ("münchen.de", .valid("xn--mnchen-3ya.de")),
] as [(String, Expected)])
private func hostEntriesAreValidatedBeforeRunning(text: String, expected: Expected) {
    let problem = HostInput.problem(with: text)
    switch expected {
    case .valid(let host):
        #expect(problem == nil, "\(text)")
        #expect((try? HostInput(text))?.host == host, "\(text)")
    case .notFullAddress:
        guard case .invalidHost? = problem else {
            Issue.record("Expected invalidHost for \(text), got \(String(describing: problem))")
            return
        }
        #expect(problem?.errorDescription == "Enter a full address, like apple.com.")
    case .local:
        guard case .localHost? = problem else {
            Issue.record("Expected localHost for \(text), got \(String(describing: problem))")
            return
        }
    }
}

@Test func theHTTPSInspectorRefusesHTTPBeforeRunning() {
    #expect(HTTPInspector.problem(with: "http://example.com") == .insecureHTTP)
    #expect(HTTPInspector.problem(with: "https://apple.com/path") == nil)
    #expect(HTTPInspector.problem(with: "apple.com") == nil)
    #expect(HTTPInspector.problem(with: "münchen.de") == nil)
    #expect(HTTPInspector.problem(with: "https://hello") == .invalidHost("hello"))
    #expect(HTTPInspector.problem(with: "https://192.168.1.1") == .localHost("192.168.1.1"))
}
