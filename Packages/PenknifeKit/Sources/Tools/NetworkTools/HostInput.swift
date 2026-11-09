import Foundation

/// Errors from Network Tools, in plain language.
public enum NetworkToolsError: Error, Equatable, LocalizedError {
    case emptyHost
    case invalidHost(String)
    /// Plain `http://` is blocked by App Transport Security.
    case insecureHTTP
    /// The host is on this network (or is this device), which Network
    /// Tools never contacts: that would need Local Network permission.
    case localHost(String)
    case invalidPort
    case nameNotFound(String)
    case noRecords(type: String, host: String)
    case timedOut
    case offline
    case connectionRefused
    case untrustedCertificate(String)
    case tooManyRedirects
    case redirectToHTTP(String)
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .emptyHost:
            String(localized: "Enter a host name, such as example.com.", bundle: .module)
        case .invalidHost:
            String(localized: "Enter a full address, like apple.com.", bundle: .module)
        case .insecureHTTP:
            String(localized: "Plain http:// isn't allowed. iOS App Transport Security blocks unencrypted connections, so Penknife only inspects https:// addresses.", bundle: .module)
        case .localHost(let host):
            String(localized: "\"\(host)\" is on your local network or this iPhone. Network Tools only checks internet hosts, so it never needs access to your local network.", bundle: .module)
        case .invalidPort:
            String(localized: "The port must be a number from 1 to 65535.", bundle: .module)
        case .nameNotFound(let host):
            String(localized: "\"\(host)\" wasn't found. Check the spelling; the domain may not exist.", bundle: .module)
        case .noRecords(let type, let host):
            String(localized: "\"\(host)\" has no \(type) records.", bundle: .module)
        case .timedOut:
            String(localized: "There was no answer in time. The host may be down, or the network slow or blocked.", bundle: .module)
        case .offline:
            String(localized: "This iPhone isn't connected to the internet.", bundle: .module)
        case .connectionRefused:
            String(localized: "The host answered but refused the connection on that port.", bundle: .module)
        case .untrustedCertificate(let detail):
            String(localized: "The site's certificate isn't trusted: \(detail)", bundle: .module)
        case .tooManyRedirects:
            String(localized: "The address redirected too many times.", bundle: .module)
        case .redirectToHTTP(let location):
            String(localized: "The site redirected to an unencrypted address (\(location)), which App Transport Security blocks.", bundle: .module)
        case .failed(let detail):
            detail
        }
    }
}

/// A host name or IP address typed or shared by the user.
public struct HostInput: Sendable, Equatable {
    /// Lower-cased, without a scheme, path, port or trailing dot.
    public let host: String
    /// A port given with the host, e.g. "example.com:8443".
    public let port: Int?

    /// Reads `text`, which may be a bare host, "host:port" or a URL.
    ///
    /// A host is an IPv4 or IPv6 address, or a name with at least one dot
    /// and valid labels. An internationalized name is turned into its
    /// ASCII (xn--) form, so "münchen.de" works as typed. A single word,
    /// such as "apple", is not a full address.
    ///
    /// - Throws: ``NetworkToolsError/emptyHost``, ``NetworkToolsError/invalidHost(_:)``
    ///   for anything that is not a full address, or
    ///   ``NetworkToolsError/localHost(_:)`` only for valid names and
    ///   addresses on the local network (`localhost`, `.local` names,
    ///   private, link-local and loopback addresses).
    public init(_ text: String) throws(NetworkToolsError) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw .emptyHost }

        var host: String
        var port: Int?
        if trimmed.contains("://"), let components = URLComponents(string: trimmed), let parsed = components.host, !parsed.isEmpty {
            host = parsed
            port = components.port
        } else {
            // "host", "host:port", "[ipv6]:port" or a bare IPv6 address.
            var rest = Substring(trimmed)
            if let slash = rest.firstIndex(of: "/") { rest = rest[..<slash] }
            if rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                host = String(rest[rest.index(after: rest.startIndex)..<close])
                let after = rest[rest.index(after: close)...]
                if after.hasPrefix(":") {
                    guard let value = Int(after.dropFirst()) else { throw .invalidHost(trimmed) }
                    port = value
                }
            } else if rest.filter({ $0 == ":" }).count == 1, let colon = rest.firstIndex(of: ":") {
                host = String(rest[..<colon])
                guard let value = Int(rest[rest.index(after: colon)...]) else { throw .invalidHost(trimmed) }
                port = value
            } else {
                host = String(rest)
            }
        }

        // A host taken from a URL comes percent-encoded ("m%C3%BCnchen.de").
        if host.contains("%"), let decoded = host.removingPercentEncoding { host = decoded }
        host = host.lowercased()
        if host.hasSuffix(".") { host.removeLast() }
        if !host.allSatisfy(\.isASCII) {
            guard let ascii = Self.asciiName(host) else { throw .invalidHost(trimmed) }
            host = ascii
        }
        // The one local name without a dot.
        if host == "localhost" { throw .localHost(host) }
        guard Self.isValid(host) else { throw .invalidHost(trimmed) }
        if let port, !(1...65_535).contains(port) { throw .invalidHost(trimmed) }
        if AddressPolicy.isLocalName(host) || IPAddress(host).map({ !AddressPolicy.isInternet($0) }) == true {
            throw .localHost(host)
        }
        self.host = host
        self.port = port
    }

    /// An IP address, or at least two labels of 1 to 63 letters, digits
    /// and hyphens, separated by dots. Internationalized names are checked
    /// in their ASCII (xn--) form, from ``asciiName(_:)``.
    static func isValid(_ host: String) -> Bool {
        if IPAddress(host) != nil { return true }
        guard host.count <= 253 else { return false }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2 else { return false }
        return labels.allSatisfy { label in
            (1...63).contains(label.count)
                && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
                && !label.hasPrefix("-") && !label.hasSuffix("-")
        }
    }

    /// The ASCII (IDNA, xn--) form of an internationalized name, or `nil`
    /// when it cannot be one, e.g. because it holds a space.
    static func asciiName(_ host: String) -> String? {
        var components = URLComponents()
        components.host = host
        guard let encoded = components.encodedHost?.lowercased(), !encoded.contains("%") else { return nil }
        return encoded
    }

    /// Why `text` can't be checked, or `nil` when it can. Screens call it
    /// as the user types, so Run is only offered for a full address.
    public static func problem(with text: String) -> NetworkToolsError? {
        do {
            _ = try HostInput(text)
            return nil
        } catch {
            return error
        }
    }
}

