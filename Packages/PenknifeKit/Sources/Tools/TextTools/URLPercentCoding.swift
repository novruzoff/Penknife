import Foundation

/// Errors thrown by ``URLPercentCoding/decode(_:)``.
public enum URLPercentCodingError: Error, Sendable, Equatable, LocalizedError {
    /// A `%` at the given zero-based character offset is not followed by
    /// two hexadecimal digits.
    case malformedEscape(offset: Int)

    /// The decoded bytes are not valid UTF-8 text.
    case invalidUTF8

    public var errorDescription: String? {
        switch self {
        case .malformedEscape(let offset):
            "The \"%\" at position \(offset + 1) is not followed by two hexadecimal digits."
        case .invalidUTF8:
            "The decoded text is not valid UTF-8."
        }
    }
}

/// Percent-encodes and decodes text as described in RFC 3986.
public enum URLPercentCoding {
    /// Percent-encodes every UTF-8 byte of `text` except the RFC 3986
    /// unreserved characters `A-Z a-z 0-9 - . _ ~`, using uppercase hex.
    ///
    /// The result is safe to place in any URL component, including a
    /// query value.
    public static func encode(_ text: String) -> String {
        let hexDigits = Array("0123456789ABCDEF".utf8)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(text.utf8.count)
        for byte in text.utf8 {
            if isUnreserved(byte) {
                bytes.append(byte)
            } else {
                bytes.append(UInt8(ascii: "%"))
                bytes.append(hexDigits[Int(byte >> 4)])
                bytes.append(hexDigits[Int(byte & 0x0F)])
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// Decodes `%XX` sequences in `text` and returns the UTF-8 result.
    ///
    /// `+` is kept as a literal plus sign. Reading `+` as a space is a
    /// convention of HTML form encoding (`application/x-www-form-urlencoded`),
    /// not of RFC 3986 percent-encoding; applying it everywhere would
    /// corrupt paths, Base64 values and other text that contains a real
    /// `+`. Encoded spaces appear as `%20`.
    ///
    /// - Throws: ``URLPercentCodingError/malformedEscape(offset:)`` for a
    ///   `%` not followed by two hex digits, or
    ///   ``URLPercentCodingError/invalidUTF8`` if the decoded bytes are not
    ///   valid UTF-8.
    public static func decode(_ text: String) throws -> String {
        let source = Array(text.utf8)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(source.count)

        var index = 0
        while index < source.count {
            let byte = source[index]
            guard byte == UInt8(ascii: "%") else {
                bytes.append(byte)
                index += 1
                continue
            }
            guard index + 2 < source.count,
                  let high = hexValue(source[index + 1]),
                  let low = hexValue(source[index + 2])
            else {
                // "%" is ASCII, so its byte offset is always a character boundary.
                let position = text.utf8.index(text.utf8.startIndex, offsetBy: index)
                throw URLPercentCodingError.malformedEscape(
                    offset: text.distance(from: text.startIndex, to: position)
                )
            }
            bytes.append(high << 4 | low)
            index += 3
        }

        guard let decoded = String(validating: bytes, as: UTF8.self) else {
            throw URLPercentCodingError.invalidUTF8
        }
        return decoded
    }

    private static func isUnreserved(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "A")...UInt8(ascii: "Z"),
             UInt8(ascii: "a")...UInt8(ascii: "z"),
             UInt8(ascii: "0")...UInt8(ascii: "9"),
             UInt8(ascii: "-"), UInt8(ascii: "."), UInt8(ascii: "_"), UInt8(ascii: "~"):
            true
        default:
            false
        }
    }

    private static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): byte - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"): byte - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"): byte - UInt8(ascii: "A") + 10
        default: nil
        }
    }
}
