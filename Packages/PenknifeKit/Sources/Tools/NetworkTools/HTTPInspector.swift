import Foundation
import Security
import Synchronization

/// Finds the addresses of a host name. The real one is
/// ``SystemHostResolver``; tests pass a fake.
public protocol HostResolving: Sendable {
    func addresses(of host: String) async throws(NetworkToolsError) -> [IPAddress]
}

/// Resolves names with `getaddrinfo`, which uses the system resolver and
/// never multicast for internet names.
public struct SystemHostResolver: HostResolving {
    public init() {}

    public func addresses(of host: String) async throws(NetworkToolsError) -> [IPAddress] {
        if let literal = IPAddress(host) { return [literal] }
        let result = await Self.lookUp(host)
        return try result.get()
    }

    @concurrent
    static func lookUp(_ host: String) async -> Result<[IPAddress], NetworkToolsError> {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var list: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(host, nil, &hints, &list)
        defer { if let list { freeaddrinfo(list) } }
        guard status == 0 else {
            return .failure(status == EAI_NONAME ? .nameNotFound(host) : .failed(String(localized: "The address of \"\(host)\" could not be found.", bundle: .module)))
        }
        var addresses: [IPAddress] = []
        var cursor = list
        while let entry = cursor?.pointee {
            if entry.ai_family == AF_INET, let raw = entry.ai_addr {
                let address = raw.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
                addresses.append(.v4(withUnsafeBytes(of: address) { Array($0) }))
            } else if entry.ai_family == AF_INET6, let raw = entry.ai_addr {
                let address = raw.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee.sin6_addr }
                addresses.append(.v6(withUnsafeBytes(of: address) { Array($0) }))
            }
            cursor = entry.ai_next
        }
        var seen: Set<IPAddress> = []
        return .success(addresses.filter { seen.insert($0).inserted })
    }
}

/// The internet addresses of `host`, refusing hosts with any address on
/// the local network (see ``AddressPolicy``).
func internetAddresses(of host: HostInput, resolver: any HostResolving) async throws(NetworkToolsError) -> [IPAddress] {
    let addresses = try await resolver.addresses(of: host.host)
    guard !addresses.isEmpty else { throw .nameNotFound(host.host) }
    guard addresses.allSatisfy(AddressPolicy.isInternet) else { throw .localHost(host.host) }
    return addresses
}

/// What one HTTPS request showed.
public struct HTTPInspection: Sendable, Equatable {
    /// One redirect: the response that sent the request elsewhere.
    public struct Hop: Sendable, Equatable {
        public let url: URL
        public let statusCode: Int
        public let location: URL
    }

    /// Times from the final request, in seconds.
    public struct Timing: Sendable, Equatable {
        public let dns: Double?
        public let connect: Double?
        public let tls: Double?
        /// From sending the request to the first byte of the response.
        public let firstByte: Double?
        /// From the start to the first byte of the final response.
        public let total: Double?
    }

    public let requestedURL: URL
    public let finalURL: URL
    public let statusCode: Int
    public let redirects: [Hop]
    /// Header names and values, sorted by name.
    public let headers: [Header]
    public let timing: Timing?
    /// E.g. "TLS 1.3".
    public let tlsVersion: String?
    /// The server's chain, leaf first.
    public let certificates: [CertificateInfo]

    public struct Header: Sendable, Equatable {
        public let name: String
        public let value: String
    }

    /// Everything as copyable text.
    public var report: String {
        var lines = ["\(String(localized: "HTTP inspection of")) \(requestedURL.absoluteString)"]
        for hop in redirects {
            lines.append("\(hop.statusCode) \(hop.url.absoluteString) → \(hop.location.absoluteString)")
        }
        lines.append("\(String(localized: "Status")): \(statusCode) \(HTTPURLResponse.localizedString(forStatusCode: statusCode))")
        lines.append("URL: \(finalURL.absoluteString)")
        if let tlsVersion { lines.append("TLS: \(tlsVersion)") }
        if let timing {
            func ms(_ value: Double?) -> String { value.map { String(format: "%.0f ms", $0 * 1000) } ?? "—" }
            lines.append("\(String(localized: "Timing")): DNS \(ms(timing.dns)), \(String(localized: "connect")) \(ms(timing.connect)), TLS \(ms(timing.tls)), \(String(localized: "first byte")) \(ms(timing.firstByte)), \(String(localized: "total")) \(ms(timing.total))")
        }
        lines.append("")
        lines.append(String(localized: "Headers", bundle: .module))
        lines += headers.map { "\($0.name): \($0.value)" }
        for (index, certificate) in certificates.enumerated() {
            lines.append("")
            lines.append("\(String(localized: "Certificate")) \(index + 1)")
            lines.append("\(String(localized: "Subject")): \(certificate.subject)")
            lines.append("\(String(localized: "Issuer")): \(certificate.issuer)")
            if let from = certificate.notBefore, let to = certificate.notAfter {
                lines.append("\(String(localized: "Valid")): \(from.formatted(date: .abbreviated, time: .omitted)) – \(to.formatted(date: .abbreviated, time: .omitted))")
            }
            if !certificate.alternativeNames.isEmpty {
                lines.append("SAN: \(certificate.alternativeNames.joined(separator: ", "))")
            }
        }
        return lines.joined(separator: "\n")
    }
}

