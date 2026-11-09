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
        case .statistics: LocalizedStringResource("Statistics", bundle: .module)
        case .textCase: LocalizedStringResource("Case", bundle: .module)
        case .json: LocalizedStringResource("JSON", bundle: .module)
        case .encoding: LocalizedStringResource("Encode and Decode", bundle: .module)
        case .jwt: LocalizedStringResource("JWT", bundle: .module)
        case .hash: LocalizedStringResource("Hash", bundle: .module)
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
        case .statistics: LocalizedStringResource("Statistics", bundle: .module)
        case .upperCase: LocalizedStringResource("UPPERCASE", bundle: .module)
        case .lowerCase: LocalizedStringResource("lowercase", bundle: .module)
        case .titleCase: LocalizedStringResource("Title Case", bundle: .module)
        case .sentenceCase: LocalizedStringResource("Sentence case", bundle: .module)
        case .camelCase: LocalizedStringResource("camelCase", bundle: .module)
        case .pascalCase: LocalizedStringResource("PascalCase", bundle: .module)
        case .snakeCase: LocalizedStringResource("snake_case", bundle: .module)
        case .kebabCase: LocalizedStringResource("kebab-case", bundle: .module)
        case .constantCase: LocalizedStringResource("CONSTANT_CASE", bundle: .module)
        case .jsonPretty: LocalizedStringResource("Pretty Print", bundle: .module)
        case .jsonMinify: LocalizedStringResource("Minify", bundle: .module)
        case .base64Encode: LocalizedStringResource("Base64 Encode", bundle: .module)
        case .base64Decode: LocalizedStringResource("Base64 Decode", bundle: .module)
        case .urlEncode: LocalizedStringResource("URL Encode", bundle: .module)
        case .urlDecode: LocalizedStringResource("URL Decode", bundle: .module)
        case .jwtDecode: LocalizedStringResource("Decode JWT", bundle: .module)
        case .md5: LocalizedStringResource("MD5 (Not Secure)", bundle: .module)
        case .sha1: LocalizedStringResource("SHA-1 (Not Secure)", bundle: .module)
        case .sha256: LocalizedStringResource("SHA-256", bundle: .module)
        case .sha384: LocalizedStringResource("SHA-384", bundle: .module)
        case .sha512: LocalizedStringResource("SHA-512", bundle: .module)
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
        case .md5: LocalizedStringResource("MD5", bundle: .module)
        case .sha1: LocalizedStringResource("SHA-1", bundle: .module)
        case .sha256: LocalizedStringResource("SHA-256", bundle: .module)
        case .sha384: LocalizedStringResource("SHA-384", bundle: .module)
        case .sha512: LocalizedStringResource("SHA-512", bundle: .module)
        }
    }
}
