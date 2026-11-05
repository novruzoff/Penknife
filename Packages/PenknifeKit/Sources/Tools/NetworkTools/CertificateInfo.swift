import Foundation
import Security

/// What a TLS certificate says about itself.
public struct CertificateInfo: Sendable, Equatable {
    /// E.g. "CN=example.com, O=Example Inc., C=US".
    public let subject: String
    public let issuer: String
    public let notBefore: Date?
    public let notAfter: Date?
    /// Subject alternative names: DNS names and IP addresses.
    public let alternativeNames: [String]

    /// Reads `certificate`.
    ///
    /// Validity comes from `SecCertificateCopyNotValidBeforeDate` and
    /// `SecCertificateCopyNotValidAfterDate` (SecCertificate.h, iOS 18).
    /// iOS has no public API for the issuer's display name or the
    /// alternative names (`SecCertificateCopyValues` is macOS only), so
    /// those, and the subject, are read from the certificate's DER
    /// (`SecCertificateCopyData`) by ``X509Reader``.
    public init(_ certificate: SecCertificate) {
        let der = [UInt8](SecCertificateCopyData(certificate) as Data)
        let parsed = X509Reader.read(der)
        subject = parsed?.subject ?? (SecCertificateCopySubjectSummary(certificate) as String?) ?? ""
        issuer = parsed?.issuer ?? ""
        notBefore = SecCertificateCopyNotValidBeforeDate(certificate) as Date?
        notAfter = SecCertificateCopyNotValidAfterDate(certificate) as Date?
        alternativeNames = parsed?.alternativeNames ?? []
    }

    public init(subject: String, issuer: String, notBefore: Date?, notAfter: Date?, alternativeNames: [String]) {
        self.subject = subject
        self.issuer = issuer
        self.notBefore = notBefore
        self.notAfter = notAfter
        self.alternativeNames = alternativeNames
    }
}

/// Reads the subject, issuer and subject alternative names of an X.509
/// certificate (RFC 5280) from its DER encoding. Only what is shown is
/// read; nothing is verified here (the system's trust evaluation does
/// that).
public enum X509Reader {
    public struct Fields: Equatable, Sendable {
        public let subject: String
        public let issuer: String
        public let alternativeNames: [String]
    }

    /// A DER element: its tag and the range of its contents.
    struct Element {
        let tag: UInt8
        let contents: Range<Int>
        let end: Int
    }

    /// Reads one element at `offset`, or `nil` when the encoding is cut
    /// short or uses a length form DER does not allow.
    static func element(_ bytes: [UInt8], at offset: Int) -> Element? {
        guard offset + 2 <= bytes.count else { return nil }
        let tag = bytes[offset]
        var index = offset + 1
        var length = Int(bytes[index])
        index += 1
        if length & 0x80 != 0 {
            let count = length & 0x7F
            guard (1...4).contains(count), index + count <= bytes.count else { return nil }
            length = 0
            for _ in 0..<count {
                length = length << 8 | Int(bytes[index])
                index += 1
            }
        }
        guard index + length <= bytes.count else { return nil }
        return Element(tag: tag, contents: index..<(index + length), end: index + length)
    }

    /// The elements directly inside `range`.
    static func children(_ bytes: [UInt8], in range: Range<Int>) -> [Element]? {
        var result: [Element] = []
        var offset = range.lowerBound
        while offset < range.upperBound {
            guard let child = element(bytes, at: offset), child.end <= range.upperBound else { return nil }
            result.append(child)
            offset = child.end
        }
        return result
    }

