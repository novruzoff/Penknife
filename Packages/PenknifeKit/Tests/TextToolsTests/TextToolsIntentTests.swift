@testable import PenknifeAppIntents
import AppIntents
import Foundation
import Testing
@testable import TextTools

@Test(arguments: [
    (TextTransform.uppercase, "hello world", "HELLO WORLD"),
    (.snakeCase, "Hello World", "hello_world"),
    (.base64Encode, "hi", "aGk="),
    (.base64Decode, "aGk=", "hi"),
    (.urlEncode, "a b", "a%20b"),
    (.minifyJSON, "{ \"a\" : 1 }", "{\"a\":1}"),
    (.sha256, "abc", "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"),
] as [(TextTransform, String, String)])
func theTransformTextIntentUsesTextTools(transform: TextTransform, input: String, expected: String) async throws {
    let result = try await TransformTextIntent(text: input, transform: transform).perform()
    #expect(result.value == expected)
}

@Test func formattingJSONMatchesTheScreen() async throws {
    let json = "{\"b\":[1,2],\"a\":1}"
    #expect(try await TransformTextIntent(text: json, transform: .formatJSON).perform().value == (try JSONFormatter.pretty(json)))
}

@Test func badInputIsReported() async {
    await #expect(throws: (any Error).self) {
        _ = try await TransformTextIntent(text: "not base64!!", transform: .base64Decode).perform()
    }
    await #expect(throws: (any Error).self) {
        _ = try await TransformTextIntent(text: "{", transform: .formatJSON).perform()
    }
}
