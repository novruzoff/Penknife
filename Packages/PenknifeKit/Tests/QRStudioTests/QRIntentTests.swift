@testable import PenknifeAppIntents
import AppIntents
import Foundation
import Testing
@testable import QRStudio

@Test func theQRCodeIntentReturnsAPNGThatDecodes() async throws {
    let file = try #require(try await CreateQRCodeIntent(text: "https://example.com").perform().value)
    #expect(file.filename == "QR Code.png")
    #expect(file.data.starts(with: [0x89, 0x50, 0x4E, 0x47]))
    #expect(try await QRDecoder.decode(imageData: file.data) == ["https://example.com"])
}
