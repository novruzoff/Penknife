#if DEBUG

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// UI-test support, compiled into Debug builds only: with the
/// ``argument`` launch argument the in-app Color Picker starts with a
/// generated photo, so tests can tap and drag on it without the photo
/// picker. Its color changes across the whole image (hue from left to
/// right, brightness from top to bottom), so every point has its own HEX.
enum ColorPickerFixture {
    static let argument = "-color-picker-fixture"

    static var isRequested: Bool {
        ProcessInfo.processInfo.arguments.contains(argument)
    }

    /// Writes the photo into a new temporary folder and returns it; the
    /// model deletes the folder after copying the photo.
    static func write() throws -> URL {
        let width = 1200, height = 1600
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let bytesPerRow = context.bytesPerRow
        for y in 0..<height {
            // The bitmap's first row is the image's bottom.
            let brightness = 0.35 + 0.65 * Double(y) / Double(height - 1)
            for x in 0..<width {
                let (r, g, b) = hue(Double(x) / Double(width))
                let offset = y * bytesPerRow + x * 4
                pixels[offset] = UInt8(r * brightness * 255)
                pixels[offset + 1] = UInt8(g * brightness * 255)
                pixels[offset + 2] = UInt8(b * brightness * 255)
                pixels[offset + 3] = 255
            }
        }
        guard let image = context.makeImage() else { throw CocoaError(.fileWriteUnknown) }

        let folder = FileManager.default.temporaryDirectory.appending(path: "ColorPickerFixture-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "Gradient.png")
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        return url
    }

    /// A fully saturated hue, 0 to 1, as red, green and blue.
    private static func hue(_ h: Double) -> (Double, Double, Double) {
        let sector = h * 6
        let f = sector - sector.rounded(.down)
        switch Int(sector) % 6 {
        case 0: return (1, f, 0)
        case 1: return (1 - f, 1, 0)
        case 2: return (0, 1, f)
        case 3: return (0, 1 - f, 1)
        case 4: return (f, 0, 1)
        default: return (1, 0, 1 - f)
        }
    }
}

#endif
