import Foundation
import UniformTypeIdentifiers

/// Loads the link a shared attachment carries.
///
/// Apps deliver a link in different ways. Messages, for example, shares one
/// attachment with `com.apple.linkpresentation.metadata`, `public.url` and
/// `public.utf8-plain-text`, and its `public.url` item is not a `URL`
/// object. So the link is tried three ways, in order:
/// 1. as a URL object (`loadObject(ofClass:)`), when the provider can make
///    one;
/// 2. as the item of its web URL type, accepted as a `URL`, as `Data`
///    holding the URL's bytes or a UTF-8 string, or as a `String`;
/// 3. as plain text, taking the first http or https link in it
///    (`NSDataDetector`).
///
/// ``Outcome/problems`` says why each way failed, using only type names,
/// type identifiers and error domains and codes, never the shared content,
/// so it can be logged.
public enum SharedLinkLoader {
    /// The link, if one was found, and why the ways tried before it failed.
    public struct Outcome: Sendable, Equatable {
        public let url: URL?
        public let problems: [String]
    }

    /// Loads the link from `provider`.
    public static func load(from provider: NSItemProvider) async -> Outcome {
        var problems: [String] = []

        // 1. A URL object.
        if provider.canLoadObject(ofClass: NSURL.self) {
            do {
                if let url = try await loadURLObject(from: provider), let link = acceptedLink(url) {
                    return Outcome(url: link, problems: problems)
                }
                problems.append("URL object: not a link")
            } catch {
                problems.append("URL object: \(describe(error))")
            }
        }

        // 2. The item of its web URL type.
        let identifiers = provider.registeredTypeIdentifiers
        if let identifier = identifiers.first(where: { UTType($0).map(SharedItemClassifier.isWebURL) ?? false }) {
            do {
                let item = try await provider.loadItem(forTypeIdentifier: identifier)
                if let url = url(fromURLItem: item) {
                    return Outcome(url: url, problems: problems)
                }
                problems.append("\(identifier): got \(typeName(of: item))")
            } catch {
                problems.append("\(identifier): \(describe(error))")
            }
        }

        // 3. The first web link in its plain text.
        if let identifier = identifiers.first(where: { UTType($0)?.conforms(to: .plainText) ?? false }) {
            do {
                let item = try await provider.loadItem(forTypeIdentifier: identifier)
                if let text = text(fromItem: item) {
                    if let url = firstWebLink(in: text) {
                        return Outcome(url: url, problems: problems)
                    }
                    problems.append("\(identifier): no web link in the text")
                } else {
                    problems.append("\(identifier): got \(typeName(of: item))")
                }
            } catch {
                problems.append("\(identifier): \(describe(error))")
            }
        }

        if problems.isEmpty {
            problems.append("no URL or text representation")
        }
        return Outcome(url: nil, problems: problems)
    }

    // MARK: - Reading items

    /// The link in an item loaded for a URL type: a `URL`, `Data` holding
    /// the URL's bytes or a UTF-8 string, or a `String`. `nil` for anything
    /// else, and for file URLs and text that is not a single link.
    public static func url(fromURLItem item: Any?) -> URL? {
        switch item {
        case let url as URL:
            return acceptedLink(url)
        case let data as Data:
            // As text first, so surrounding white space is trimmed rather
            // than kept in the URL.
            if let link = String(data: data, encoding: .utf8).flatMap(link(fromString:)) {
                return link
            }
            return URL(dataRepresentation: data, relativeTo: nil).flatMap(acceptedLink)
        case let string as String:
            return link(fromString: string)
        default:
            return nil
        }
    }

    /// The text in an item loaded for a plain-text type.
    public static func text(fromItem item: Any?) -> String? {
        switch item {
        case let string as String: string
        case let attributed as NSAttributedString: attributed.string
        case let data as Data: String(data: data, encoding: .utf8)
        default: nil
        }
    }

    /// The first http or https link in `text`.
    public static func firstWebLink(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        for match in detector.matches(in: text, range: range) {
            guard let url = match.url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
                continue
            }
            return url
        }
        return nil
    }

    // MARK: - Helpers

    /// `url` when it is a link with a scheme, not a file, without trailing
    /// white space. A URL made from text that ended in a line break keeps
    /// it percent-encoded ("…%0A"), as NSURL's own reader does.
    private static func acceptedLink(_ url: URL) -> URL? {
        guard !url.isFileURL, let scheme = url.scheme, !scheme.isEmpty else { return nil }
        var string = url.absoluteString
        let encodedWhiteSpace = ["%0A", "%0D", "%09", "%20"]
        while let suffix = encodedWhiteSpace.first(where: { string.uppercased().hasSuffix($0) }) {
            string.removeLast(suffix.count)
        }
        guard string != url.absoluteString else { return url }
        return URL(string: string)
    }

    /// The link a string holds when it is exactly one URL, ignoring
    /// surrounding white space.
    private static func link(fromString string: String) -> URL? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace), let url = URL(string: trimmed) else {
            return nil
        }
        return acceptedLink(url)
    }

    /// Loads the provider's URL object.
    private static func loadURLObject(from provider: NSItemProvider) async throws -> URL? {
        try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadObject(ofClass: NSURL.self) { object, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: (object as? NSURL).map { $0 as URL })
                }
            }
        }
    }

    /// The class of a loaded item, e.g. `__NSCFData`; never its content.
    private static func typeName(of item: Any?) -> String {
        item.map { String(describing: type(of: $0)) } ?? "nothing"
    }

    /// An error's domain and code; never its message, which can quote the
    /// shared content.
    private static func describe(_ error: any Error) -> String {
        let error = error as NSError
        return "\(error.domain) \(error.code)"
    }
}
