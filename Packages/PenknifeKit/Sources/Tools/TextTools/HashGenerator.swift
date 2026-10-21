import CryptoKit
import Foundation

/// The hash functions ``HashGenerator`` supports.
public enum HashAlgorithm: String, Sendable, Codable, CaseIterable {
    /// MD5, 128-bit. Broken; use only for checksums and legacy systems.
    case md5
    /// SHA-1, 160-bit. Broken; use only for checksums and legacy systems.
    case sha1
    /// SHA-256, 256-bit.
    case sha256
    /// SHA-384, 384-bit.
    case sha384
    /// SHA-512, 512-bit.
    case sha512

    /// Whether practical collision attacks exist, so the algorithm must not
    /// be used for security. `true` for MD5 and SHA-1.
    public var isCryptographicallyBroken: Bool {
        switch self {
        case .md5, .sha1: true
        case .sha256, .sha384, .sha512: false
        }
    }
}

/// Computes hash digests of text.
public enum HashGenerator {
    /// Returns the digest of the UTF-8 bytes of `text` as lowercase hex.
    public static func hash(_ text: String, using algorithm: HashAlgorithm) -> String {
        let data = Data(text.utf8)
        return switch algorithm {
        case .md5: hex(Insecure.MD5.hash(data: data))
        case .sha1: hex(Insecure.SHA1.hash(data: data))
        case .sha256: hex(SHA256.hash(data: data))
        case .sha384: hex(SHA384.hash(data: data))
        case .sha512: hex(SHA512.hash(data: data))
        }
    }

    private static func hex(_ digest: some Digest) -> String {
        let digits = Array("0123456789abcdef".utf8)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(type(of: digest).byteCount * 2)
        for byte in digest {
            bytes.append(digits[Int(byte >> 4)])
            bytes.append(digits[Int(byte & 0x0F)])
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}
