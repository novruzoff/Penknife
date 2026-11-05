import Foundation
import Network

/// Opens TCP connections and times them. The real one is
/// ``NetworkTCPConnector``; tests pass a fake.
public protocol TCPConnecting: Sendable {
    /// How long a TCP connection to `address` took to become ready. The
    /// connection is closed straight away.
    func connectTime(to address: IPAddress, port: UInt16, timeout: Duration) async throws(NetworkToolsError) -> Duration
}

/// The result of several TCP connection samples.
public struct TCPLatencyResult: Sendable, Equatable {
    public let host: String
    public let address: IPAddress
    public let port: UInt16
    /// Each sample's time, or `nil` when that sample failed.
    public let samples: [Duration?]

    var successes: [Duration] { samples.compactMap(\.self) }
    public var minimum: Duration? { successes.min() }
    public var maximum: Duration? { successes.max() }
    public var average: Duration? {
        let values = successes
        guard !values.isEmpty else { return nil }
        return values.reduce(.zero, +) / values.count
    }
    public var failures: Int { samples.filter { $0 == nil }.count }

    /// Milliseconds with one decimal, e.g. "23.4 ms".
    public static func milliseconds(_ duration: Duration) -> String {
        let (seconds, attoseconds) = duration.components
        let ms = Double(seconds) * 1000 + Double(attoseconds) / 1e15
        return ms.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "en_US_POSIX"))) + " ms"
    }

    public var report: String {
        var lines = ["\(String(localized: "TCP latency to")) \(host) (\(address)) \(String(localized: "port")) \(port)"]
        for (index, sample) in samples.enumerated() {
            lines.append("\(index + 1): " + (sample.map(Self.milliseconds) ?? String(localized: "failed", bundle: .module)))
        }
        if let minimum, let average, let maximum {
            lines.append("min \(Self.milliseconds(minimum)), avg \(Self.milliseconds(average)), max \(Self.milliseconds(maximum))")
        }
        return lines.joined(separator: "\n")
    }
}

/// Times how long TCP connections to a host take, several times.
///
/// This is not ping: iOS apps cannot send ICMP echo requests, so Penknife
/// measures the TCP handshake to a port instead, which includes the
/// network round trip plus the server's accept time.
public struct TCPLatency: Sendable {
    let resolver: any HostResolving
    let connector: any TCPConnecting

    public static let sampleCount = 5
    public static let timeout: Duration = .seconds(5)

    public init(resolver: any HostResolving = SystemHostResolver(), connector: any TCPConnecting = NetworkTCPConnector()) {
        self.resolver = resolver
        self.connector = connector
    }

    /// Connects `samples` times to the host's first address, one after
    /// another. Failed samples are counted; when every sample fails, the
    /// first failure is thrown.
    public func measure(_ host: HostInput, port: Int, samples: Int = sampleCount) async throws(NetworkToolsError) -> TCPLatencyResult {
        guard (1...65_535).contains(port) else { throw .invalidPort }
        let addresses = try await internetAddresses(of: host, resolver: resolver)
        let address = addresses[0]
        var times: [Duration?] = []
        var firstError: NetworkToolsError?
        for _ in 0..<max(1, samples) {
            if Task.isCancelled { throw .failed(String(localized: "Cancelled.", bundle: .module)) }
            do {
                times.append(try await connector.connectTime(to: address, port: UInt16(port), timeout: Self.timeout))
            } catch {
                firstError = firstError ?? error
                times.append(nil)
            }
        }
        if times.allSatisfy({ $0 == nil }), let firstError { throw firstError }
        return TCPLatencyResult(host: host.host, address: address, port: UInt16(port), samples: times)
    }
}

/// TCP connections with `NWConnection` (Network framework), to an IP
/// address already checked by ``AddressPolicy``.
public struct NetworkTCPConnector: TCPConnecting {
    public init() {}

    public func connectTime(to address: IPAddress, port: UInt16, timeout: Duration) async throws(NetworkToolsError) -> Duration {
        let host: NWEndpoint.Host
        switch address {
        case .v4(let bytes): host = .ipv4(IPv4Address(Data(bytes))!)
        case .v6(let bytes): host = .ipv6(IPv6Address(Data(bytes))!)
        }
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { throw .invalidPort }
        let connection = NWConnection(host: host, port: nwPort, using: .tcp)
        let attempt = ConnectionAttempt(connection: connection)
        let result = await withTaskCancellationHandler {
            await attempt.run(timeout: timeout)
        } onCancel: {
            attempt.stop(.failure(.failed(String(localized: "Cancelled.", bundle: .module))))
        }
        return try result.get()
    }
}

/// One timed connection: ends at `.ready`, on failure, or at the timeout.
private final class ConnectionAttempt: @unchecked Sendable {
    // All mutable state is used only on `queue`.
    private let queue = DispatchQueue(label: "penknife.tcp")
    private let connection: NWConnection
    private var continuation: CheckedContinuation<Result<Duration, NetworkToolsError>, Never>?
    private let clock = ContinuousClock()
    private var start: ContinuousClock.Instant?

    init(connection: NWConnection) {
        self.connection = connection
    }

    func run(timeout: Duration) async -> Result<Duration, NetworkToolsError> {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                self.continuation = continuation
                connection.stateUpdateHandler = { [weak self] state in self?.handle(state) }
                start = clock.now
                connection.start(queue: queue)
                let seconds = Double(timeout.components.seconds) + Double(timeout.components.attoseconds) / 1e18
                queue.asyncAfter(deadline: .now() + seconds) { [weak self] in self?.finish(.failure(.timedOut)) }
            }
        }
    }

    func stop(_ result: Result<Duration, NetworkToolsError>) {
        queue.async { self.finish(result) }
    }

    private func handle(_ state: NWConnection.State) {
        switch state {
        case .ready:
            finish(.success(start.map { clock.now - $0 } ?? .zero))
        case .failed(let error), .waiting(let error):
            // Waiting means no route right now; for a timing tool that is
            // a failure, not a reason to keep trying.
            finish(.failure(Self.map(error)))
        default:
            break
        }
    }

    private func finish(_ result: Result<Duration, NetworkToolsError>) {
        guard let continuation else { return }
        self.continuation = nil
        connection.stateUpdateHandler = nil
        connection.cancel()
        continuation.resume(returning: result)
    }

    private static func map(_ error: NWError) -> NetworkToolsError {
        switch error {
        case .posix(.ECONNREFUSED): .connectionRefused
        case .posix(.ETIMEDOUT): .timedOut
        case .posix(.ENETUNREACH), .posix(.ENETDOWN), .posix(.EHOSTUNREACH): .offline
        default: .failed(error.localizedDescription)
        }
    }
}
