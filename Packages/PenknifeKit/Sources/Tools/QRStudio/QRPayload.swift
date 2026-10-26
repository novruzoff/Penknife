import Foundation

/// The encryption a Wi-Fi network uses, as written in a Wi-Fi QR code.
public enum WiFiSecurity: String, Sendable, Hashable, CaseIterable {
    /// WPA, WPA2 or WPA3 personal.
    case wpa
    /// Legacy WEP.
    case wep
    /// An open network without a password.
    case none

    /// The value of the `T:` field in a Wi-Fi QR code.
    var fieldValue: String {
        switch self {
        case .wpa: "WPA"
        case .wep: "WEP"
        case .none: "nopass"
        }
    }

    /// Reads a `T:` field value; anything unknown or empty is an open network.
    init(fieldValue: String) {
        switch fieldValue.uppercased() {
        case "WPA", "WPA2", "WPA3", "SAE", "WPA2-EAP": self = .wpa
        case "WEP": self = .wep
        default: self = .none
        }
    }
}

/// The content of a QR code: a link, plain text, a Wi-Fi network or a
/// contact card.
///
/// ``encodedString`` produces the text stored in the code, and
/// ``parse(_:)`` reads it back, so `parse(payload.encodedString)` returns
/// `payload` for every case.
public enum QRPayload: Sendable, Hashable {
    /// A web link.
    case url(URL)
    /// Free-form text.
    case text(String)
    /// A Wi-Fi network that phones can join by scanning.
    case wifi(ssid: String, password: String?, security: WiFiSecurity, hidden: Bool)
    /// A contact card, stored as vCard 3.0.
    case contact(name: String, phone: String?, email: String?, organization: String?)

    /// The text stored in the QR code.
    ///
    /// - Wi-Fi uses `WIFI:T:<type>;S:<ssid>;P:<password>;H:<hidden>;;`,
    ///   with `\`, `;`, `,`, `:` and `"` backslash-escaped in the SSID and
    ///   password. `P:` is left out when there is no password.
    /// - Contacts use vCard 3.0 with CRLF line endings; optional fields
    ///   that are `nil` are left out.
    public var encodedString: String {
        switch self {
        case .url(let url):
            return url.absoluteString
        case .text(let text):
            return text
        case .wifi(let ssid, let password, let security, let hidden):
            var fields = ["T:\(security.fieldValue)", "S:\(WiFiCoding.escape(ssid))"]
            if let password {
                fields.append("P:\(WiFiCoding.escape(password))")
            }
            fields.append("H:\(hidden ? "true" : "false")")
            return "WIFI:" + fields.map { $0 + ";" }.joined() + ";"
        case .contact(let name, let phone, let email, let organization):
            let escapedName = VCardCoding.escape(name)
            var lines = ["BEGIN:VCARD", "VERSION:3.0", "N:;\(escapedName);;;", "FN:\(escapedName)"]
            if let organization { lines.append("ORG:\(VCardCoding.escape(organization))") }
            if let phone { lines.append("TEL:\(VCardCoding.escape(phone))") }
            if let email { lines.append("EMAIL:\(VCardCoding.escape(email))") }
            lines.append("END:VCARD")
            return lines.joined(separator: "\r\n")
        }
    }

    /// Reads the text of a QR code.
    ///
    /// Recognizes `WIFI:` codes, vCards (`BEGIN:VCARD`) and http(s) links
    /// with a host. Everything else, including malformed Wi-Fi codes and
    /// vCards and links with other schemes, is ``text(_:)``.
    public static func parse(_ string: String) -> QRPayload {
        if string.uppercased().hasPrefix("WIFI:"), let wifi = WiFiCoding.parse(string) {
            return wifi
        }
        if string.uppercased().hasPrefix("BEGIN:VCARD"), let contact = VCardCoding.parse(string) {
            return contact
        }
        if let url = webURL(from: string) {
            return .url(url)
        }
        return .text(string)
    }

