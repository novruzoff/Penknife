import Foundation

/// The decoded, unverified contents of a JSON Web Token.
///
/// - Important: The signature is never verified. Anyone can create a token
///   with any header and payload, so nothing in a ``DecodedJWT`` can be
///   trusted. Show results as "signature not verified".
public struct DecodedJWT: Sendable, Equatable {
    /// The header, pretty-printed with key order preserved.
    public let headerJSON: String

    /// The payload (claims), pretty-printed with key order preserved.
    public let payloadJSON: String

    /// The signing algorithm named by the header's `alg` field, if present.
    /// This is only what the token claims; it has not been checked.
    public let algorithm: String?

    /// The `iat` (issued at) claim, if present and numeric.
    public let issuedAt: Date?

    /// The `exp` (expiration time) claim, if present and numeric.
    public let expiresAt: Date?

    /// The `nbf` (not before) claim, if present and numeric.
    public let notBefore: Date?

    /// Creates a decoded token from its parts.
    public init(
        headerJSON: String,
        payloadJSON: String,
        algorithm: String?,
        issuedAt: Date?,
        expiresAt: Date?,
        notBefore: Date?
    ) {
        self.headerJSON = headerJSON
        self.payloadJSON = payloadJSON
        self.algorithm = algorithm
        self.issuedAt = issuedAt
        self.expiresAt = expiresAt
        self.notBefore = notBefore
    }

    /// Whether the token's `exp` claim is at or before `date`, following
    /// RFC 7519 (the token is valid only before its expiration time).
    /// Returns `nil` when the token has no `exp` claim.
    public func isExpired(at date: Date) -> Bool? {
        expiresAt.map { date >= $0 }
    }
}

/// The part of a JWT that failed to decode.
public enum JWTPart: String, Sendable, Equatable {
    /// The first part, describing the token type and algorithm.
    case header
    /// The second part, holding the claims.
    case payload
}

/// Errors thrown by ``JWTDecoder/decode(_:)``.
public enum JWTDecoderError: Error, Sendable, Equatable, LocalizedError {
    /// The token does not have exactly three dot-separated parts; it had
    /// this many.
    case wrongPartCount(Int)

    /// The part is not valid base64url.
    case invalidBase64(JWTPart)

    /// The part does not decode to a JSON object.
    case notJSONObject(JWTPart)

    public var errorDescription: String? {
        switch self {
        case .wrongPartCount(let count):
            "A JWT has three parts separated by dots, but this text has \(count)."
        case .invalidBase64(let part):
            "The JWT \(part.rawValue) is not valid base64url."
        case .notJSONObject(let part):
            "The JWT \(part.rawValue) is not a JSON object."
        }
    }
}

/// Decodes JSON Web Tokens for inspection.
///
/// - Important: This decoder never verifies signatures. It only reads the
///   header and payload, which anyone can forge, so results must be
///   presented as "signature not verified" and never used for access
///   decisions.
public enum JWTDecoder {
    /// Decodes the header and payload of `token` without verifying its
    /// signature.
    ///
    /// Surrounding whitespace and a leading `Bearer ` prefix (any letter
    /// case), as copied from an `Authorization` header, are ignored.
    ///
    /// - Throws: ``JWTDecoderError`` if the token does not have three
    ///   parts, or its header or payload is not a base64url-encoded JSON
    ///   object.
    public static func decode(_ token: String) throws -> DecodedJWT {
        var text = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.lowercased().hasPrefix("bearer ") {
            text = String(text.dropFirst("bearer ".count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else {
            throw JWTDecoderError.wrongPartCount(parts.count)
        }

        let header = try decodePart(String(parts[0]), as: .header)
        let payload = try decodePart(String(parts[1]), as: .payload)

        let headerFields = try? JSONDecoder().decode(HeaderFields.self, from: Data(header.utf8))
        let claims = try? JSONDecoder().decode(TimeClaims.self, from: Data(payload.utf8))

        return DecodedJWT(
            headerJSON: try JSONFormatter.pretty(header),
            payloadJSON: try JSONFormatter.pretty(payload),
            algorithm: headerFields?.alg,
            issuedAt: claims?.iat.map(Date.init(timeIntervalSince1970:)),
            expiresAt: claims?.exp.map(Date.init(timeIntervalSince1970:)),
            notBefore: claims?.nbf.map(Date.init(timeIntervalSince1970:))
        )
    }

    /// Decodes one base64url part and checks that it is a JSON object.
    private static func decodePart(_ part: String, as kind: JWTPart) throws -> String {
        guard let data = try? Base64Codec.decodeData(part) else {
            throw JWTDecoderError.invalidBase64(kind)
        }
        guard let json = String(validating: data, as: UTF8.self),
              json.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{"),
              JSONFormatter.validate(json) == .valid
        else {
            throw JWTDecoderError.notJSONObject(kind)
        }
        return json
    }
}

/// The header fields read by ``JWTDecoder``.
private struct HeaderFields: Decodable {
    let alg: String?

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        alg = try? container.decodeIfPresent(String.self, forKey: .alg)
    }

    private enum CodingKeys: String, CodingKey {
        case alg
    }
}

/// The registered time claims read by ``JWTDecoder``. A claim that is
/// present but not a number is treated as missing.
private struct TimeClaims: Decodable {
    let iat: Double?
    let exp: Double?
    let nbf: Double?

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        iat = try? container.decodeIfPresent(Double.self, forKey: .iat)
        exp = try? container.decodeIfPresent(Double.self, forKey: .exp)
        nbf = try? container.decodeIfPresent(Double.self, forKey: .nbf)
    }

    private enum CodingKeys: String, CodingKey {
        case iat, exp, nbf
    }
}
