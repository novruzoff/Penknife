import Foundation

/// The result of ``JSONFormatter/validate(_:)``.
public enum JSONValidation: Sendable, Equatable {
    /// The text is a single valid JSON value.
    case valid

    /// The text is not valid JSON.
    ///
    /// - Parameters:
    ///   - message: A readable description of the first problem found.
    ///   - line: The 1-based line of the problem, if known.
    ///   - column: The 1-based column of the problem, counted in Unicode
    ///     scalars, if known.
    case invalid(message: String, line: Int?, column: Int?)
}

/// The error thrown by ``JSONFormatter`` for invalid JSON.
public struct JSONSyntaxError: Error, Sendable, Equatable, LocalizedError {
    /// A readable description of the problem.
    public let message: String

    /// The 1-based line of the problem, if known.
    public let line: Int?

    /// The 1-based column of the problem, counted in Unicode scalars, if
    /// known.
    public let column: Int?

    /// Creates an error with a message and an optional position.
    public init(message: String, line: Int?, column: Int?) {
        self.message = message
        self.line = line
        self.column = column
    }

    public var errorDescription: String? {
        if let line, let column {
            "\(message) (line \(line), column \(column))"
        } else {
            message
        }
    }
}

/// Validates, pretty-prints and minifies JSON text.
///
/// The formatter never converts JSON into Foundation objects. It
/// tokenizes the input and re-emits the tokens with new whitespace, so
/// object key order, number literals such as `1.0`, `1e10` or integers
/// beyond 64 bits, and string contents including escape sequences are
/// preserved exactly. Validation follows RFC 8259: any JSON value is
/// allowed at the top level, and comments, trailing commas, single quotes
/// and unquoted keys are rejected. There is no nesting limit; the parser
/// does not recurse.
public enum JSONFormatter {
    /// Returns `json` with one value or key per line, indented by `indent`
    /// spaces per level. Empty objects and arrays stay on one line as `{}`
    /// and `[]`.
    ///
    /// - Throws: ``JSONSyntaxError`` if `json` is not valid JSON.
    public static func pretty(_ json: String, indent: Int = 2) throws -> String {
        var parser = JSONParser(json, style: .pretty(indent: max(0, indent)))
        return try parser.run()
    }

    /// Returns `json` with all insignificant whitespace removed.
    ///
    /// - Throws: ``JSONSyntaxError`` if `json` is not valid JSON.
    public static func minify(_ json: String) throws -> String {
        var parser = JSONParser(json, style: .minified)
        return try parser.run()
    }

    /// Checks whether `json` is a single valid JSON value.
    public static func validate(_ json: String) -> JSONValidation {
        var parser = JSONParser(json, style: .none)
        do {
            _ = try parser.run()
            return .valid
        } catch let error as JSONSyntaxError {
            return .invalid(message: error.message, line: error.line, column: error.column)
        } catch {
            return .invalid(message: error.localizedDescription, line: nil, column: nil)
        }
    }
}

// MARK: - Scanner

/// One lexical token, holding its exact source text.
private struct JSONToken {
    enum Kind {
        case beginObject, endObject, beginArray, endArray, colon, comma
        case string, number, literal
        /// A run of letters that is not `true`, `false` or `null`, such as
        /// an unquoted key. Reported by the parser, which knows the context.
        case bareWord
        case end
    }

    let kind: Kind
    let text: String
    let line: Int
    let column: Int
}

/// Splits JSON text into tokens, tracking line and column.
private struct JSONScanner {
    private let bytes: [UInt8]
    private var index = 0
    private var line = 1
    private var column = 1

    init(_ text: String) {
        bytes = Array(text.utf8)
    }

