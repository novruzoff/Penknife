import NetworkTools
import PenknifeCore
import PenknifeIntents
import AppIntents
import Foundation

/// The record types, as a Shortcuts parameter. App Intents needs the enum
/// declared in this module, so it mirrors ``DNSRecordType``.
public enum DNSRecordTypeChoice: String, AppEnum {
    case a, aaaa, cname, mx, txt, ns

    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Record Type"
    public static let caseDisplayRepresentations: [DNSRecordTypeChoice: DisplayRepresentation] = [
        .a: "A", .aaaa: "AAAA", .cname: "CNAME", .mx: "MX", .txt: "TXT", .ns: "NS",
    ]

    var recordType: DNSRecordType {
        switch self {
        case .a: .a
        case .aaaa: .aaaa
        case .cname: .cname
        case .mx: .mx
        case .txt: .txt
        case .ns: .ns
        }
    }

    init(_ type: DNSRecordType) {
        switch type {
        case .a: self = .a
        case .aaaa: self = .aaaa
        case .cname: self = .cname
        case .mx: self = .mx
        case .txt: self = .txt
        case .ns: self = .ns
        }
    }
}

/// Looks up one type of DNS record for a host.
public struct LookUpDNSIntent: AppIntent {
    public static let title: LocalizedStringResource = "Look Up DNS"
    public static let description = IntentDescription("Looks up DNS records for a host name. Only that name is queried; local network names are refused.")
    public static let supportedModes: IntentModes = .background

    @Parameter(title: "Host", description: "For example example.com.")
    public var host: String

    @Parameter(title: "Record Type", default: .a)
    public var type: DNSRecordTypeChoice

    /// The resolver; tests pass a fake.
    var lookup = DNSLookup()

    public init() {}

    init(host: String, type: DNSRecordType, lookup: DNSLookup) {
        self.host = host
        self.type = DNSRecordTypeChoice(type)
        self.lookup = lookup
    }

    public func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let input = try HostInput(host)
        let results = try await lookup.lookUp(input, types: [type.recordType])
        return .result(value: DNSLookup.report(host: input.host, results: results))
    }
}

