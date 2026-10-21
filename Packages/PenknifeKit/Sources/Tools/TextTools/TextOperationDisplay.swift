import Foundation

/// The groups shown in the Text Tools operation picker, in display order.
public enum TextOperationGroup: String, Sendable, CaseIterable {
    case statistics
    case textCase
    case json
    case encoding
    case jwt
    case hash

    /// The group's heading in the picker.
    public var title: LocalizedStringResource {
        switch self {
        case .statistics: "Statistics"
        case .textCase: "Case"
        case .json: "JSON"
        case .encoding: "Encode and Decode"
        case .jwt: "JWT"
        case .hash: "Hash"
        }
    }

    /// The operations in this group, in display order. Every
    /// ``TextOperation`` appears in exactly one group.
    public var operations: [TextOperation] {
        switch self {
        case .statistics:
            [.statistics]
        case .textCase:
            [.upperCase, .lowerCase, .titleCase, .sentenceCase, .camelCase,
             .pascalCase, .snakeCase, .kebabCase, .constantCase]
        case .json:
            [.jsonPretty, .jsonMinify]
        case .encoding:
            [.base64Encode, .base64Decode, .urlEncode, .urlDecode]
        case .jwt:
            [.jwtDecode]
        case .hash:
            [.md5, .sha1, .sha256, .sha384, .sha512]
        }
    }
}

extension TextOperation {
    /// The operation's name in the picker.
    public var title: LocalizedStringResource {
        switch self {
        case .statistics: "Statistics"
        case .upperCase: "UPPERCASE"
        case .lowerCase: "lowercase"
        case .titleCase: "Title Case"
        case .sentenceCase: "Sentence case"
        case .camelCase: "camelCase"
        case .pascalCase: "PascalCase"
        case .snakeCase: "snake_case"
        case .kebabCase: "kebab-case"
        case .constantCase: "CONSTANT_CASE"
        case .jsonPretty: "Pretty Print"
        case .jsonMinify: "Minify"
        case .base64Encode: "Base64 Encode"
        case .base64Decode: "Base64 Decode"
        case .urlEncode: "URL Encode"
        case .urlDecode: "URL Decode"
        case .jwtDecode: "Decode JWT"
        case .md5: "MD5"
        case .sha1: "SHA-1"
        case .sha256: "SHA-256"
        case .sha384: "SHA-384"
        case .sha512: "SHA-512"
        }
    }

    /// The hash algorithm this operation computes, or `nil` for
    /// operations that are not hashes.
    public var hashAlgorithm: HashAlgorithm? {
        switch self {
        case .md5: .md5
        case .sha1: .sha1
        case .sha256: .sha256
        case .sha384: .sha384
        case .sha512: .sha512
        default: nil
        }
    }
}

extension HashAlgorithm {
    /// The algorithm's display name, e.g. "SHA-256".
    public var title: LocalizedStringResource {
        switch self {
        case .md5: "MD5"
        case .sha1: "SHA-1"
        case .sha256: "SHA-256"
        case .sha384: "SHA-384"
        case .sha512: "SHA-512"
        }
    }
}