    public static func read(_ der: [UInt8]) -> Fields? {
        // Certificate ::= SEQUENCE { tbsCertificate, signatureAlgorithm, signature }
        guard let certificate = element(der, at: 0), certificate.tag == 0x30,
              let parts = children(der, in: certificate.contents), let tbs = parts.first, tbs.tag == 0x30,
              var fields = children(der, in: tbs.contents)
        else { return nil }
        // An explicit [0] version comes first when present.
        if fields.first?.tag == 0xA0 { fields.removeFirst() }
        // serialNumber, signature, issuer, validity, subject, subjectPublicKeyInfo, ...
        guard fields.count >= 6 else { return nil }
        let issuer = name(der, fields[2])
        let subject = name(der, fields[4])
        var alternativeNames: [String] = []
        // extensions [3] EXPLICIT SEQUENCE OF Extension
        if let extensions = fields.dropFirst(6).first(where: { $0.tag == 0xA3 }),
           let list = children(der, in: extensions.contents).flatMap({ $0.first }),
           let entries = children(der, in: list.contents) {
            for entry in entries {
                guard let items = children(der, in: entry.contents), let oid = items.first, oid.tag == 0x06,
                      Array(der[oid.contents]) == subjectAltNameOID,
                      let value = items.last, value.tag == 0x04
                else { continue }
                alternativeNames = generalNames(der, in: value.contents)
            }
        }
        return Fields(subject: subject, issuer: issuer, alternativeNames: alternativeNames)
    }

    /// 2.5.29.17, subjectAltName.
    static let subjectAltNameOID: [UInt8] = [0x55, 0x1D, 0x11]

    /// Short names for the usual attribute types, by OID bytes.
    static let attributeNames: [[UInt8]: String] = [
        [0x55, 0x04, 0x03]: "CN", [0x55, 0x04, 0x06]: "C", [0x55, 0x04, 0x07]: "L",
        [0x55, 0x04, 0x08]: "ST", [0x55, 0x04, 0x0A]: "O", [0x55, 0x04, 0x0B]: "OU",
        [0x55, 0x04, 0x05]: "serialNumber",
    ]

    /// A Name (SEQUENCE OF SET OF AttributeTypeAndValue) as "CN=x, O=y".
    static func name(_ der: [UInt8], _ element: Element) -> String {
        guard element.tag == 0x30, let sets = children(der, in: element.contents) else { return "" }
        var parts: [String] = []
        for set in sets {
            for attribute in children(der, in: set.contents) ?? [] {
                guard let pair = children(der, in: attribute.contents), pair.count == 2, pair[0].tag == 0x06 else { continue }
                let key = attributeNames[Array(der[pair[0].contents])] ?? oidString(Array(der[pair[0].contents]))
                parts.append("\(key)=\(string(der, pair[1]))")
            }
        }
        return parts.joined(separator: ", ")
    }

    /// DNS names ([2]) and IP addresses ([7]) from GeneralNames.
    static func generalNames(_ der: [UInt8], in range: Range<Int>) -> [String] {
        guard let sequence = element(der, at: range.lowerBound), sequence.tag == 0x30,
              let names = children(der, in: sequence.contents)
        else { return [] }
        return names.compactMap { name in
            let bytes = Array(der[name.contents])
            switch name.tag {
            case 0x82: return String(decoding: bytes, as: UTF8.self)
            case 0x87:
                if bytes.count == 4 { return IPAddress.v4(bytes).description }
                if bytes.count == 16 { return IPAddress.v6(bytes).description }
                return nil
            default: return nil
            }
        }
    }

    /// The text of a directory string (UTF8, Printable, IA5, Teletex or
    /// BMP string).
    static func string(_ der: [UInt8], _ element: Element) -> String {
        let bytes = Array(der[element.contents])
        if element.tag == 0x1E {
            // BMPString: UTF-16 big-endian.
            let units = stride(from: 0, to: bytes.count - 1, by: 2).map { UInt16(bytes[$0]) << 8 | UInt16(bytes[$0 + 1]) }
            return String(decoding: units, as: UTF16.self)
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// Dotted form of an OID, e.g. "1.2.840.113549.1.9.1".
    static func oidString(_ bytes: [UInt8]) -> String {
        guard let first = bytes.first else { return "" }
        var parts = [Int(first) / 40, Int(first) % 40]
        var value = 0
        for byte in bytes.dropFirst() {
            value = value << 7 | Int(byte & 0x7F)
            if byte & 0x80 == 0 {
                parts.append(value)
                value = 0
            }
        }
        return parts.map(String.init).joined(separator: ".")
    }
}