/// Inspects one HTTPS address: status, redirects, headers, timing and the
/// TLS certificate chain.
///
/// - Only `https` is used. App Transport Security stays at its defaults,
///   so plain `http` is refused with an explanation rather than allowed.
/// - Trust is left to the system (`performDefaultHandling`); the chain is
///   only read for display, with `SecTrustCopyCertificateChain`
///   (SecTrust.h).
/// - The request stops once the headers arrive, so a large file is never
///   downloaded.
/// - Each inspection uses its own ephemeral session: no cookies, cache or
///   credentials are kept.
public struct HTTPInspector: Sendable {
    let resolver: any HostResolving
    /// Builds the session configuration; tests add a stub protocol.
    let configuration: @Sendable () -> URLSessionConfiguration

    public static let timeout: TimeInterval = 15
    public static let maxRedirects = 10

    public init(resolver: any HostResolving = SystemHostResolver(), configuration: (@Sendable () -> URLSessionConfiguration)? = nil) {
        self.resolver = resolver
        self.configuration = configuration ?? { .ephemeral }
    }

    /// The `https` URL for typed text: "example.com" becomes
    /// "https://example.com".
    public static func url(from text: String) throws(NetworkToolsError) -> URL {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw .emptyHost }
        let withScheme = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let url = URL(string: withScheme), let scheme = url.scheme?.lowercased() else { throw .invalidHost(trimmed) }
        if scheme == "http" { throw .insecureHTTP }
        guard scheme == "https", url.host() != nil else { throw .invalidHost(trimmed) }
        return url
    }

    /// Why `text` can't be inspected, or `nil` when it can: an http://
    /// address, or a host that isn't a full internet address. Screens call
    /// it as the user types, before Run.
    public static func problem(with text: String) -> NetworkToolsError? {
        do {
            let url = try url(from: text)
            _ = try HostInput(url.host() ?? "")
            return nil
        } catch {
            return error
        }
    }

    public func inspect(_ text: String) async throws(NetworkToolsError) -> HTTPInspection {
        let url = try Self.url(from: text)
        let host = try HostInput(url.host() ?? "")
        _ = try await internetAddresses(of: host, resolver: resolver)

        let config = configuration()
        config.timeoutIntervalForRequest = Self.timeout
        config.timeoutIntervalForResource = Self.timeout * 2
        config.waitsForConnectivity = false
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        let recorder = InspectionRecorder(resolver: resolver)
        let response: URLResponse
        do {
            let (bytes, received) = try await session.bytes(for: request, delegate: recorder)
            response = received
            // Only the headers are needed.
            bytes.task.cancel()
        } catch {
            if let problem = recorder.redirectProblem { throw problem }
            throw Self.map(error, certificates: recorder.certificates)
        }
        if let problem = recorder.redirectProblem { throw problem }
        guard let http = response as? HTTPURLResponse else { throw .failed(String(localized: "The server's answer wasn't HTTP.", bundle: .module)) }

        let metrics = await recorder.waitForMetrics(seconds: 2)
        let headers = http.allHeaderFields
            .compactMap { key, value -> HTTPInspection.Header? in
                guard let name = key as? String else { return nil }
                return HTTPInspection.Header(name: name, value: "\(value)")
            }
            .sorted { $0.name.lowercased() < $1.name.lowercased() }

        return HTTPInspection(
            requestedURL: url,
            finalURL: http.url ?? url,
            statusCode: http.statusCode,
            redirects: recorder.hops,
            headers: headers,
            timing: metrics.flatMap(Self.timing),
            tlsVersion: metrics.flatMap(Self.tlsVersion),
            certificates: recorder.certificates
        )
    }

    static func timing(_ metrics: URLSessionTaskMetrics) -> HTTPInspection.Timing? {
        guard let transaction = metrics.transactionMetrics.last(where: { $0.resourceFetchType == .networkLoad }) ?? metrics.transactionMetrics.last else {
            return nil
        }
        func span(_ start: Date?, _ end: Date?) -> Double? {
            guard let start, let end else { return nil }
            return end.timeIntervalSince(start)
        }
        let first = metrics.transactionMetrics.first?.fetchStartDate
        return HTTPInspection.Timing(
            dns: span(transaction.domainLookupStartDate, transaction.domainLookupEndDate),
            connect: span(transaction.connectStartDate, transaction.connectEndDate),
            tls: span(transaction.secureConnectionStartDate, transaction.secureConnectionEndDate),
            firstByte: span(transaction.requestStartDate, transaction.responseStartDate),
            total: span(first, transaction.responseStartDate)
        )
    }

    static func tlsVersion(_ metrics: URLSessionTaskMetrics) -> String? {
        guard let version = metrics.transactionMetrics.last?.negotiatedTLSProtocolVersion else { return nil }
        switch version {
        case .TLSv13: return "TLS 1.3"
        case .TLSv12: return "TLS 1.2"
        case .TLSv11: return "TLS 1.1"
        case .TLSv10: return "TLS 1.0"
        default: return nil
        }
    }

    static func map(_ error: any Error, certificates: [CertificateInfo]) -> NetworkToolsError {
        guard let urlError = error as? URLError else { return .failed(error.localizedDescription) }
        switch urlError.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
            return .offline
        case .timedOut:
            return .timedOut
        case .cannotFindHost, .dnsLookupFailed:
            return .nameNotFound(urlError.failingURL?.host() ?? "")
        case .cannotConnectToHost:
            return .connectionRefused
        case .appTransportSecurityRequiresSecureConnection:
            return .insecureHTTP
        case .httpTooManyRedirects:
            return .tooManyRedirects
        case .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot,
             .serverCertificateNotYetValid, .secureConnectionFailed, .clientCertificateRejected:
            return .untrustedCertificate(urlError.localizedDescription)
        case .cancelled:
            return .failed(String(localized: "Cancelled.", bundle: .module))
        default:
            return .failed(urlError.localizedDescription)
        }
    }
}

