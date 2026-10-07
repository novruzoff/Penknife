/// A unique, stable identifier for a tool.
///
/// Tool IDs are plain strings so they can be stored in job-handoff files,
/// App Intents metadata, and URL schemes without conversion.
public struct ToolID: RawRepresentable, Hashable, Sendable, Codable,
    ExpressibleByStringLiteral
{
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.rawValue = value
    }
}
