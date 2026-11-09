import Foundation
import ImageIO
import PhotoMetadata
import Testing
import UniformTypeIdentifiers
@testable import PhotoPrivacy

// The "Kept" line under a cleaned photo lists the metadata the copy still
// has: shown after Remove Location Only, which leaves camera details and
// the date, and hidden after Remove All Metadata, which leaves nothing.

private func photo(in directory: URL) throws -> URL {
    let url = directory.appending(path: "IMG_0042.jpg")
    let context = try #require(CGContext(data: nil, width: 64, height: 48, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    let image = try #require(context.makeImage())
    let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, [
        kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 40.6892, kCGImagePropertyGPSLatitudeRef: "N", kCGImagePropertyGPSLongitude: 74.0445, kCGImagePropertyGPSLongitudeRef: "W"],
        kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "Apple", kCGImagePropertyTIFFModel: "iPhone"],
        kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:05:01 10:00:00"],
    ] as CFDictionary)
    try #require(CGImageDestinationFinalize(destination))
    return url
}

@Test func removeLocationOnlyKeepsCameraDetailsAndTheDate() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "Kept-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let result = try PhotoMetadataStripper.strip(try photo(in: directory), mode: .locationOnly, outputDirectory: directory)
    #expect(!result.after.categories.isEmpty, "Nothing kept, so no Kept line")
    #expect(!result.after.categories.listTitle.isEmpty)
}

@Test func removeAllMetadataKeepsNothing() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "Kept-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let result = try PhotoMetadataStripper.strip(try photo(in: directory), mode: .allMetadata, outputDirectory: directory)
    #expect(result.after.categories.isEmpty, "Kept: \(result.after.categories.listTitle) after removing everything")
}
