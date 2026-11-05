import dnssd
import Foundation

/// The DNS record types DNS Lookup offers.
public enum DNSRecordType: String, Sendable, CaseIterable, Codable {
    case a = "A"
    case aaaa = "AAAA"
    case cname = "CNAME"
    case mx = "MX"
    case txt = "TXT"
    case ns = "NS"

    /// The type number (RFC 1035, RFC 3596), as dns_sd.h names it.
    var code: UInt16 {
        switch self {
        case .a: UInt16(kDNSServiceType_A)
        case .aaaa: UInt16(kDNSServiceType_AAAA)
        case .cname: UInt16(kDNSServiceType_CNAME)
        case .mx: UInt16(kDNSServiceType_MX)
        case .txt: UInt16(kDNSServiceType_TXT)
        case .ns: UInt16(kDNSServiceType_NS)
        }
    }
}

/// One answer: its value as text and its time to live.
public struct DNSRecord: Sendable, Equatable {
    public let type: DNSRecordType
    /// E.g. "93.184.215.14", "10 mail.example.com", "\"v=spf1 -all\"".
    public let value: String
    public let ttl: UInt32
}

/// The raw answer to one query: record data as the resolver returns it.
public struct RawDNSAnswer: Sendable, Equatable {
    public let data: [UInt8]
    public let ttl: UInt32

    public init(data: [UInt8], ttl: UInt32) {
        self.data = data
        self.ttl = ttl
    }
}

/// Asks the system resolver for records. The real one is
/// ``SystemDNSQuerier``; tests pass a fake, so no network is used.
public protocol DNSQuerying: Sendable {
    /// The answers for `name` and `type`; an empty array when the name
    /// exists but has no such records.
    func query(_ name: String, type: DNSRecordType, timeout: Duration) async throws(NetworkToolsError) -> [RawDNSAnswer]
}

/// Looks up DNS records and turns their data into text.
public struct DNSLookup: Sendable {
    let querier: any DNSQuerying
    public static let timeout: Duration = .seconds(10)

    public init(querier: any DNSQuerying = SystemDNSQuerier()) {
        self.querier = querier
    }

    /// The records of each type for `host`, in the order of `types`. A
    /// type with no records gives an empty list; a missing name throws.
    public func lookUp(_ host: HostInput, types: [DNSRecordType]) async throws(NetworkToolsError) -> [(DNSRecordType, [DNSRecord])] {
        var results: [(DNSRecordType, [DNSRecord])] = []
        for type in types {
            if Task.isCancelled { throw .failed(String(localized: "Cancelled.", bundle: .module)) }
            let answers: [RawDNSAnswer]
            do {
                answers = try await querier.query(host.host, type: type, timeout: Self.timeout)
            } catch .nameNotFound {
                throw .nameNotFound(host.host)
            }
            let records = answers.compactMap { answer in
                DNSRecordParser.value(of: answer.data, type: type).map { DNSRecord(type: type, value: $0, ttl: answer.ttl) }
            }
            results.append((type, records))
        }
        return results
    }

    /// The results as copyable text.
    public static func report(host: String, results: [(DNSRecordType, [DNSRecord])]) -> String {
        var lines = [String(localized: "DNS records for \(host)", bundle: .module)]
        for (type, records) in results {
            if records.isEmpty {
                lines.append("\(type.rawValue): " + String(localized: "none", bundle: .module))
            }
            for record in records {
                lines.append("\(type.rawValue) \(record.value) (TTL \(record.ttl))")
            }
        }
        return lines.joined(separator: "\n")
    }
}

/// Reads record data in DNS wire format (RFC 1035 section 3.3).
public enum DNSRecordParser {
    public static func value(of data: [UInt8], type: DNSRecordType) -> String? {
        switch type {
        case .a:
            guard data.count == 4 else { return nil }
            return IPAddress.v4(data).description
        case .aaaa:
            guard data.count == 16 else { return nil }
            return IPAddress.v6(data).description
        case .cname, .ns:
            var offset = 0
            return name(in: data, offset: &offset)
        case .mx:
            guard data.count >= 3 else { return nil }
            let preference = UInt16(data[0]) << 8 | UInt16(data[1])
            var offset = 2
            guard let exchange = name(in: data, offset: &offset) else { return nil }
            return "\(preference) \(exchange)"
        case .txt:
            var strings: [String] = []
            var offset = 0
            while offset < data.count {
                let length = Int(data[offset])
                offset += 1
                guard offset + length <= data.count else { return nil }
                strings.append("\"" + String(decoding: data[offset..<offset + length], as: UTF8.self) + "\"")
                offset += length
            }
            return strings.joined(separator: " ")
        }
    }

    /// A domain name of length-prefixed labels ending in a zero byte.
    /// Compression pointers do not occur: the resolver hands record data
    /// with names already expanded.
    static func name(in data: [UInt8], offset: inout Int) -> String? {
        var labels: [String] = []
        while offset < data.count {
            let length = Int(data[offset])
            offset += 1
            if length == 0 { return labels.isEmpty ? "." : labels.joined(separator: ".") }
            guard length < 64, offset + length <= data.count else { return nil }
            labels.append(String(decoding: data[offset..<offset + length], as: UTF8.self))
            offset += length
        }
        return nil
    }
}

