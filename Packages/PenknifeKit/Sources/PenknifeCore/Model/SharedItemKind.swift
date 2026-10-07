/// The kind of item received from the share sheet or another source.
///
/// Each case maps to one broad content category that tools can declare
/// support for in their ``ShareCapability/acceptedKinds``.
public enum SharedItemKind: String, Sendable, Codable, CaseIterable {
    case url
    case text
    case image
    case pdf
    case movie
}
