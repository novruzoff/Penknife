import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ColorTools
@testable import ColorToolsUI

// The Color Picker keeps one bitmap, at most about 4 MP in the share sheet
// and 12.5 MP in the app, and shows a screen-sized image. Camera-sized
// photos stay within about 32 MB of bitmap data in the share sheet and
// 100 MB in the app, and a reduced bitmap reads the same colors as the
// full one on a smooth gradient. The screen's model updates only the live
// color during a drag and reports a failed photo transfer.

private let photo12MP = (width: 4032, height: 3024)
private let photo48MP = (width: 8064, height: 6048)

/// A JPEG photo of a smooth gradient: red grows left to right, blue top to
/// bottom, green stays in the middle.
private func writeGradient(width: Int, height: Int, name: String, in folder: URL) throws -> URL {
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ))
    let horizontal = try #require(CGGradient(colorsSpace: space, colors: [
        CGColor(srgbRed: 0, green: 0.5, blue: 0, alpha: 1),
        CGColor(srgbRed: 1, green: 0.5, blue: 0, alpha: 1),
    ] as CFArray, locations: [0, 1]))
    context.drawLinearGradient(horizontal, start: .zero, end: CGPoint(x: width, y: 0), options: [])
    // Blue added over it, growing down the image.
    context.setBlendMode(.plusLighter)
    let vertical = try #require(CGGradient(colorsSpace: space, colors: [
        CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1),
        CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1),
    ] as CFArray, locations: [0, 1]))
    context.drawLinearGradient(vertical, start: .zero, end: CGPoint(x: 0, y: height), options: [])
    let image = try #require(context.makeImage())

    let url = folder.appending(path: name)
    let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
    #expect(CGImageDestinationFinalize(destination))
    return url
}

// MARK: - Memory

@Test(arguments: [photo12MP, photo48MP])
func theShareSheetKeepsOneSmallBitmap(size: (width: Int, height: Int)) async throws {
    try await withFolder { folder in
        let url = try writeGradient(width: size.width, height: size.height, name: "Photo.jpg", in: folder)
        let sampler = try PixelSampler(contentsOf: url, maxPixels: PixelSampler.shareSheetMaxPixels)
        #expect(sampler.width * sampler.height <= PixelSampler.shareSheetMaxPixels)
        #expect(sampler.bitmapByteCount <= 32_000_000, "\(sampler.bitmapByteCount) bytes")
        // Small enough to show as it is: one bitmap, no display copy.
        #expect(sampler.bitmapByteCount == sampler.width * sampler.height * 4)
        #expect(max(sampler.displayImage.width, sampler.displayImage.height) <= PixelSampler.displayMaxLongEdge)
    }
}

@Test(arguments: [photo12MP, photo48MP])
func theAppKeepsAFullSizeBitmapAndAScreenSizedImage(size: (width: Int, height: Int)) async throws {
    try await withFolder { folder in
        let url = try writeGradient(width: size.width, height: size.height, name: "Photo.jpg", in: folder)
        let sampler = try PixelSampler(contentsOf: url, maxPixels: PixelSampler.appScreenMaxPixels)
        // A 12 MP photo at full size; a 48 MP one halved to the same size.
        #expect(sampler.width == 4032 && sampler.height == 3024)
        #expect(sampler.bitmapByteCount <= 100_000_000, "\(sampler.bitmapByteCount) bytes")
        // The display image is a screen-sized copy, not the full bitmap.
        #expect(max(sampler.displayImage.width, sampler.displayImage.height) == PixelSampler.displayMaxLongEdge)
        #expect(sampler.bitmapByteCount < sampler.width * sampler.height * 4 * 2)
    }
}

// MARK: - Accuracy

@Test func aReducedBitmapReadsTheSameColorsOnASmoothGradient() async throws {
    try await withFolder { folder in
        let url = try writeGradient(width: photo12MP.width, height: photo12MP.height, name: "Photo.jpg", in: folder)
        let full = try PixelSampler(contentsOf: url, maxPixels: .max)
        let reduced = try PixelSampler(contentsOf: url, maxPixels: PixelSampler.shareSheetMaxPixels)
        #expect(full.scale == 1)
        #expect(reduced.scale < 1)
        for point in [CGPoint(x: 0.1, y: 0.2), CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.9, y: 0.8), CGPoint(x: 0.3, y: 0.95)] {
            let a = full.color(atFraction: point), b = reduced.color(atFraction: point)
            for (x, y) in [(a.red, b.red), (a.green, b.green), (a.blue, b.blue)] {
                #expect(abs(x - y) <= 0.02, "\(point): \(a) vs \(b)")
            }
        }
    }
}

@Test func theMagnifierReadsTheFullBitmap() async throws {
    try await withFolder { folder in
        let url = try writeGradient(width: 3000, height: 2000, name: "Photo.jpg", in: folder)
        let sampler = try PixelSampler(contentsOf: url, maxPixels: PixelSampler.appScreenMaxPixels)
        // The display copy is reduced, the loupe's pixels are not.
        #expect(sampler.displayImage.width == PixelSampler.displayMaxLongEdge)
        let loupe = try #require(sampler.loupeImage(around: CGPoint(x: 0.5, y: 0.5), pixels: 11))
        #expect(loupe.width == 11 && loupe.height == 11)
    }
}

// MARK: - The screen's model

@MainActor
@Test func aDragUpdatesOnlyTheLiveColorUntilItEnds() async throws {
    try await withFolder { folder in
        let url = try writeGradient(width: 400, height: 300, name: "Photo.jpg", in: folder)
        let model = ColorPickerModel(workParent: folder.appending(path: "Work"))
        await model.loadFile(url)
        let start = model.description

        model.isDragging = true
        model.sample(at: CGPoint(x: 0.95, y: 0.05))
        // The swatch and HEX follow the finger; the value rows wait.
        #expect(model.liveDescription.hex != start.hex)
        #expect(model.description == start)

        model.isDragging = false
        #expect(model.description == model.liveDescription)
        #expect(model.description.hex != start.hex)

        // A tap updates everything at once.
        model.sample(at: CGPoint(x: 0.05, y: 0.95))
        #expect(model.description == model.liveDescription)
    }
}

@MainActor
@Test func aPhotoTransferShowsLoadingAndReportsAFailure() async throws {
    try await withFolder { folder in
        let model = ColorPickerModel(workParent: folder.appending(path: "Work"))
        let first = model.beginTransfer()
        #expect(model.isLoading)
        #expect(model.message == nil)

        // A newer choice replaces the first; the first's failure is ignored.
        let second = model.beginTransfer()
        #expect(!model.isCurrentTransfer(first))
        model.transferFailed("Old", token: first)
        #expect(model.isLoading)
        #expect(model.message == nil)

        model.transferFailed("The photo couldn't be loaded.", token: second)
        #expect(!model.isLoading)
        #expect(model.message == "The photo couldn't be loaded.")
    }
}
