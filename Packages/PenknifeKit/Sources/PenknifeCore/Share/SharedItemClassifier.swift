import UniformTypeIdentifiers

/// Maps the type identifiers registered by a shared item to a
/// ``SharedItemKind``.
///
/// A single shared item often registers several representations, e.g. a
/// Safari link registers both a URL and plain text. The classifier picks
/// the most specific kind: movie, PDF, image, web URL, then plain text.
public enum SharedItemClassifier {
    /// Returns the most specific kind matching any of the given type
    /// identifiers, or `nil` when none is recognized.
    ///
    /// Only web URLs count as ``SharedItemKind/url``; file URLs are not
    /// links and do not match that kind.
    public static func kind(forTypeIdentifiers identifiers: [String]) -> SharedItemKind? {
        let types = identifiers.compactMap { UTType($0) }

        func contains(where predicate: (UTType) -> Bool) -> Bool {
            types.contains(where: predicate)
        }

        if contains(where: { $0.conforms(to: .movie) }) { return .movie }
        if contains(where: { $0.conforms(to: .pdf) }) { return .pdf }
        if contains(where: { $0.conforms(to: .image) }) { return .image }
        if contains(where: isWebURL) { return .url }
        if contains(where: { $0.conforms(to: .plainText) }) { return .text }
        return nil
    }

    /// Whether the type is a URL that is not a file URL.
    public static func isWebURL(_ type: UTType) -> Bool {
        type.conforms(to: .url) && !type.conforms(to: .fileURL)
    }
}