/// Collects what a request's delegate callbacks report.
private final class InspectionRecorder: NSObject, URLSessionTaskDelegate, Sendable {
    private struct State {
        var hops: [HTTPInspection.Hop] = []
        var certificates: [CertificateInfo] = []
        var metrics: URLSessionTaskMetrics?
        var redirectProblem: NetworkToolsError?
        var waiter: CheckedContinuation<URLSessionTaskMetrics?, Never>?
    }
    private let state = Mutex(State())
    /// Checks each redirect's host as the first request's was.
    private let resolver: any HostResolving

    init(resolver: any HostResolving) {
        self.resolver = resolver
    }

    var hops: [HTTPInspection.Hop] { state.withLock { $0.hops } }
    var certificates: [CertificateInfo] { state.withLock { $0.certificates } }
    var redirectProblem: NetworkToolsError? { state.withLock { $0.redirectProblem } }

    // Completion-handler forms: the async forms of these two delegate
    // methods crash the Swift 6.4.2 compiler while it emits their
    // Objective-C thunks.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        guard let next = nextRequest(after: response, request: request) else {
            completionHandler(nil)
            return
        }
        // A redirect goes only where a typed address could: a host on the
        // internet, never a local name or an address on the local network.
        let resolver = self.resolver
        let target = next.url?.host() ?? ""
        Task {
            do {
                _ = try await internetAddresses(of: try HostInput(target), resolver: resolver)
                completionHandler(next)
            } catch {
                let problem = (error as? NetworkToolsError) ?? .localHost(target)
                state.withLock { $0.redirectProblem = problem }
                completionHandler(nil)
            }
        }
    }

    private func nextRequest(after response: HTTPURLResponse, request: URLRequest) -> URLRequest? {
        state.withLock { state in
            guard let from = response.url, let to = request.url else { return nil }
            state.hops.append(HTTPInspection.Hop(url: from, statusCode: response.statusCode, location: to))
            if to.scheme?.lowercased() != "https" {
                state.redirectProblem = .redirectToHTTP(to.absoluteString)
                return nil
            }
            if state.hops.count > HTTPInspector.maxRedirects {
                state.redirectProblem = .tooManyRedirects
                return nil
            }
            return request
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            let chain = (SecTrustCopyCertificateChain(trust) as? [SecCertificate]) ?? []
            let infos = chain.map(CertificateInfo.init)
            state.withLock { $0.certificates = infos }
        }
        // The system decides trust exactly as it would without Penknife.
        completionHandler(.performDefaultHandling, nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        let waiter = state.withLock { state -> CheckedContinuation<URLSessionTaskMetrics?, Never>? in
            state.metrics = metrics
            defer { state.waiter = nil }
            return state.waiter
        }
        waiter?.resume(returning: metrics)
    }

    /// The task's metrics, waiting up to `seconds` for them to arrive.
    func waitForMetrics(seconds: Double) async -> URLSessionTaskMetrics? {
        await withCheckedContinuation { continuation in
            let ready = state.withLock { state -> URLSessionTaskMetrics?? in
                if let metrics = state.metrics { return .some(metrics) }
                state.waiter = continuation
                return nil
            }
            if let ready {
                continuation.resume(returning: ready)
                return
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { [self] in
                let waiter = state.withLock { state -> CheckedContinuation<URLSessionTaskMetrics?, Never>? in
                    defer { state.waiter = nil }
                    return state.waiter
                }
                waiter?.resume(returning: nil)
            }
        }
    }
}