    /// Consumes and returns the next token.
    mutating func next() throws -> JSONToken {
        skipWhitespace()
        let startLine = line
        let startColumn = column

        func token(_ kind: JSONToken.Kind, from start: Int) -> JSONToken {
            JSONToken(
                kind: kind,
                text: String(decoding: bytes[start..<index], as: UTF8.self),
                line: startLine,
                column: startColumn
            )
        }

        func error(_ message: String) -> JSONSyntaxError {
            JSONSyntaxError(message: message, line: startLine, column: startColumn)
        }

        guard index < bytes.count else {
            return JSONToken(kind: .end, text: "", line: startLine, column: startColumn)
        }

        let start = index
        let byte = bytes[index]
        switch byte {
        case UInt8(ascii: "{"): advance(); return token(.beginObject, from: start)
        case UInt8(ascii: "}"): advance(); return token(.endObject, from: start)
        case UInt8(ascii: "["): advance(); return token(.beginArray, from: start)
        case UInt8(ascii: "]"): advance(); return token(.endArray, from: start)
        case UInt8(ascii: ":"): advance(); return token(.colon, from: start)
        case UInt8(ascii: ","): advance(); return token(.comma, from: start)
        case UInt8(ascii: "\""):
            try scanString(error: error)
            return token(.string, from: start)
        case UInt8(ascii: "-"), UInt8(ascii: "0")...UInt8(ascii: "9"):
            try scanNumber(error: error)
            return token(.number, from: start)
        case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "_"):
            while index < bytes.count, isWordByte(bytes[index]) { advance() }
            let word = token(.bareWord, from: start)
            if ["true", "false", "null"].contains(word.text) {
                return token(.literal, from: start)
            }
            return word
        default:
            let character = String(decoding: bytes[start..<scalarEnd(from: start)], as: UTF8.self)
            if character == "'" {
                throw error("Strings must use double quotes, not single quotes.")
            }
            if character == "/" {
                throw error("Comments are not allowed in JSON.")
            }
            throw error("Unexpected character '\(character)'.")
        }
    }

    private mutating func scanString(error: (String) -> JSONSyntaxError) throws {
        advance() // Opening quote.
        while index < bytes.count {
            let byte = bytes[index]
            switch byte {
            case UInt8(ascii: "\""):
                advance()
                return
            case UInt8(ascii: "\\"):
                let escapeLine = line
                let escapeColumn = column
                advance()
                guard index < bytes.count else { break }
                let escaped = bytes[index]
                switch escaped {
                case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"),
                     UInt8(ascii: "b"), UInt8(ascii: "f"), UInt8(ascii: "n"),
                     UInt8(ascii: "r"), UInt8(ascii: "t"):
                    advance()
                case UInt8(ascii: "u"):
                    advance()
                    for _ in 0..<4 {
                        guard index < bytes.count, isHexDigit(bytes[index]) else {
                            throw JSONSyntaxError(
                                message: String(localized: "Invalid \\u escape; expected four hexadecimal digits.", bundle: .module),
                                line: escapeLine,
                                column: escapeColumn
                            )
                        }
                        advance()
                    }
                default:
                    throw JSONSyntaxError(
                        message: String(localized: "Invalid escape sequence in string.", bundle: .module),
                        line: escapeLine,
                        column: escapeColumn
                    )
                }
            case 0x00..<0x20:
                throw JSONSyntaxError(
                    message: String(localized: "Line breaks and control characters must be escaped inside strings.", bundle: .module),
                    line: line,
                    column: column
                )
            default:
                advance()
            }
        }
        throw error("Unterminated string.")
    }

    private mutating func scanNumber(error: (String) -> JSONSyntaxError) throws {
        if bytes[index] == UInt8(ascii: "-") { advance() }

        guard index < bytes.count, isDigit(bytes[index]) else {
            throw error("Invalid number.")
        }
        if bytes[index] == UInt8(ascii: "0") {
            advance()
            if index < bytes.count, isDigit(bytes[index]) {
                throw error("Numbers must not have leading zeros.")
            }
        } else {
            while index < bytes.count, isDigit(bytes[index]) { advance() }
        }

        if index < bytes.count, bytes[index] == UInt8(ascii: ".") {
            advance()
            guard index < bytes.count, isDigit(bytes[index]) else {
                throw error("Invalid number; expected digits after the decimal point.")
            }
            while index < bytes.count, isDigit(bytes[index]) { advance() }
        }

        if index < bytes.count, bytes[index] == UInt8(ascii: "e") || bytes[index] == UInt8(ascii: "E") {
            advance()
            if index < bytes.count, bytes[index] == UInt8(ascii: "+") || bytes[index] == UInt8(ascii: "-") {
                advance()
            }
            guard index < bytes.count, isDigit(bytes[index]) else {
                throw error("Invalid number; expected digits in the exponent.")
            }
            while index < bytes.count, isDigit(bytes[index]) { advance() }
        }

        if index < bytes.count, isWordByte(bytes[index]) {
            throw error("Invalid number.")
        }
    }

    private mutating func skipWhitespace() {
        while index < bytes.count {
            switch bytes[index] {
            case UInt8(ascii: " "), UInt8(ascii: "\t"):
                advance()
            case UInt8(ascii: "\n"):
                index += 1
                line += 1
                column = 1
            case UInt8(ascii: "\r"):
                index += 1
                // "\r\n" is one line break; the "\n" case ends it.
                if index < bytes.count, bytes[index] == UInt8(ascii: "\n") { continue }
                line += 1
                column = 1
            default:
                return
            }
        }
    }

    /// Moves past one byte, counting a column per Unicode scalar.
    private mutating func advance() {
        // UTF-8 continuation bytes do not start a new scalar.
        if bytes[index] & 0xC0 != 0x80 { column += 1 }
        index += 1
    }

    /// The index just past the scalar starting at `start`.
    private func scalarEnd(from start: Int) -> Int {
        var end = start + 1
        while end < bytes.count, bytes[end] & 0xC0 == 0x80 { end += 1 }
        return end
    }

    private func isDigit(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
    }

    private func isHexDigit(_ byte: UInt8) -> Bool {
        isDigit(byte)
            || (UInt8(ascii: "a")...UInt8(ascii: "f")).contains(byte)
            || (UInt8(ascii: "A")...UInt8(ascii: "F")).contains(byte)
    }

    private func isWordByte(_ byte: UInt8) -> Bool {
        isDigit(byte)
            || (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte)
            || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
            || byte == UInt8(ascii: "_")
            || byte == UInt8(ascii: ".")
    }
}

