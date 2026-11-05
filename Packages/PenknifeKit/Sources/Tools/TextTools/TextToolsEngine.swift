import Foundation
import PenknifeCore

/// The operations ``TextToolsEngine`` can run from the share sheet or a
/// job handoff, selected with the ``TextToolsEngine/operationOptionKey``
/// option.
public enum TextOperation: String, Sendable, Codable, CaseIterable {
    /// Counts characters, words, lines and paragraphs.
    case statistics
    /// Converts to ``TextCase/upper``.
    case upperCase
    /// Converts to ``TextCase/lower``.
    case lowerCase
    /// Converts to ``TextCase/title``.
    case titleCase
    /// Converts to ``TextCase/sentence``.
    case sentenceCase
    /// Converts to ``TextCase/camel``.
    case camelCase
    /// Converts to ``TextCase/pascal``.
    case pascalCase
    /// Converts to ``TextCase/snake``.
    case snakeCase
    /// Converts to ``TextCase/kebab``.
    case kebabCase
    /// Converts to ``TextCase/constant``.
    case constantCase
    /// Pretty-prints JSON with key order and literals preserved.
    case jsonPretty
    /// Minifies JSON with key order and literals preserved.
    case jsonMinify
    /// Encodes UTF-8 text as standard Base64.
    case base64Encode
    /// Decodes standard or URL-safe Base64 into UTF-8 text.
    case base64Decode
    /// Percent-encodes everything except RFC 3986 unreserved characters.
    case urlEncode
    /// Decodes percent-encoded text.
    case urlDecode
    /// Shows a JWT's header and payload without verifying its signature.
    case jwtDecode
    /// Computes an MD5 digest.
    case md5
    /// Computes a SHA-1 digest.
    case sha1
    /// Computes a SHA-256 digest.
    case sha256
    /// Computes a SHA-384 digest.
    case sha384
    /// Computes a SHA-512 digest.
    case sha512
}

/// Errors thrown by ``TextToolsEngine`` before an operation runs. Errors
/// from the operation itself, such as ``JSONSyntaxError``, are passed
/// through unchanged.
public enum TextToolsError: Error, Sendable, Equatable, LocalizedError {
    /// The engine needs exactly one input; this many were passed.
    case wrongInputCount(Int)

    /// The single input was not text.
    case unsupportedInput(SharedItemKind)

    /// The options did not name an operation.
    case missingOperation

    /// The options named an operation that does not exist.
    case unknownOperation(String)

    public var errorDescription: String? {
        switch self {
        case .wrongInputCount(let count):
            "Text Tools needs exactly one piece of text, but received \(count) items."
        case .unsupportedInput(let kind):
            "Text Tools only accepts text, but received \(kind.rawValue)."
        case .missingOperation:
            "No Text Tools operation was chosen."
        case .unknownOperation(let name):
            "Text Tools has no operation named \"\(name)\"."
        }
    }
}

/// The share-sheet and job-handoff entry point for the Text Tools tool.
///
/// In-app code should call the typed APIs (``TextStatistics``,
/// ``CaseConversion``, ``JSONFormatter``, ``Base64Codec``,
/// ``URLPercentCoding``, ``JWTDecoder`` and ``HashGenerator``) directly.
public struct TextToolsEngine: ToolEngine {
    /// The ``ToolOptions`` key whose value is a ``TextOperation`` raw value.
    public static let operationOptionKey = "operation"

    public static let descriptor = ToolDescriptor(
        id: "textTools",
        title: LocalizedStringResource("Text Tools", bundle: .module),
        summary: LocalizedStringResource("Count, convert, format and decode text.", bundle: .module),
        systemImage: "textformat",
        category: .text,
        tier: .free,
        hasInAppScreen: true,
        share: ShareCapability(acceptedKinds: [.text], maxItems: 1, weight: .light),
        hasAppIntent: false
    )

    public init() {}

    /// Runs the operation named by the ``operationOptionKey`` option on
    /// exactly one `.text` input and returns the result as text.
    ///
    /// - Throws: ``TextToolsError`` for the wrong number or kind of input
    ///   or a missing or unknown operation, or the operation's own error.
    public func run(
        _ inputs: [ToolInput],
        options: ToolOptions,
        context: ToolContext
    ) async throws -> ToolOutput {
        guard inputs.count == 1 else {
            throw TextToolsError.wrongInputCount(inputs.count)
        }
        guard case .text(let text) = inputs[0] else {
            throw TextToolsError.unsupportedInput(inputs[0].kind)
        }
        guard let name = options[Self.operationOptionKey] else {
            throw TextToolsError.missingOperation
        }
        guard let operation = TextOperation(rawValue: name) else {
            throw TextToolsError.unknownOperation(name)
        }
        return .text(try Self.perform(operation, on: text))
    }

    /// Runs one operation on `text`.
    static func perform(_ operation: TextOperation, on text: String) throws -> String {
        switch operation {
        case .statistics: summary(of: TextStatistics.analyze(text))
        case .upperCase: CaseConversion.convert(text, to: .upper)
        case .lowerCase: CaseConversion.convert(text, to: .lower)
        case .titleCase: CaseConversion.convert(text, to: .title)
        case .sentenceCase: CaseConversion.convert(text, to: .sentence)
        case .camelCase: CaseConversion.convert(text, to: .camel)
        case .pascalCase: CaseConversion.convert(text, to: .pascal)
        case .snakeCase: CaseConversion.convert(text, to: .snake)
        case .kebabCase: CaseConversion.convert(text, to: .kebab)
        case .constantCase: CaseConversion.convert(text, to: .constant)
        case .jsonPretty: try JSONFormatter.pretty(text)
        case .jsonMinify: try JSONFormatter.minify(text)
        case .base64Encode: Base64Codec.encode(text)
        case .base64Decode: try Base64Codec.decode(text)
        case .urlEncode: URLPercentCoding.encode(text)
        case .urlDecode: try URLPercentCoding.decode(text)
        case .jwtDecode: summary(of: try JWTDecoder.decode(text))
        case .md5: HashGenerator.hash(text, using: .md5)
        case .sha1: HashGenerator.hash(text, using: .sha1)
        case .sha256: HashGenerator.hash(text, using: .sha256)
        case .sha384: HashGenerator.hash(text, using: .sha384)
        case .sha512: HashGenerator.hash(text, using: .sha512)
        }
    }

    /// A short plain-text summary of text statistics.
    static func summary(of statistics: TextStatistics) -> String {
        """
        Characters: \(statistics.characters)
        Characters (no spaces): \(statistics.charactersExcludingWhitespace)
        Words: \(statistics.words)
        Lines: \(statistics.lines)
        Paragraphs: \(statistics.paragraphs)
        Reading time: \(statistics.readingTimeMinutes) min
        """
    }

    /// The header and payload of a decoded JWT, labeled as unverified.
    static func summary(of token: DecodedJWT) -> String {
        """
        Signature not verified.

        Header:
        \(token.headerJSON)

        Payload:
        \(token.payloadJSON)
        """
    }
}
