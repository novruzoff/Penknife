import Foundation
import PenknifeCore

/// The share-sheet and intent entry point for Network Tools.
///
/// Nothing is contacted until the user taps Run on a screen, or runs an
/// intent; this engine is only called then. Only the host the user typed
/// or shared is contacted.
public struct NetworkToolsEngine: ToolEngine {
    public static let descriptor = ToolDescriptor(
        id: "networkTools",
        title: LocalizedStringResource("Network Tools", bundle: .module),
        summary: LocalizedStringResource("Inspect HTTPS sites, look up DNS and check connections.", bundle: .module),
        systemImage: "network",
        category: .network,
        tier: .free,
        hasInAppScreen: true,
        share: ShareCapability(acceptedKinds: [.url, .text], maxItems: 1, weight: .light),
        hasAppIntent: false
    )

    let inspector: HTTPInspector
    let lookup: DNSLookup

    public init() {
        self.init(inspector: HTTPInspector(), lookup: DNSLookup())
    }

    init(inspector: HTTPInspector, lookup: DNSLookup) {
        self.inspector = inspector
        self.lookup = lookup
    }

    /// A link is inspected over HTTPS; text is read as a host name and
    /// its DNS records are looked up. The report is returned as text.
    @concurrent
    public func run(_ inputs: [ToolInput], options: ToolOptions, context: ToolContext) async throws -> ToolOutput {
        guard inputs.count == 1, let input = inputs.first else { throw NetworkToolsError.failed(String(localized: "Network Tools needs one link or host name.", bundle: .module)) }
        switch input {
        case .url(let url):
            return .text(try await inspector.inspect(url.absoluteString).report)
        case .text(let text):
            let host = try HostInput(text)
            let results = try await lookup.lookUp(host, types: DNSRecordType.allCases)
            return .text(DNSLookup.report(host: host.host, results: results))
        default:
            throw NetworkToolsError.failed(String(localized: "Network Tools accepts a link or a host name.", bundle: .module))
        }
    }
}
