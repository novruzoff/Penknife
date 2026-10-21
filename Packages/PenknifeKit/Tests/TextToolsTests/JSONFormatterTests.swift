import Testing
@testable import TextTools

private let literals = #"{"z":1.0,"a":[1e10,12345678901234567890,-0.5E-3,{"k":"é"}],"m":{},"e":[],"n":null,"t":true,"s":"tab\tq\"x\\/"}"#

private let literalsPretty = #"""
{
  "z": 1.0,
  "a": [
    1e10,
    12345678901234567890,
    -0.5E-3,
    {
      "k": "é"
    }
  ],
  "m": {},
  "e": [],
  "n": null,
  "t": true,
  "s": "tab\tq\"x\\/"
}
"""#

@Test func prettyPreservesKeyOrderAndLiterals() throws {
    #expect(try JSONFormatter.pretty(literals) == literalsPretty)
}

@Test func minifyPreservesKeyOrderAndLiterals() throws {
    #expect(try JSONFormatter.minify(literalsPretty) == literals)
}

@Test func minifyKeepsWhitespaceInsideStrings() throws {
    #expect(try JSONFormatter.minify(#"{ "a b" :  "c  d" ,"e":[ 1 , 2 ] }"#) == #"{"a b":"c  d","e":[1,2]}"#)
}

@Test func prettyHonorsIndent() throws {
    #expect(try JSONFormatter.pretty(#"{"a":[1]}"#, indent: 4) == "{\n    \"a\": [\n        1\n    ]\n}")
}

@Test(arguments: [
    literals,
    literalsPretty,
    #"[[], {}, [[1]], {"a": {"b": {}}}]"#,
    #""just a string""#,
    "  42  ",
    "null",
])
func prettyOfMinifyEqualsPretty(_ json: String) throws {
    #expect(try JSONFormatter.pretty(JSONFormatter.minify(json)) == JSONFormatter.pretty(json))
}

@Test(arguments: [
    ("{}", "{}"),
    ("[]", "[]"),
    (" [ ] ", "[]"),
    ("\"x\"", "\"x\""),
    ("-0", "-0"),
])
func prettyKeepsEmptyContainersAndScalarsOnOneLine(input: String, expected: String) throws {
    #expect(try JSONFormatter.pretty(input) == expected)
}

struct InvalidJSONCase: CustomTestStringConvertible, Sendable {
    let json: String
    let line: Int
    let column: Int
    let testDescription: String

    static let all: [InvalidJSONCase] = [
        InvalidJSONCase(json: #"{"a":1,}"#, line: 1, column: 8, testDescription: "trailing comma in object"),
        InvalidJSONCase(json: "[1,2,]", line: 1, column: 6, testDescription: "trailing comma in array"),
        InvalidJSONCase(json: "{\n  \"a\": 1,\n}", line: 3, column: 1, testDescription: "trailing comma on next line"),
        InvalidJSONCase(json: "{a:1}", line: 1, column: 2, testDescription: "unquoted key"),
        InvalidJSONCase(json: #"{"a": "b"#, line: 1, column: 7, testDescription: "unterminated string"),
        InvalidJSONCase(json: "{'a':1}", line: 1, column: 2, testDescription: "single quotes"),
        InvalidJSONCase(json: "[01]", line: 1, column: 2, testDescription: "leading zero"),
        InvalidJSONCase(json: "[1.]", line: 1, column: 2, testDescription: "missing fraction digits"),
        InvalidJSONCase(json: "[\"a\nb\"]", line: 1, column: 4, testDescription: "raw newline in string"),
        InvalidJSONCase(json: #"["\x"]"#, line: 1, column: 3, testDescription: "invalid escape"),
        InvalidJSONCase(json: "1 2", line: 1, column: 3, testDescription: "content after value"),
        InvalidJSONCase(json: "   ", line: 1, column: 4, testDescription: "empty"),
        InvalidJSONCase(json: #"{"a" 1}"#, line: 1, column: 6, testDescription: "missing colon"),
        InvalidJSONCase(json: "[1 2]", line: 1, column: 4, testDescription: "missing comma"),
        InvalidJSONCase(json: "[1, // note\n2]", line: 1, column: 5, testDescription: "comment"),
        InvalidJSONCase(json: "{\"\u{E9}\": nope}", line: 1, column: 7, testDescription: "bare word value after non-ASCII"),
    ]
}

@Test(arguments: InvalidJSONCase.all)
func invalidJSONThrowsAndValidateReportsPosition(_ testCase: InvalidJSONCase) {
    #expect(throws: JSONSyntaxError.self) { try JSONFormatter.pretty(testCase.json) }
    #expect(throws: JSONSyntaxError.self) { try JSONFormatter.minify(testCase.json) }

    guard case .invalid(let message, let line, let column) = JSONFormatter.validate(testCase.json) else {
        Issue.record("Expected invalid JSON")
        return
    }
    #expect(!message.isEmpty)
    #expect(line == testCase.line)
    #expect(column == testCase.column)
}

@Test(arguments: [literals, literalsPretty, "[]", "0", "\"\\ud83d\\ude00\""])
func validJSONValidates(_ json: String) {
    #expect(JSONFormatter.validate(json) == .valid)
}

@Test func deeplyNestedInputDoesNotOverflowTheStack() throws {
    let depth = 100_000
    let deep = String(repeating: "[", count: depth) + String(repeating: "]", count: depth)
    #expect(try JSONFormatter.minify(deep) == deep)
    #expect(JSONFormatter.validate(String(repeating: "[", count: depth)) != .valid)
}
