import Foundation

/// Errors thrown by ``Base64Codec/decode(_:)``.
public enum Base64CodecError: Error, Sendable, Equatable, LocalizedError {
    /// The input contains characters or padding that are not valid Base64.
    case invalidBase64

    /// The decoded bytes are not valid UTF-8 text.
    case invalidUTF8

    public var errorDescription: String? {
        switch self {
        case .invalidBase64:
            "The text is not valid Base64."
        case .invalidUTF8:
            "The decoded data is not UTF-8 text."
        }
    }
}

/// Encodes text to Base64 and decodes it back.
public enum Base64Codec {
    /// Returns the Base64 encoding of the UTF-8 bytes of `text`.
    ///
    /// - Parameter urlSafe: When `true`, uses the URL- and filename-safe
    ///   alphabet from RFC 4648 section 5 (`-` and `_` instead of `+` and
    ///   `/`) and omits `=` padding, as JWTs and most URL uses expect.
    public static func encode(_ text: String, urlSafe: Bool = false) -> String {
        let encoded = Data(text.utf8).base64EncodedString()
        guard urlSafe else { return encoded }
        return encoded
            .replacing("+", with: "-")
            .replacing("/", with: "_")
            .replacing("=", with: "")
    }

    /// Decodes Base64 into UTF-8 text.
    ///
    /// Accepts both the standard and the URL-safe alphabet, missing `=`
    /// padding, and whitespace or line breaks anywhere in the input, such
    /// as the line wrapping used by PEM and MIME.
    ///
    /// - Throws: ``Base64CodecError/invalidBase64`` if the input is not
    ///   Base64, or ``Base64CodecError/invalidUTF8`` if the decoded bytes
    ///   are not UTF-8 text.
    public static func decode(_ base64: String) throws -> String {
        let data = try decodeData(base64)
        guard let text = String(validating: data, as: UTF8.self) else {
            throw Base64CodecError.invalidUTF8
        }
        return text
    }

    /// Decodes Base64 into raw bytes with the same leniency as
    /// ``decode(_:)``.
    static func decodeData(_ base64: String) throws -> Data {
        var characters = base64.unicodeScalars.filter {
            !CharacterSet.whitespacesAndNewlines.contains($0)
        }.map(Character.init)

        // Padding is only allowed at the end, and at most two characters.
        var paddingCount = 0
        while characters.last == "=" {
            characters.removeLast()
            paddingCount += 1
        }
        guard paddingCount <= 2 else { throw Base64CodecError.invalidBase64 }

        var normalized = ""
        normalized.reserveCapacity(characters.count + 2)
        for character in characters {
            switch character {
            case "A"..."Z", "a"..."z", "0"..."9", "+", "/":
                normalized.append(character)
            case "-":
                normalized.append("+")
            case "_":
                normalized.append("/")
            default:
                throw Base64CodecError.invalidBase64
            }
        }

        // A single leftover character cannot encode a whole byte.
        let remainder = normalized.count % 4
        guard remainder != 1 else { throw Base64CodecError.invalidBase64 }
        if paddingCount > 0, paddingCount != (4 - remainder) % 4 {
            throw Base64CodecError.invalidBase64
        }
        normalized += String(repeating: "=", count: (4 - remainder) % 4)

        guard let data = Data(base64Encoded: normalized) else {
            throw Base64CodecError.invalidBase64
        }
        return data
    }
}
