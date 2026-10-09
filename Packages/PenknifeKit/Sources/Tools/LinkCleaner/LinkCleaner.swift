import Foundation

/// Describes which query parameters ``LinkCleaner`` removes.
///
/// Parameter names are matched case-insensitively. A parameter is removed
/// when its name is in ``removedEverywhere``, starts with one of
/// ``removedPrefixes``, or is listed in ``removedOnHosts`` for the URL's
/// host or one of its parent domains.
///
/// Host-scoped rules exist because short names such as `si`, `s` or `t`
/// are tracking tokens on a few sites but carry real meaning elsewhere
/// (a search query, a timestamp, a page number). Removing them everywhere
/// would break unrelated links, so they are only removed on the hosts
/// where they are known to be tracking parameters.
public struct LinkCleaningRules: Sendable {
    /// Lowercased parameter names removed on every host.
    public let removedEverywhere: Set<String>

    /// Lowercased name prefixes removed on every host, e.g. `utm_`.
    public let removedPrefixes: [String]

    /// Lowercased parameter names removed only on the given lowercased
    /// host and its subdomains.
    public let removedOnHosts: [String: Set<String>]

    /// Creates a rule set. All names, prefixes and hosts are lowercased so
    /// matching is case-insensitive.
    public init(
        removedEverywhere: Set<String> = [],
        removedPrefixes: [String] = [],
        removedOnHosts: [String: Set<String>] = [:]
    ) {
        self.removedEverywhere = Set(removedEverywhere.map { $0.lowercased() })
        self.removedPrefixes = removedPrefixes.map { $0.lowercased() }
        self.removedOnHosts = Dictionary(
            removedOnHosts.map { host, names in
                (host.lowercased(), Set(names.map { $0.lowercased() }))
            },
            uniquingKeysWith: { $0.union($1) }
        )
    }

    /// Penknife's hand-curated default rules.
    public static let `default` = LinkCleaningRules(
        removedEverywhere: [
            // Ad and social click identifiers.
            "fbclid", "gclid", "dclid", "gbraid", "wbraid", "msclkid",
            "yclid", "twclid", "ttclid", "li_fat_id", "igshid", "igsh",
            // Email marketing and CRM tracking.
            "mc_cid", "mc_eid", "_hsenc", "_hsmi", "mkt_tok",
            // Search result tracking.
            "srsltid",
        ],
        removedPrefixes: ["utm_"],
        removedOnHosts: [
            "youtube.com": ["si"],
            "youtu.be": ["si"],
            "open.spotify.com": ["si"],
            "x.com": ["s", "t", "ref_src"],
            "twitter.com": ["s", "t", "ref_src"],
        ]
    )

    /// Returns whether a parameter with the given name should be removed
    /// from a URL on the given host.
    func shouldRemove(_ name: String, host: String) -> Bool {
        let name = name.lowercased()
        if removedEverywhere.contains(name) { return true }
        if removedPrefixes.contains(where: { name.hasPrefix($0) }) { return true }
        let host = host.lowercased()
        return removedOnHosts.contains { scopedHost, names in
            names.contains(name) && (host == scopedHost || host.hasSuffix("." + scopedHost))
        }
    }
}

/// The outcome of cleaning one URL.
public struct LinkCleaningResult: Sendable, Equatable {
    /// The URL that was passed in.
    public let original: URL

    /// The URL with tracking parameters removed, or `original` when
    /// nothing was removed.
    public let cleaned: URL

    /// The decoded names of the removed parameters, in the order they
    /// first appeared. A name repeated in the query is listed once.
    public let removedParameters: [String]

    public init(original: URL, cleaned: URL, removedParameters: [String]) {
        self.original = original
        self.cleaned = cleaned
        self.removedParameters = removedParameters
    }

    /// Whether any parameter was removed.
    public var didChange: Bool {
        !removedParameters.isEmpty
    }
}

/// Removes tracking parameters from web links.
///
/// Out of scope: unwrapping redirect links such as `google.com/url?q=`
/// and resolving short links. Both would need network access or
/// site-specific knowledge, and this cleaner works offline on the URL text.
public enum LinkCleaner {
    /// Removes the query parameters matched by `rules` from `url`.
    ///
    /// Only `http` and `https` URLs are cleaned; any other URL is returned
    /// unchanged. The scheme, host, path and fragment are never modified,
    /// and the remaining parameters keep their order and percent-encoding.
    /// When no parameters remain, the result has no `?`. Cleaning an
    /// already-clean URL returns it unchanged.
    public static func clean(
        _ url: URL,
        rules: LinkCleaningRules = .default
    ) -> LinkCleaningResult {
        let unchanged = LinkCleaningResult(original: url, cleaned: url, removedParameters: [])

        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = components.percentEncodedQueryItems,
              !items.isEmpty
        else { return unchanged }

        let host = components.host ?? ""
        var kept: [URLQueryItem] = []
        var removed: [String] = []

        for item in items {
            // Names are compared decoded so "utm%5Fsource" matches "utm_".
            let name = item.name.removingPercentEncoding ?? item.name
            if rules.shouldRemove(name, host: host) {
                if !removed.contains(name) { removed.append(name) }
            } else {
                kept.append(item)
            }
        }

        guard !removed.isEmpty else { return unchanged }

        // Setting nil drops the "?" entirely when nothing remains.
        components.percentEncodedQueryItems = kept.isEmpty ? nil : kept
        guard let cleaned = components.url else { return unchanged }

        return LinkCleaningResult(original: url, cleaned: cleaned, removedParameters: removed)
    }
}
