#if DEBUG

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// UI-test support, compiled into Debug builds only: with ``argument``,
/// Image Tools in the app starts with two generated photos, so tests can
/// convert, share and save without the photo picker.
enum ImageToolsFixture {
    static let argument = "-image-tools-fixture"

    static var isRequested: Bool {
        ProcessInfo.processInfo.arguments.contains(argument)
    }

    /// Writes two JPEGs into a new temporary folder and returns them.
    static func write() throws -> [URL] {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ImageToolsFixture-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return try [("Sunrise", 0.9), ("Harbor", 0.4)].map { name, shade in
            let width = 800, height = 600
            guard let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { throw CocoaError(.fileWriteUnknown) }
            context.setFillColor(CGColor(srgbRed: shade, green: 0.5, blue: 1 - shade, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            context.fillEllipse(in: CGRect(x: 250, y: 150, width: 300, height: 300))
            guard let image = context.makeImage() else { throw CocoaError(.fileWriteUnknown) }
            let url = folder.appending(path: "\(name).jpg")
            guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
                throw CocoaError(.fileWriteUnknown)
            }
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
            return url
        }
    }
}

#endif
