import AppIntents
import Foundation

/// The text changes the Transform Text intent offers.
public enum TextTransform: String, AppEnum {
    case uppercase, lowercase, titleCase, sentenceCase, camelCase, snakeCase, kebabCase
    case base64Encode, base64Decode, urlEncode, urlDecode
    case formatJSON, minifyJSON
    case sha256, sha512

    public static var typeDisplayRepresentation: TypeDisplayRepresentation { "Transformation" }

    public static var caseDisplayRepresentations: [TextTransform: DisplayRepresentation] {
        [
            .uppercase: "UPPERCASE", .lowercase: "lowercase", .titleCase: "Title Case",
            .sentenceCase: "Sentence case", .camelCase: "camelCase", .snakeCase: "snake_case",
            .kebabCase: "kebab-case", .base64Encode: "Base64 Encode", .base64Decode: "Base64 Decode",
            .urlEncode: "URL Encode", .urlDecode: "URL Decode", .formatJSON: "Format JSON",
            .minifyJSON: "Minify JSON", .sha256: "SHA-256 Hash", .sha512: "SHA-512 Hash",
        ]
    }

    /// Applies the transformation with Text Tools' own functions.
    public func apply(to text: String) throws -> String {
        switch self {
        case .uppercase: CaseConversion.convert(text, to: .upper)
        case .lowercase: CaseConversion.convert(text, to: .lower)
        case .titleCase: CaseConversion.convert(text, to: .title)
        case .sentenceCase: CaseConversion.convert(text, to: .sentence)
        case .camelCase: CaseConversion.convert(text, to: .camel)
        case .snakeCase: CaseConversion.convert(text, to: .snake)
        case .kebabCase: CaseConversion.convert(text, to: .kebab)
        case .base64Encode: Base64Codec.encode(text)
        case .base64Decode: try Base64Codec.decode(text)
        case .urlEncode: URLPercentCoding.encode(text)
        case .urlDecode: try URLPercentCoding.decode(text)
        case .formatJSON: try JSONFormatter.pretty(text)
        case .minifyJSON: try JSONFormatter.minify(text)
        case .sha256: HashGenerator.hash(text, using: .sha256)
        case .sha512: HashGenerator.hash(text, using: .sha512)
        }
    }
}

/// Changes text: case, Base64, URL encoding, JSON formatting or a hash.
public struct TransformTextIntent: AppIntent {
    public static let title: LocalizedStringResource = "Transform Text"
    public static let description = IntentDescription("Changes case, encodes or decodes Base64 and URLs, formats JSON or makes a hash, on this device.")
    public static let supportedModes: IntentModes = .background

    @Parameter(title: "Text")
    public var text: String

    @Parameter(title: "Transformation", default: .uppercase)
    public var transform: TextTransform

    public static var parameterSummary: some ParameterSummary {
        Summary("Apply \(\.$transform) to \(\.$text)")
    }

    public init() {}

    public init(text: String, transform: TextTransform) {
        self.text = text
        self.transform = transform
    }

    public func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: try transform.apply(to: text))
    }
}

public struct TextToolsIntentsPackage: AppIntentsPackage {}
