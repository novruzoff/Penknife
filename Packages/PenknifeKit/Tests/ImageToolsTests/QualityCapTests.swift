import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ImageTools

// Quality mode never makes a same-format, same-size copy larger than the
// original: an iPhone HEIC saved well below quality 1.0 grew 5.8 MB →
// 20.8 MB at "Quality 100%". A format change may still grow.

/// A photo-like image: smooth color plus fine noise, so encoders can't
/// shrink it to nothing.
private func photo(width: Int, height: Int) throws -> CGImage {
    let space = try #require(CGColorSpace(name: CGColorSpace.displayP3))
    let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    let pixels = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
    var seed: UInt32 = 0x9E37_79B9
    for y in 0..<height {
        let row = y * context.bytesPerRow
        for x in 0..<width {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let noise = Int(seed >> 27) - 16
            let offset = row + x * 4
            pixels[offset] = UInt8(clamping: x * 255 / width + noise)
            pixels[offset + 1] = UInt8(clamping: y * 255 / height + noise)
            pixels[offset + 2] = UInt8(clamping: 128 + noise)
            pixels[offset + 3] = 255
        }
    }
    return try #require(context.makeImage())
}

private func write(_ image: CGImage, as type: UTType, quality: Double, to url: URL) throws {
    let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    try #require(CGImageDestinationFinalize(destination))
}

private func size(_ url: URL) -> Int { (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }

/// Bit depth and color space of a file's primary image.
private func describe(_ url: URL) -> String {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return "?" }
    let depth = properties[kCGImagePropertyDepth].map { "\($0)" } ?? "?"
    let profile = properties[kCGImagePropertyProfileName].map { "\($0)" } ?? "?"
    let width = properties[kCGImagePropertyPixelWidth].map { "\($0)" } ?? "?"
    let height = properties[kCGImagePropertyPixelHeight].map { "\($0)" } ?? "?"
    return "\(width)×\(height), \(depth)-bit, \(profile)"
}

/// The reported case at its real size: a 4284 × 5712 HEIC saved at a
/// camera-like quality, then Image Tools at Quality 100%, Original format.
@Test func aHEICAtQuality100IsNeverLargerThanTheOriginal() async throws {
    try await withTemporaryDirectory { directory in
        let source = directory.appending(path: "IMG_4284x5712.heic")
        try write(try photo(width: 4284, height: 5712), as: .heic, quality: 0.6, to: source)

        // What ImageIO writes at quality 1.0, without the cap.
        let uncapped = directory.appending(path: "uncapped.heic")
        let decoded = try #require(CGImageSourceCreateWithURL(source as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
        try write(decoded, as: .heic, quality: 1.0, to: uncapped)

        var names = Set<String>()
        let result = try ImageProcessor.process(source, options: ImageToolsOptions(format: .original, compression: .quality(1)), outputDirectory: directory, usedNames: &names)

        print("""
        QUALITY-CAP source \(size(source)) bytes (\(describe(source)))
        QUALITY-CAP at 1.0 without the cap \(size(uncapped)) bytes (\(describe(uncapped)))
        QUALITY-CAP result \(result.byteSize) bytes at quality \(result.quality ?? -1), \(result.format.identifier) (\(describe(result.outputURL)))
        """)
        #expect(size(uncapped) > size(source), "The fixture doesn't reproduce the growth")
        #expect(result.format == .heic)
        #expect(result.pixelWidth == 4284 && result.pixelHeight == 5712)
        #expect(result.byteSize <= size(source))
        #expect((result.quality ?? 1) < 1)
        #expect(!result.flags.contains(.targetSizeNotReached))
    }
}

@Test(arguments: [ImageToolsOptions.Format.original, .jpeg])
func aJPEGAtQuality100IsNeverLarger(format: ImageToolsOptions.Format) async throws {
    try await withTemporaryDirectory { directory in
        let source = directory.appending(path: "Photo.jpg")
        try write(try photo(width: 1200, height: 900), as: .jpeg, quality: 0.6, to: source)
        var names = Set<String>()
        let result = try ImageProcessor.process(source, options: ImageToolsOptions(format: format, compression: .quality(1)), outputDirectory: directory, usedNames: &names)
        #expect(result.byteSize <= size(source))
    }
}

@Test func aQualityThatAlreadyFitsIsKept() async throws {
    try await withTemporaryDirectory { directory in
        let source = directory.appending(path: "Photo.jpg")
        try write(try photo(width: 1200, height: 900), as: .jpeg, quality: 0.95, to: source)
        var names = Set<String>()
        let result = try ImageProcessor.process(source, options: ImageToolsOptions(format: .original, compression: .quality(0.5)), outputDirectory: directory, usedNames: &names)
        #expect(result.quality == 0.5)
        #expect(result.byteSize <= size(source))
    }
}

@Test func aFormatChangeMayGrow() async throws {
    try await withTemporaryDirectory { directory in
        let source = directory.appending(path: "Photo.jpg")
        try write(try photo(width: 1200, height: 900), as: .jpeg, quality: 0.6, to: source)
        var names = Set<String>()
        let result = try ImageProcessor.process(source, options: ImageToolsOptions(format: .png, compression: .quality(1)), outputDirectory: directory, usedNames: &names)
        #expect(result.format == .png)
        #expect(result.byteSize > size(source), "PNG is lossless and left as it is")
    }
}

@Test func aResizedCopyIsNotCapped() async throws {
    try await withTemporaryDirectory { directory in
        let source = directory.appending(path: "Photo.jpg")
        try write(try photo(width: 1200, height: 900), as: .jpeg, quality: 0.6, to: source)
        var names = Set<String>()
        let result = try ImageProcessor.process(source, options: ImageToolsOptions(format: .original, resize: .percent(80), compression: .quality(1)), outputDirectory: directory, usedNames: &names)
        #expect(result.quality == 1)
        #expect(result.flags.contains(.resized))
    }
}
