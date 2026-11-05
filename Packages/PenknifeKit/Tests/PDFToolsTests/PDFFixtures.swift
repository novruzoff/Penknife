import CoreGraphics
import CoreText
import Foundation
import ImageIO
import PDFKit
import Testing
import UniformTypeIdentifiers

/// Builds PDFs and images in code; every value is made up.
enum PDFFixture {
    /// Writes a PDF with one page per entry of `pages`: each page has the
    /// given size in points and draws its label as real text. With
    /// `photo`, each page also carries a large, detailed image.
    static func write(
        named name: String,
        pages: [(label: String, size: CGSize)],
        photo: Bool = false,
        userPassword: String? = nil,
        in folder: URL
    ) throws -> URL {
        let url = folder.appending(path: name)
        var info: [CFString: Any] = [:]
        if let userPassword {
            info[kCGPDFContextUserPassword] = userPassword
            info[kCGPDFContextOwnerPassword] = userPassword + "-owner"
        }
        let context = try #require(CGContext(url as CFURL, mediaBox: nil, info as CFDictionary))
        let image = photo ? detailedImage(width: 1600, height: 1600) : nil
        for page in pages {
            var box = CGRect(origin: .zero, size: page.size)
            context.beginPage(mediaBox: &box)
            if let image {
                context.draw(image, in: box.insetBy(dx: 20, dy: 60))
            }
            draw(page.label, at: CGPoint(x: 24, y: 24), in: context)
            context.endPage()
        }
        context.closePDF()
        return url
    }

    /// Text drawn with Core Text, so PDFKit can extract it.
    static func draw(_ text: String, at point: CGPoint, in context: CGContext) {
        let font = CTFontCreateWithName("Helvetica" as CFString, 18, nil)
        let attributed = NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
        ])
        let line = CTLineCreateWithAttributedString(attributed)
        context.textPosition = point
        CTLineDraw(line, context)
    }

    /// An image with fine detail everywhere, which compresses poorly
    /// without loss, like a photo.
    static func detailedImage(width: Int, height: Int) -> CGImage {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        var seed: UInt32 = 12345
        for index in stride(from: 0, to: bytes.count, by: 4) {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let pixel = index / 4
            bytes[index] = UInt8((pixel % width) * 255 / width)
            bytes[index + 1] = UInt8(truncatingIfNeeded: seed >> 24)
            bytes[index + 2] = UInt8((pixel / width) * 255 / height)
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )!
    }

    /// Writes a JPEG or PNG of `width` × `height` pixels.
    static func writeImage(named name: String, width: Int, height: Int, type: UTType = .jpeg, orientation: Int = 1, dpi: Double? = nil, in folder: URL) throws -> URL {
        let url = folder.appending(path: name)
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        var properties: [CFString: Any] = [kCGImagePropertyOrientation: orientation]
        if let dpi {
            properties[kCGImagePropertyDPIWidth] = dpi
            properties[kCGImagePropertyDPIHeight] = dpi
        }
        CGImageDestinationAddImage(destination, detailedImage(width: width, height: height), properties as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return url
    }

    static let a4 = CGSize(width: 595.28, height: 841.89)
    static let letter = CGSize(width: 612, height: 792)
}

/// Runs `body` with a fresh folder that is deleted afterwards.
func withFolder<T>(_ body: (URL) async throws -> T) async throws -> T {
    let folder = FileManager.default.temporaryDirectory.appending(path: "PDFToolsTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    return try await body(folder)
}

/// The text of each page.
func pageTexts(_ url: URL) throws -> [String] {
    let document = try #require(PDFDocument(url: url))
    return (0..<document.pageCount).map { document.page(at: $0)?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
}