/// An IPv4 or IPv6 address.
public enum IPAddress: Sendable, Hashable, CustomStringConvertible {
    case v4([UInt8])
    case v6([UInt8])

    /// Reads a dotted IPv4 or textual IPv6 address.
    public init?(_ text: String) {
        var v4 = in_addr()
        var v6 = in6_addr()
        if inet_pton(AF_INET, text, &v4) == 1 {
            self = .v4(withUnsafeBytes(of: &v4) { Array($0) })
        } else if inet_pton(AF_INET6, text, &v6) == 1 {
            self = .v6(withUnsafeBytes(of: &v6) { Array($0) })
        } else {
            return nil
        }
    }

    public var description: String {
        switch self {
        case .v4(let bytes): return bytes.map(String.init).joined(separator: ".")
        case .v6(let bytes):
            var address = in6_addr()
            withUnsafeMutableBytes(of: &address) { $0.copyBytes(from: bytes) }
            var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
            guard inet_ntop(AF_INET6, &address, &buffer, socklen_t(buffer.count)) != nil else { return "" }
            return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        }
    }
}

/// Which hosts Network Tools may contact.
///
/// Contacting a device on the local network makes iOS ask for Local
/// Network permission, which Penknife never requests. So names that live
/// only on the local network (`.local`, `localhost`) and private,
/// link-local, loopback, multicast and broadcast addresses are refused,
/// both as typed and after a name is resolved.
public enum AddressPolicy {
    /// Names that resolve only on the local network.
    public static func isLocalName(_ host: String) -> Bool {
        host == "localhost" || host.hasSuffix(".local") || host.hasSuffix(".localhost") || !host.contains(".") && IPAddress(host) == nil
    }

    /// Whether `address` is on the public internet.
    public static func isInternet(_ address: IPAddress) -> Bool {
        switch address {
        case .v4(let b):
            if b[0] == 0 || b[0] == 10 || b[0] == 127 { return false }            // this network, private, loopback
            if b[0] == 169 && b[1] == 254 { return false }                          // link-local
            if b[0] == 172 && (16...31).contains(b[1]) { return false }             // private
            if b[0] == 192 && b[1] == 168 { return false }                          // private
            if b[0] >= 224 { return false }                                         // multicast, reserved, broadcast
            return true
        case .v6(let b):
            if b.allSatisfy({ $0 == 0 }) { return false }                           // unspecified
            if b.dropLast().allSatisfy({ $0 == 0 }) && b[15] == 1 { return false }  // loopback
            if b[0] == 0xFF { return false }                                        // multicast
            if b[0] & 0xFE == 0xFC { return false }                                 // unique local fc00::/7
            if b[0] == 0xFE && b[1] & 0xC0 == 0x80 { return false }                 // link-local fe80::/10
            // IPv4-mapped ::ffff:a.b.c.d follows the IPv4 rules.
            if b[0..<10].allSatisfy({ $0 == 0 }) && b[10] == 0xFF && b[11] == 0xFF {
                return isInternet(.v4(Array(b[12..<16])))
            }
            // Addresses that carry an IPv4 address follow the IPv4 rules
            // too, so a NAT64 gateway or 6to4 relay never leads to a host
            // on the local network.
            if let embedded = embeddedIPv4(b) {
                return isInternet(.v4(embedded))
            }
            return true
        }
    }

    /// The IPv4 address inside an IPv6 address `b` (16 bytes), or `nil`:
    /// - NAT64 well-known prefix 64:ff9b::/96 (RFC 6052): the last 4 bytes.
    /// - NAT64 local-use prefix 64:ff9b:1::/48 (RFC 8215): the last 4 bytes
    ///   when the bytes before them are zero (a /96 inside it), otherwise
    ///   the RFC 6052 /48 layout, bytes 6–7 and 9–10 around the zero byte 8.
    /// - 6to4, 2002::/16 (RFC 3056): bytes 2–5.
    /// - IPv4-compatible ::a.b.c.d (deprecated, RFC 4291): the last 4 bytes.
    ///   `::` and `::1` are checked before this and never reach it.
    static func embeddedIPv4(_ b: [UInt8]) -> [UInt8]? {
        if b[0..<4] == [0x00, 0x64, 0xFF, 0x9B] {
            if b[4..<12].allSatisfy({ $0 == 0 }) {
                return Array(b[12..<16])
            }
            if b[4] == 0x00 && b[5] == 0x01 {
                return b[6..<12].allSatisfy({ $0 == 0 })
                    ? Array(b[12..<16])
                    : [b[6], b[7], b[9], b[10]]
            }
        }
        if b[0] == 0x20 && b[1] == 0x02 {
            return Array(b[2..<6])
        }
        if b[0..<12].allSatisfy({ $0 == 0 }) {
            return Array(b[12..<16])
        }
        return nil
    }
}