// MARK: - Parser and emitter

/// Validates the token stream against the JSON grammar and re-emits the
/// tokens in the requested style in the same pass.
///
/// The parser is iterative, with an explicit stack of open containers, so
/// deeply nested input cannot overflow the call stack.
private struct JSONParser {
    enum Style {
        case pretty(indent: Int)
        case minified
        /// Validate only; produce no output.
        case none
    }

    /// An open object or array.
    private enum Container {
        case object
        case array
    }

    /// What the grammar allows next.
    private enum Expectation {
        /// A value at the top level or after an object key's colon.
        case value
        /// An array element; `first` allows `]` for an empty array.
        case arrayElement(first: Bool)
        /// An object key; `first` allows `}` for an empty object.
        case objectKey(first: Bool)
        /// A `,` or the closing bracket of the innermost container, or the
        /// end of input at the top level.
        case afterValue
    }

    private var scanner: JSONScanner
    private let style: Style
    private var output = ""

    init(_ text: String, style: Style) {
        scanner = JSONScanner(text)
        self.style = style
    }

    mutating func run() throws -> String {
        var stack: [Container] = []
        var expectation = Expectation.value

        while true {
            let token = try scanner.next()

            switch expectation {
            case .value, .arrayElement:
                if case .arrayElement(let first) = expectation, token.kind == .endArray {
                    guard first else { throw error("Trailing commas are not allowed.", at: token) }
                    stack.removeLast()
                    write("]")
                    expectation = .afterValue
                    continue
                }
                if token.kind == .end, stack.isEmpty {
                    throw error("The text is empty; expected a JSON value.", at: token)
                }
                if case .arrayElement = expectation {
                    newline(depth: stack.count)
                }
                switch token.kind {
                case .string, .number, .literal:
                    write(token.text)
                    expectation = .afterValue
                case .beginObject:
                    write("{")
                    stack.append(.object)
                    expectation = .objectKey(first: true)
                case .beginArray:
                    write("[")
                    stack.append(.array)
                    expectation = .arrayElement(first: true)
                case .bareWord:
                    throw error("Unexpected '\(token.text)'. Strings must be in double quotes.", at: token)
                case .end:
                    throw error("Unexpected end of input; expected a value.", at: token)
                case .endObject, .endArray, .colon, .comma:
                    throw error("Unexpected '\(token.text)'; expected a value.", at: token)
                }

            case .objectKey(let first):
                switch token.kind {
                case .string:
                    break
                case .endObject:
                    guard first else { throw error("Trailing commas are not allowed.", at: token) }
                    stack.removeLast()
                    write("}")
                    expectation = .afterValue
                    continue
                case .bareWord, .literal, .number:
                    throw error("Object keys must be strings in double quotes.", at: token)
                case .end:
                    throw error("Unexpected end of input; expected '}'.", at: token)
                default:
                    throw error("Unexpected '\(token.text)'; expected a string key.", at: token)
                }
                newline(depth: stack.count)
                write(token.text)

                let colon = try scanner.next()
                guard colon.kind == .colon else {
                    throw error("Expected ':' after the object key.", at: colon)
                }
                write(isPretty ? ": " : ":")
                expectation = .value

            case .afterValue:
                guard let container = stack.last else {
                    guard token.kind == .end else {
                        throw error("Unexpected '\(token.text)' after the end of the JSON value.", at: token)
                    }
                    return output
                }
                switch (container, token.kind) {
                case (.object, .comma):
                    write(",")
                    expectation = .objectKey(first: false)
                case (.array, .comma):
                    write(",")
                    expectation = .arrayElement(first: false)
                case (.object, .endObject):
                    stack.removeLast()
                    newline(depth: stack.count)
                    write("}")
                case (.array, .endArray):
                    stack.removeLast()
                    newline(depth: stack.count)
                    write("]")
                case (.object, .end):
                    throw error("Unexpected end of input; expected ',' or '}'.", at: token)
                case (.array, .end):
                    throw error("Unexpected end of input; expected ',' or ']'.", at: token)
                case (.object, _):
                    throw error("Expected ',' or '}' after the object value.", at: token)
                case (.array, _):
                    throw error("Expected ',' or ']' after the array element.", at: token)
                }
            }
        }
    }

    private var isPretty: Bool {
        if case .pretty = style { true } else { false }
    }

    private mutating func write(_ text: String) {
        if case .none = style { return }
        output += text
    }

    /// Starts a new line indented for `depth` in pretty style.
    private mutating func newline(depth: Int) {
        guard case .pretty(let indent) = style else { return }
        output += "\n"
        output += String(repeating: " ", count: indent * depth)
    }

    private func error(_ message: String, at token: JSONToken) -> JSONSyntaxError {
        JSONSyntaxError(message: message, line: token.line, column: token.column)
    }
}
