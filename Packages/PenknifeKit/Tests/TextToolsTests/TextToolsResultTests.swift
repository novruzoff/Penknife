import Testing
@testable import TextTools

@Test func groupsContainEveryOperationExactlyOnce() {
    let grouped = TextOperationGroup.allCases.flatMap(\.operations)
    #expect(grouped.count == TextOperation.allCases.count)
    #expect(Set(grouped) == Set(TextOperation.allCases))
}

@Test(arguments: TextOperation.allCases)
func hashAlgorithmIsSetOnlyForHashOperations(_ operation: TextOperation) {
    let isHash = TextOperationGroup.hash.operations.contains(operation)
    #expect((operation.hashAlgorithm != nil) == isHash)
    #expect(operation.hashAlgorithm.map(\.rawValue) == (isHash ? operation.rawValue : nil))
}

@Test func computeReturnsTypedResults() {
    #expect(TextToolsResult.compute(.statistics, on: "one two") == .statistics(TextStatistics.analyze("one two")))
    #expect(TextToolsResult.compute(.titleCase, on: "the HTTP API") == .text("The HTTP API"))
    #expect(TextToolsResult.compute(.jsonMinify, on: "[ 1 ]") == .text("[1]"))
    #expect(TextToolsResult.compute(.sha256, on: "abc") == .hash(
        "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        algorithm: .sha256
    ))

    let token = "eyJhbGciOiJub25lIn0.eyJzdWIiOiJ4In0."
    guard case .jwt(let jwt) = TextToolsResult.compute(.jwtDecode, on: token) else {
        Issue.record("Expected a JWT result")
        return
    }
    #expect(jwt.algorithm == "none")
}

@Test func failuresIncludeJSONPosition() {
    #expect(TextToolsResult.compute(.jsonPretty, on: "{\n  \"a\": 1,\n}") == .failure(
        message: "Trailing commas are not allowed. (line 3, column 1)"
    ))
    guard case .failure = TextToolsResult.compute(.base64Decode, on: "abc$") else {
        Issue.record("Expected a failure")
        return
    }
}

@Test func computeInBackgroundMatchesCompute() async {
    let result = await TextToolsResult.computeInBackground(.snakeCase, on: "parseHTTPResponse")
    #expect(result == .text("parse_http_response"))
}

@Test func copyableTextMatchesEngineOutput() {
    #expect(TextToolsResult.text("x").copyableText == "x")
    #expect(TextToolsResult.hash("abc123", algorithm: .md5).copyableText == "abc123")
    #expect(TextToolsResult.failure(message: "Nope").copyableText == nil)
    #expect(TextToolsResult.compute(.statistics, on: "one two").copyableText?.contains("Words: 2") == true)
    #expect(TextToolsResult.compute(.jwtDecode, on: "eyJhbGciOiJub25lIn0.eyJzdWIiOiJ4In0.")
        .copyableText?.hasPrefix("Signature not verified.") == true)
}
