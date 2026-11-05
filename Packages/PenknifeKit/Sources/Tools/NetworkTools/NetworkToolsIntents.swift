import AppIntents
import Foundation

extension DNSRecordType: AppEnum {
    public static var typeDisplayRepresentation: TypeDisplayRepresentation { "Record Type" }
    public static var caseDisplayRepresentations: [DNSRecordType: DisplayRepresentation] {
        [.a: "A", .aaaa: "AAAA", .cname: "CNAME", .mx: "MX", .txt: "TXT", .ns: "NS"]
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
    public var type: DNSRecordType

    /// The resolver; tests pass a fake.
    var lookup = DNSLookup()

    public init() {}

    init(host: String, type: DNSRecordType, lookup: DNSLookup) {
        self.host = host
        self.type = type
        self.lookup = lookup
    }

    public func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let input = try HostInput(host)
        let results = try await lookup.lookUp(input, types: [type])
        return .result(value: DNSLookup.report(host: input.host, results: results))
    }
}

public struct NetworkToolsIntentsPackage: AppIntentsPackage {}