    /// Returns `string` as a URL when it is exactly one http(s) link with a
    /// host and no surrounding whitespace.
    private static func webURL(from string: String) -> URL? {
        guard !string.contains(where: \.isWhitespace),
              let url = URL(string: string),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host() != nil
        else { return nil }
        return url
    }
}

// MARK: - Wi-Fi

/// Escaping and parsing for the `WIFI:` format.
private enum WiFiCoding {
    /// The characters that must be backslash-escaped in field values.
    static let special: Set<Character> = ["\\", ";", ",", ":", "\""]

    static func escape(_ value: String) -> String {
        var result = ""
        for character in value {
            if special.contains(character) { result.append("\\") }
            result.append(character)
        }
        return result
    }

    /// Splits the body after `WIFI:` into fields at unescaped semicolons,
    /// unescaping values, and builds the payload. Returns `nil` when the
    /// SSID is missing.
    static func parse(_ string: String) -> QRPayload? {
        let body = string.dropFirst("WIFI:".count)
        var fields: [String: String] = [:]
        var key: String?
        var current = ""
        var escaping = false

        for character in body {
            if escaping {
                current.append(character)
                escaping = false
            } else if character == "\\" {
                escaping = true
            } else if character == ":" && key == nil {
                key = current.uppercased()
                current = ""
            } else if character == ";" {
                // An empty field ends the code (the trailing ";;").
                guard let fieldKey = key else { break }
                if fields[fieldKey] == nil { fields[fieldKey] = current }
                key = nil
                current = ""
            } else {
                current.append(character)
            }
        }

        guard let ssid = fields["S"] else { return nil }
        return .wifi(
            ssid: ssid,
            password: fields["P"],
            security: WiFiSecurity(fieldValue: fields["T"] ?? ""),
            hidden: fields["H"]?.lowercased() == "true"
        )
    }
}

// MARK: - vCard

/// Escaping and parsing for the vCard 3.0 subset used by contacts.
private enum VCardCoding {
    static func escape(_ value: String) -> String {
        var result = ""
        for character in value {
            switch character {
            case "\\": result += "\\\\"
            case ",": result += "\\,"
            case ";": result += "\\;"
            case "\r\n", "\n", "\r": result += "\\n"
            default: result.append(character)
            }
        }
        return result
    }

    static func unescape(_ value: String) -> String {
        var result = ""
        var escaping = false
        for character in value {
            if escaping {
                result.append(character == "n" || character == "N" ? "\n" : character)
                escaping = false
            } else if character == "\\" {
                escaping = true
            } else {
                result.append(character)
            }
        }
        return result
    }

    /// Reads FN (falling back to the given name in N), ORG, TEL and EMAIL.
    /// Returns `nil` without `END:VCARD` or a name.
    static func parse(_ string: String) -> QRPayload? {
        // Unfold continuation lines, then split on any line ending.
        let unfolded = string
            .replacingOccurrences(of: "\r\n ", with: "")
            .replacingOccurrences(of: "\r\n\t", with: "")
            .replacingOccurrences(of: "\n ", with: "")
        let lines = unfolded.split(whereSeparator: \.isNewline).map(String.init)
        guard lines.contains(where: { $0.uppercased() == "END:VCARD" }) else { return nil }

        var properties: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            // The property name, without parameters such as ";TYPE=CELL".
            let name = line[..<colon].split(separator: ";").first.map { $0.uppercased() } ?? ""
            if properties[name] == nil {
                properties[name] = String(line[line.index(after: colon)...])
            }
        }

        let name: String
        if let fullName = properties["FN"] {
            name = unescape(fullName)
        } else if let structured = properties["N"] {
            name = unescape(String(structured.split(separator: ";", omittingEmptySubsequences: false).dropFirst().first ?? ""))
        } else {
            return nil
        }

        return .contact(
            name: name,
            phone: properties["TEL"].map(unescape),
            email: properties["EMAIL"].map(unescape),
            organization: properties["ORG"].map(unescape)
        )
    }
}
