import Foundation
import ImageIO
import PhotoMetadata
import Testing
import UniformTypeIdentifiers
@testable import ImageTools

// Image Tools removes location through the same definition as Photo
// Privacy: GPS and every IPTC place field, with camera and date kept.

private var placeKeys: [CFString] {
    [
        kCGImagePropertyIPTCCity, kCGImagePropertyIPTCSubLocation, kCGImagePropertyIPTCProvinceState,
        kCGImagePropertyIPTCCountryPrimaryLocationCode, kCGImagePropertyIPTCCountryPrimaryLocationName,
    ]
}

private var placeProperties: [CFString: Any] {
    var properties = ImageFixture.richProperties
    properties[kCGImagePropertyIPTCDictionary] = [
        kCGImagePropertyIPTCCity: ImageFixture.city,
        kCGImagePropertyIPTCSubLocation: "Old Quay",
        kCGImagePropertyIPTCProvinceState: "Fakeshire",
        kCGImagePropertyIPTCCountryPrimaryLocationCode: "FK",
        kCGImagePropertyIPTCCountryPrimaryLocationName: "Fakeland",
        kCGImagePropertyIPTCKeywords: ["made-up"],
    ]
    return properties
}

private func convert(_ input: URL, removeLocation: Bool, in directory: URL) throws -> ImageToolsResult {
    let output = directory.appending(path: "Out-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    var used: Set<String> = []
    return try ImageProcessor.process(input, options: ImageToolsOptions(removeLocation: removeLocation), outputDirectory: output, usedNames: &used)
}

private func checkPlacesRemoved(_ type: UTType) async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(type, properties: placeProperties, in: directory)
        let original = ImageFixture.properties(of: input)[kCGImagePropertyIPTCDictionary] as? [CFString: Any] ?? [:]
        for key in placeKeys {
            #expect(original[key] != nil, "The fixture should have \(key)")
        }

        let result = try convert(input, removeLocation: true, in: directory)
        let properties = ImageFixture.properties(of: result.outputURL)
        let iptc = properties[kCGImagePropertyIPTCDictionary] as? [CFString: Any] ?? [:]
        for key in placeKeys {
            #expect(iptc[key] == nil, "\(key) should be gone")
        }
        #expect(properties[kCGImagePropertyGPSDictionary] == nil)
        #expect(iptc[kCGImagePropertyIPTCKeywords] != nil)
        #expect(PhotoMetadataStripper.isFree(of: .locationOnly, at: result.outputURL))
        #expect(result.flags.contains(.locationRemoved))

        let summary = try ImageMetadataSummary.read(from: result.outputURL)
        #expect(!summary.hasLocation)
        #expect(summary.cameraMake == ImageFixture.make)
        #expect(summary.captureDate != nil)
    }
}

@Test func jpegPlaceNamesAreRemoved() async throws {
    try await checkPlacesRemoved(.jpeg)
}

@Test(heicTrait)
func heicPlaceNamesAreRemoved() async throws {
    try await checkPlacesRemoved(.heic)
}

@Test func placeNamesAloneCountAsLocationRemoved() async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.jpeg, properties: [
            kCGImagePropertyIPTCDictionary: [kCGImagePropertyIPTCCity: ImageFixture.city],
        ], in: directory)
        let result = try convert(input, removeLocation: true, in: directory)
        #expect(result.flags.contains(.locationRemoved))
    }
}

@Test func keepingLocationKeepsEveryPlaceName() async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.jpeg, properties: placeProperties, in: directory)
        let result = try convert(input, removeLocation: false, in: directory)
        let iptc = ImageFixture.properties(of: result.outputURL)[kCGImagePropertyIPTCDictionary] as? [CFString: Any] ?? [:]
        for key in placeKeys {
            #expect(iptc[key] != nil, "\(key) should be kept")
        }
        #expect(!result.flags.contains(.locationRemoved))
    }
}

/// The writer and the shared definition agree, field by field.
@Test func metadataToWriteMatchesTheSharedDefinition() {
    let source = placeProperties
    #expect(
        ImageProcessor.metadata(from: source, removeLocation: true)[kCGImagePropertyIPTCDictionary] as? [String: [String]]
            == LocationMetadata.removingLocation(from: source)[kCGImagePropertyIPTCDictionary] as? [String: [String]]
    )
    #expect(ImageProcessor.metadata(from: source, removeLocation: true)[kCGImagePropertyGPSDictionary] == nil)
    #expect(ImageProcessor.metadata(from: source, removeLocation: false)[kCGImagePropertyGPSDictionary] != nil)
}
