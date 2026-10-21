import Testing
@testable import TextTools

@Test(arguments: [
    ("a b&c=d/e?f#g", "a%20b%26c%3Dd%2Fe%3Ff%23g"),
    (":@!$'()*+,;[]%", "%3A%40%21%24%27%28%29%2A%2B%2C%3B%5B%5D%25"),
    ("\u{E9}", "%C3%A9"),
])
func encodesReservedAndNonASCIICharacters(input: String, expected: String) {
    #expect(URLPercentCoding.encode(input) == expected)
}

@Test func keepsUnreservedCharacters() {
    let unreserved = "ABCXYZabcxyz0189-._~"
    #expect(URLPercentCoding.encode(unreserved) == unreserved)
}

@Test(arguments: ["caf\u{E9} \u{65E5}\u{672C} \u{1F44B}", "a+b=c&d", "100% sure", ""])
func percentCodingRoundTrips(_ text: String) throws {
    #expect(try URLPercentCoding.decode(URLPercentCoding.encode(text)) == text)
}

@Test(arguments: [
    ("a+b", "a+b"),
    ("a%20b", "a b"),
    ("%c3%a9", "\u{E9}"),
    ("no escapes", "no escapes"),
])
func decodesAndKeepsPlusLiteral(input: String, expected: String) throws {
    #expect(try URLPercentCoding.decode(input) == expected)
}

@Test(arguments: [("%zz", 0), ("abc%2", 3), ("\u{E9}%", 1), ("%", 0)])
func malformedEscapesThrow(input: String, offset: Int) {
    #expect(throws: URLPercentCodingError.malformedEscape(offset: offset)) {
        try URLPercentCoding.decode(input)
    }
}

@Test func invalidUTF8Throws() {
    #expect(throws: URLPercentCodingError.invalidUTF8) { try URLPercentCoding.decode("%FF") }
}
