import Testing
@testable import TextTools

@Test(arguments: ["", "Hello, world!", "caf\u{E9} \u{FC} \u{65E5}\u{672C} \u{1F44B}", "line one\nline two"])
func base64RoundTrips(_ text: String) throws {
    #expect(try Base64Codec.decode(Base64Codec.encode(text)) == text)
    #expect(try Base64Codec.decode(Base64Codec.encode(text, urlSafe: true)) == text)
}

@Test func base64EncodesKnownValues() {
    #expect(Base64Codec.encode("Hello, world!") == "SGVsbG8sIHdvcmxkIQ==")
    #expect(Base64Codec.encode("??>") == "Pz8+")
    #expect(Base64Codec.encode("???") == "Pz8/")
    #expect(Base64Codec.encode("??>", urlSafe: true) == "Pz8-")
    #expect(Base64Codec.encode("???", urlSafe: true) == "Pz8_")
    #expect(Base64Codec.encode("Hello", urlSafe: true) == "SGVsbG8")
}

@Test(arguments: [
    ("Pz8-", "??>"),
    ("Pz8_", "???"),
    ("SGVsbG8", "Hello"),
    ("SGVsbG8=", "Hello"),
    ("SGU", "He"),
    ("  SGVs\nbG8=\n", "Hello"),
])
func base64DecodesURLSafeUnpaddedAndWhitespace(input: String, expected: String) throws {
    #expect(try Base64Codec.decode(input) == expected)
}

@Test(arguments: ["abc$", "A", "SGVsbG8===", "SG=VsbG8", "=", "SGVsbG8=="])
func invalidBase64Throws(_ input: String) {
    #expect(throws: Base64CodecError.invalidBase64) { try Base64Codec.decode(input) }
}

@Test(arguments: ["/w==", "wyg="])
func nonUTF8BytesThrow(_ input: String) {
    #expect(throws: Base64CodecError.invalidUTF8) { try Base64Codec.decode(input) }
}