/// DNS queries through the system resolver with `DNSServiceQueryRecord`
/// (dns_sd.h), the public API for record types beyond addresses.
///
/// Only unicast names are queried: `.local` names, which would use
/// multicast DNS on the local network, are refused by ``HostInput``.
public struct SystemDNSQuerier: DNSQuerying {
    public init() {}

    public func query(_ name: String, type: DNSRecordType, timeout: Duration) async throws(NetworkToolsError) -> [RawDNSAnswer] {
        let query = DNSQuery()
        let result = await withTaskCancellationHandler {
            await query.run(name: name, type: type.code, timeout: timeout)
        } onCancel: {
            query.cancel()
        }
        return try result.get()
    }
}

/// One `DNSServiceQueryRecord` call, from start to its last answer.
///
/// Answers arrive on a private queue; the query ends at the first answer
/// without `kDNSServiceFlagsMoreComing`, on an error, on cancellation, or
/// after the timeout.
private final class DNSQuery: @unchecked Sendable {
    // All mutable state is used only on `queue`.
    private let queue = DispatchQueue(label: "penknife.dns")
    private var reference: DNSServiceRef?
    private var answers: [RawDNSAnswer] = []
    private var requestedType: UInt16 = 0
    private var continuation: CheckedContinuation<Result<[RawDNSAnswer], NetworkToolsError>, Never>?

    func run(name: String, type: UInt16, timeout: Duration) async -> Result<[RawDNSAnswer], NetworkToolsError> {
        await withCheckedContinuation { continuation in
            queue.async {
                self.continuation = continuation
                self.start(name: name, type: type)
                self.queue.asyncAfter(deadline: .now() + .milliseconds(Int(timeout.components.seconds * 1000))) {
                    self.finish(.failure(.timedOut))
                }
            }
        }
    }

    func cancel() {
        queue.async { self.finish(.failure(.failed(String(localized: "Cancelled.", bundle: .module)))) }
    }

    private func start(name: String, type: UInt16) {
        let context = Unmanaged.passUnretained(self).toOpaque()
        let flags = DNSServiceFlags(kDNSServiceFlagsTimeout | kDNSServiceFlagsReturnIntermediates)
        // ReturnIntermediates also delivers "no such record" answers, so
        // a type with no records ends at once instead of timing out; it
        // delivers CNAMEs followed on the way too, which `receive` skips.
        let error = DNSServiceQueryRecord(&reference, flags, 0, name, type, UInt16(kDNSServiceClass_IN), { _, flags, _, error, _, rrtype, _, length, rdata, ttl, context in
            guard let context else { return }
            let query = Unmanaged<DNSQuery>.fromOpaque(context).takeUnretainedValue()
            let bytes = rdata.map { Array(UnsafeRawBufferPointer(start: $0, count: Int(length))) } ?? []
            query.receive(flags: flags, error: error, type: rrtype, data: bytes, ttl: ttl)
        }, context)
        requestedType = type
        guard Int(error) == kDNSServiceErr_NoError, let reference else {
            finish(.failure(Self.map(error)))
            return
        }
        DNSServiceSetDispatchQueue(reference, queue)
    }

    /// Called on `queue` for each answer.
    private func receive(flags: DNSServiceFlags, error: DNSServiceErrorType, type: UInt16, data: [UInt8], ttl: UInt32) {
        switch Int(error) {
        case kDNSServiceErr_NoError:
            // Answers of the asked type being added (not removed).
            if flags & DNSServiceFlags(kDNSServiceFlagsAdd) != 0, type == requestedType, !data.isEmpty {
                answers.append(RawDNSAnswer(data: data, ttl: ttl))
            }
            if flags & DNSServiceFlags(kDNSServiceFlagsMoreComing) == 0 {
                finish(.success(answers))
            }
        case kDNSServiceErr_NoSuchRecord:
            // The name exists without records of this type; any answers
            // already received still count.
            if flags & DNSServiceFlags(kDNSServiceFlagsMoreComing) == 0 { finish(.success(answers)) }
        default:
            finish(.failure(Self.map(error)))
        }
    }

    private func finish(_ result: Result<[RawDNSAnswer], NetworkToolsError>) {
        guard let continuation else { return }
        self.continuation = nil
        if let reference {
            DNSServiceRefDeallocate(reference)
            self.reference = nil
        }
        continuation.resume(returning: result)
    }

    private static func map(_ error: DNSServiceErrorType) -> NetworkToolsError {
        switch Int(error) {
        case kDNSServiceErr_NoSuchName: .nameNotFound("")
        case kDNSServiceErr_Timeout: .timedOut
        case kDNSServiceErr_Refused, kDNSServiceErr_ServiceNotRunning: .offline
        default: .failed(String(localized: "The DNS lookup failed (error \(error)).", bundle: .module))
        }
    }
}
