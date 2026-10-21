import Foundation
import Testing
@testable import TextTools

/// The well-known example token from jwt.io.
private let sampleToken =
    "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIiwibmFtZSI6IkpvaG4gRG9lIiwiaWF0IjoxNTE2MjM5MDIyfQ.SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c"

private func token(header: String = #"{"alg":"none"}"#, payload: String) -> String {
    Base64Codec.encode(header, urlSafe: true) + "." + Base64Codec.encode(payload, urlSafe: true) + "."
}

@Test func decodesSampleToken() throws {
    let jwt = try JWTDecoder.decode(sampleToken)
    #expect(jwt.headerJSON == "{\n  \"alg\": \"HS256\",\n  \"typ\": \"JWT\"\n}")
    #expect(jwt.payloadJSON == "{\n  \"sub\": \"1234567890\",\n  \"name\": \"John Doe\",\n  \"iat\": 1516239022\n}")
    #expect(jwt.algorithm == "HS256")
    #expect(jwt.issuedAt == Date(timeIntervalSince1970: 1_516_239_022))
    #expect(jwt.expiresAt == nil)
    #expect(jwt.notBefore == nil)
}

@Test(arguments: ["Bearer " + sampleToken, "bearer  " + sampleToken, "  \n" + sampleToken + "\n"])
func ignoresBearerPrefixAndWhitespace(_ input: String) throws {
    #expect(try JWTDecoder.decode(input) == JWTDecoder.decode(sampleToken))
}

@Test func readsTimeClaims() throws {
    let jwt = try JWTDecoder.decode(token(payload: #"{"iat":100,"nbf":200,"exp":300}"#))
    #expect(jwt.algorithm == "none")
    #expect(jwt.issuedAt == Date(timeIntervalSince1970: 100))
    #expect(jwt.notBefore == Date(timeIntervalSince1970: 200))
    #expect(jwt.expiresAt == Date(timeIntervalSince1970: 300))
}

@Test func nonNumericClaimsAreTreatedAsMissing() throws {
    let jwt = try JWTDecoder.decode(token(header: #"{"typ":"JWT"}"#, payload: #"{"exp":"soon"}"#))
    #expect(jwt.algorithm == nil)
    #expect(jwt.expiresAt == nil)
}

@Test func isExpiredComparesAgainstExp() throws {
    let jwt = try JWTDecoder.decode(token(payload: #"{"exp":1000}"#))
    #expect(jwt.isExpired(at: Date(timeIntervalSince1970: 999)) == false)
    #expect(jwt.isExpired(at: Date(timeIntervalSince1970: 1000)) == true)
    #expect(jwt.isExpired(at: Date(timeIntervalSince1970: 5000)) == true)

    let future = try JWTDecoder.decode(token(payload: #"{"exp":4102444800}"#))
    #expect(future.isExpired(at: .now) == false)

    let noExpiry = try JWTDecoder.decode(token(payload: #"{"sub":"x"}"#))
    #expect(noExpiry.isExpired(at: .now) == nil)
}

@Test(arguments: [
    ("abc.def", JWTDecoderError.wrongPartCount(2)),
    ("only-one-part", JWTDecoderError.wrongPartCount(1)),
    ("a.b.c.d", JWTDecoderError.wrongPartCount(4)),
    ("@@@.e30.sig", JWTDecoderError.invalidBase64(.header)),
    ("e30.e30$.sig", JWTDecoderError.invalidBase64(.payload)),
    ("e30.bm90IGpzb24.sig", JWTDecoderError.notJSONObject(.payload)),
    ("WzFd.e30.sig", JWTDecoderError.notJSONObject(.header)),
])
func malformedTokensThrow(input: String, expected: JWTDecoderError) {
    #expect(throws: expected) { try JWTDecoder.decode(input) }
}
