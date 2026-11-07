import Foundation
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

    /// Decides which attachments of a share to use, given the kind of each
    /// attachment in order (`nil` for an unrecognized attachment).
    ///
    /// - If any attachment is a web URL, only the URLs are used, because
    ///   apps often share a link together with its page title or a
    ///   preview image.
    /// - Otherwise, if any attachment is an image, only the images are
    ///   used, so a caption shared with photos is ignored.
    /// - Otherwise, if any attachment is text, the text is used.
    /// - Otherwise, if any attachment is a PDF, the PDFs are used.
    /// - Otherwise, if any attachment is a movie, the movies are used.
    /// - Otherwise the share is unsupported and the result is `nil`.
    ///
    /// PDFs and movies come last so that every share holding a link, an
    /// image or text is selected exactly as before they were supported.
    /// Unrecognized attachments are never selected.
    public static func selection(forAttachmentKinds kinds: [SharedItemKind?]) -> SharedItemSelection? {
        for kind in [SharedItemKind.url, .image, .text, .pdf, .movie] {
            let indices = kinds.indices.filter { kinds[$0] == kind }
            if !indices.isEmpty {
                return SharedItemSelection(kind: kind, indices: indices)
            }
        }
        return nil
    }

    /// The links of a share, reduced to what one share means.
    ///
    /// Some apps, such as Messages, deliver one link as several
    /// attachments, each with its own URL, so the share would otherwise
    /// count as several links and match no tool.
    /// - Links that are the same after ``normalized(_:)`` become one,
    ///   keeping the first.
    /// - When any `http` or `https` link is shared, only the first of them
    ///   is kept: other schemes (an app's own links, for example) are
    ///   dropped in its favour, and several different web links become the
    ///   first one.
    /// - Otherwise the distinct links are returned in order.
    public static func collapsedURLs(_ urls: [URL]) -> [URL] {
        if let web = urls.first(where: isHTTP) {
            return [web]
        }
        var seen: Set<String> = []
        return urls.filter { seen.insert(normalized($0)).inserted }
    }

    /// A link's identity for ``collapsedURLs(_:)``: scheme and host in
    /// lower case, the scheme's default port dropped, and an empty web
    /// path written as "/". Path, query and fragment are kept as they are.
    public static func normalized(_ url: URL) -> String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url.absoluteString
        }
        let scheme = components.scheme?.lowercased()
        components.scheme = scheme
        components.host = components.host?.lowercased()
        if (scheme == "http" && components.port == 80) || (scheme == "https" && components.port == 443) {
            components.port = nil
        }
        if isHTTP(url), components.path.isEmpty {
            components.path = "/"
        }
        return components.string ?? url.absoluteString
    }

    /// Whether the link is `http` or `https`.
    private static func isHTTP(_ url: URL) -> Bool {
        let scheme = url.scheme?.lowercased()
        return scheme == "http" || scheme == "https"
    }

    /// Returns the tool input for shared plain text.
    ///
    /// Text that, after trimming whitespace and line breaks, is exactly one
    /// `http` or `https` URL with a host becomes ``ToolInput/url(_:)``, so
    /// link tools are offered for a link shared as text. Any other text,
    /// including text that contains a link among other words, stays
    /// ``ToolInput/text(_:)`` unchanged.
    public static func input(forSharedText text: String) -> ToolInput {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: \.isWhitespace),
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host() != nil
        else { return .text(text) }
        return .url(url)
    }
}

/// The attachments of a share chosen by
/// ``SharedItemClassifier/selection(forAttachmentKinds:)``.
public struct SharedItemSelection: Sendable, Equatable {
    /// The kind of every selected attachment.
    public let kind: SharedItemKind

    /// The positions of the selected attachments, in order.
    public let indices: [Int]

    public init(kind: SharedItemKind, indices: [Int]) {
        self.kind = kind
        self.indices = indices
    }
}
