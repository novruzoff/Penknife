import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import QRStudio

// MARK: - Renderer

@Test(arguments: QRErrorCorrection.allCases)
func rendererProducesSquareImage(correction: QRErrorCorrection) throws {
    let image = try QRCodeRenderer.cgImage(for: "https://example.com", correction: correction, moduleScale: 4)
    #expect(image.width == image.height)
    #expect(image.width % 4 == 0)
}

@Test func higherModuleScaleGivesLargerImage() throws {
    let small = try QRCodeRenderer.cgImage(for: "Penknife", correction: .medium, moduleScale: 2)
    let large = try QRCodeRenderer.cgImage(for: "Penknife", correction: .medium, moduleScale: 8)
    #expect(large.width == small.width * 4)
}

@Test func overLongPayloadThrows() {
    let tooLong = String(repeating: "x", count: 5000)
    #expect(throws: QRCodeRendererError.payloadTooLong) {
        try QRCodeRenderer.cgImage(for: tooLong, correction: .low, moduleScale: 1)
    }
}

@Test func invalidModuleScaleThrows() {
    #expect(throws: QRCodeRendererError.invalidModuleScale(0)) {
        try QRCodeRenderer.cgImage(for: "x", correction: .low, moduleScale: 0)
    }
}

@Test func pngDataIsAPNG() throws {
    let data = try QRCodeRenderer.pngData(for: "Penknife", correction: .medium, moduleScale: 4)
    #expect(data.starts(with: [0x89, 0x50, 0x4E, 0x47]))
}

// MARK: - Render then decode

@Test(arguments: [
    QRPayload.url(URL(string: "https://www.example.com/article?id=42&utm_source=news")!),
    .text("Hello from Penknife, with ünïcödé and punctuation; yes: really."),
    .wifi(ssid: #"Caf;e, "A":B\C"#, password: #"p;a,s:s"w\d"#, security: .wpa, hidden: true),
    .contact(name: "Appleseed, Jane", phone: "+1 555 0100", email: "jane@example.com", organization: "Example; Inc."),
])
func renderThenDecodeRoundTrips(payload: QRPayload) async throws {
    let image = try QRCodeRenderer.cgImage(for: payload.encodedString, correction: .medium, moduleScale: 8)
    let decoded = try await QRDecoder.decode(image)
    #expect(decoded == [payload.encodedString])
    #expect(decoded.first.map(QRPayload.parse) == payload)
}

@Test func decodingImageWithoutQRReturnsEmpty() async throws {
    let context = try #require(CGContext(
        data: nil, width: 200, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
    ))
    context.setFillColor(gray: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
    context.setFillColor(gray: 0, alpha: 1)
    context.fill(CGRect(x: 50, y: 50, width: 100, height: 40))
    let image = try #require(context.makeImage())
    #expect(try await QRDecoder.decode(image) == [])
}

@Test func decodingNonImageDataThrows() async {
    await #expect(throws: QRDecoderError.unreadableImage) {
        try await QRDecoder.decode(imageData: Data("not an image".utf8))
    }
}
