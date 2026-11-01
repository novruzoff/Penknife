import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import PhotoMetadata

// "Location" is GPS and place names, in IPTC and XMP, in the main image and
// in auxiliary images. Fixtures are written in code; every value is made up.

private let heicTrait = ConditionTrait.enabled(
    if: Fixture.canEncodeHEIC,
    "This Simulator runtime cannot encode HEIC, so HEIC fixtures cannot be built."
)

private var iptcPlaceKeys: [CFString] {
    [
        kCGImagePropertyIPTCCity, kCGImagePropertyIPTCSubLocation, kCGImagePropertyIPTCProvinceState,
        kCGImagePropertyIPTCCountryPrimaryLocationCode, kCGImagePropertyIPTCCountryPrimaryLocationName,
    ]
}

private let xmpPlacePaths = [
    "photoshop:City", "photoshop:State", "photoshop:Country",
    "Iptc4xmpCore:Location", "Iptc4xmpCore:CountryCode",
]

/// ``Fixture/fullProperties`` with every IPTC place field added.
private var placeProperties: [CFString: Any] {
    var properties = Fixture.fullProperties
    properties[kCGImagePropertyIPTCDictionary] = [
        kCGImagePropertyIPTCCity: "Faketown",
        kCGImagePropertyIPTCSubLocation: "Old Quay",
        kCGImagePropertyIPTCProvinceState: "Fakeshire",
        kCGImagePropertyIPTCCountryPrimaryLocationCode: "FK",
        kCGImagePropertyIPTCCountryPrimaryLocationName: "Fakeland",
        kCGImagePropertyIPTCKeywords: ["made-up keyword"],
    ]
    return properties
}

private func iptc(of url: URL) -> [CFString: Any] {
    Fixture.properties(of: url)[kCGImagePropertyIPTCDictionary] as? [CFString: Any] ?? [:]
}

private func expectNoLocation(in url: URL) throws {
    let found = iptc(of: url)
    for key in iptcPlaceKeys {
        #expect(found[key] == nil, "\(key) should be gone")
    }
    #expect(Fixture.properties(of: url)[kCGImagePropertyGPSDictionary] == nil)
    let paths = Fixture.xmpPaths(of: url)
    for path in xmpPlacePaths {
        #expect(!paths.contains(path), "\(path) should be gone")
    }
    #expect(!paths.contains { $0.hasPrefix("exif:GPS") })
    #expect(try !ImageMetadataSummary.read(from: url).hasLocation)
    #expect(PhotoMetadataStripper.isFree(of: .locationOnly, at: url))
}

private func expectCameraLensAndDateKept(in url: URL) throws {
    let summary = try ImageMetadataSummary.read(from: url)
    #expect(summary.cameraMake == Fixture.make)
    #expect(summary.cameraModel == Fixture.model)
    #expect(summary.lens == Fixture.lens)
    #expect(summary.captureDate == Fixture.date)
}

// MARK: - IPTC in the main image

private func checkIPTCPlacesAndGPSRemoved(_ format: Fixture.Format) async throws {
    try await withTemporaryDirectory { directory in
        let input = try Fixture.write(format, in: directory, properties: placeProperties)
        for key in iptcPlaceKeys {
            #expect(iptc(of: input)[key] != nil, "The fixture should have \(key)")
        }

        let result = try PhotoMetadataStripper.strip(input, mode: .locationOnly, outputDirectory: directory)

        try expectNoLocation(in: result.outputURL)
        try expectCameraLensAndDateKept(in: result.outputURL)
        #expect(iptc(of: result.outputURL)[kCGImagePropertyIPTCKeywords] != nil)
        #expect(result.removed == [.location])
        // Clean metadata should not cost the image a re-encode.
        #expect(!result.wasReencoded)
    }
}

@Test func jpegIPTCPlacesAndGPSAreRemoved() async throws {
    try await checkIPTCPlacesAndGPSRemoved(.jpeg)
}

@Test(heicTrait)
func heicIPTCPlacesAndGPSAreRemoved() async throws {
    try await checkIPTCPlacesAndGPSRemoved(.heic)
}

/// ImageIO shows content location as `Iptc4xmpCore:IIM2-026` and `-027`,
/// which no name-based check would catch. HEIC does not store these fields.
@Test func jpegContentLocationIsRemovedWithoutReencoding() async throws {
    try await withTemporaryDirectory { directory in
        let input = try Fixture.write(.jpeg, in: directory, properties: [
            kCGImagePropertyIPTCDictionary: [
                kCGImagePropertyIPTCContentLocationCode: ["ABC"],
                kCGImagePropertyIPTCContentLocationName: ["Fake Hall"],
            ],
        ])
        #expect(Fixture.xmpPaths(of: input).contains("Iptc4xmpCore:IIM2-027"))
        #expect(try ImageMetadataSummary.read(from: input).hasLocation)

        let result = try PhotoMetadataStripper.strip(input, mode: .locationOnly, outputDirectory: directory)

        #expect(iptc(of: result.outputURL)[kCGImagePropertyIPTCContentLocationName] == nil)
        #expect(iptc(of: result.outputURL)[kCGImagePropertyIPTCContentLocationCode] == nil)
        #expect(!Fixture.xmpPaths(of: result.outputURL).contains { $0.hasPrefix("Iptc4xmpCore:IIM2") })
        #expect(!result.wasReencoded)
    }
}

@Test(arguments: [Fixture.Format.jpeg, .png])
func pngAndJPEGReencodeKeepsNoPlaceNames(format: Fixture.Format) async throws {
    // PNG always takes the re-encode path; JPEG takes the lossless one.
    try await withTemporaryDirectory { directory in
        let input = try Fixture.write(format, in: directory, properties: placeProperties)
        let result = try PhotoMetadataStripper.strip(input, mode: .locationOnly, outputDirectory: directory)
        try expectNoLocation(in: result.outputURL)
    }
}

// MARK: - XMP in the main image

/// Writes an image whose only metadata is XMP, through ImageIO's metadata
/// call, so nothing comes from a property dictionary.
private func writeXMP(_ format: Fixture.Format, in directory: URL) throws -> URL {
    let url = directory.appending(path: "XMP").appendingPathExtension(format.fileExtension)
    let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, format.type.identifier as CFString, 1, nil))
    let metadata = CGImageMetadataCreateMutable()
    for (path, value) in [
        ("photoshop:City", "Faketown"), ("photoshop:State", "Fakeshire"), ("photoshop:Country", "Fakeland"),
        ("Iptc4xmpCore:Location", "Old Quay"), ("Iptc4xmpCore:CountryCode", "FK"),
        ("tiff:Make", Fixture.make),
    ] {
        #expect(CGImageMetadataSetValueWithPath(metadata, nil, path as CFString, value as CFString))
    }
    CGImageDestinationAddImageAndMetadata(destination, Fixture.makeImage(), metadata, nil)
    guard CGImageDestinationFinalize(destination) else { throw FixtureError.cannotEncode(format) }
    return url
}

private func checkXMPPlacesRemoved(_ format: Fixture.Format) async throws {
    try await withTemporaryDirectory { directory in
        let input = try writeXMP(format, in: directory)
        let paths = Fixture.xmpPaths(of: input)
        for path in xmpPlacePaths {
            try #require(paths.contains(path), "ImageIO should have written \(path)")
        }
        #expect(try ImageMetadataSummary.read(from: input).hasLocation)

        let result = try PhotoMetadataStripper.strip(input, mode: .locationOnly, outputDirectory: directory)

        try expectNoLocation(in: result.outputURL)
        #expect(try ImageMetadataSummary.read(from: result.outputURL).cameraMake == Fixture.make)
    }
}

@Test func jpegXMPPlacesAreRemoved() async throws {
    try await checkXMPPlacesRemoved(.jpeg)
}

@Test(heicTrait)
func heicXMPPlacesAreRemoved() async throws {
    try await checkXMPPlacesRemoved(.heic)
}

// MARK: - Read-back verification

@Test(arguments: [
    (kCGImagePropertyIPTCCity as String, "Faketown"),
    (kCGImagePropertyIPTCSubLocation as String, "Old Quay"),
    (kCGImagePropertyIPTCProvinceState as String, "Fakeshire"),
    (kCGImagePropertyIPTCCountryPrimaryLocationCode as String, "FK"),
    (kCGImagePropertyIPTCCountryPrimaryLocationName as String, "Fakeland"),
])
func verificationFailsWhileAPlaceNameRemains(key: String, value: String) async throws {
    try await withTemporaryDirectory { directory in
        let input = try Fixture.write(.jpeg, in: directory, properties: [
            kCGImagePropertyIPTCDictionary: [key as CFString: value],
        ])
        #expect(try ImageMetadataSummary.read(from: input).hasLocation)
        #expect(!PhotoMetadataStripper.isFree(of: .locationOnly, at: input))
    }
}

// MARK: - Auxiliary images

private enum DepthFixture {
    static let format: UInt32 = 0x6664_6570 // 'fdep', kCVPixelFormatType_DepthFloat32

    /// Writes a photo with ``placeProperties`` and a depth map whose own
    /// metadata names a place.
    static func write(_ fixture: Fixture.Format, planting path: String, in directory: URL) throws -> URL {
        let url = directory.appending(path: "Depth").appendingPathExtension(fixture.fileExtension)
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, fixture.type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, Fixture.makeImage(), placeProperties as CFDictionary)

        let metadata = CGImageMetadataCreateMutable()
        CGImageMetadataRegisterNamespaceForPrefix(metadata, AuxiliaryData.depthDataNamespace as CFString, "depthData" as CFString, nil)
        CGImageMetadataSetValueWithPath(metadata, nil, "depthData:Quality" as CFString, "high" as CFString)
        CGImageMetadataSetValueWithPath(metadata, nil, path as CFString, "Faketown" as CFString)
        CGImageDestinationAddAuxiliaryDataInfo(destination, kCGImageAuxiliaryDataTypeDepth, [
            kCGImageAuxiliaryDataInfoData: [Float32](repeating: 1.25, count: 16 * 12).withUnsafeBytes { Data($0) },
            kCGImageAuxiliaryDataInfoDataDescription: [
                kCGImagePropertyWidth: 16, kCGImagePropertyHeight: 12,
                kCGImagePropertyBytesPerRow: 64, kCGImagePropertyPixelFormat: format,
            ],
            kCGImageAuxiliaryDataInfoMetadata: metadata,
        ] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw FixtureError.cannotEncode(fixture) }
        return url
    }

    static func tagPaths(of url: URL) throws -> [String] {
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        let info = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeDepth) as? [CFString: Any]
        guard let metadata = info.flatMap(AuxiliaryData.metadata(of:)) else { return [] }
        var paths: [String] = []
        CGImageMetadataEnumerateTagsUsingBlock(metadata, nil, nil) { path, _ in
            paths.append(path as String)
            return true
        }
        return paths
    }
}

/// A place in the depth map fails the check on the lossless copy, so this
/// also proves the re-encode fallback drops the main image's place names.
private func checkPlaceInDepthRemoved(_ format: Fixture.Format) async throws {
    try await withTemporaryDirectory { directory in
        let input = try DepthFixture.write(format, planting: "photoshop:City", in: directory)
        #expect(try DepthFixture.tagPaths(of: input).contains("photoshop:City"))
        #expect(!PhotoMetadataStripper.isFree(of: .locationOnly, at: input))

        let result = try PhotoMetadataStripper.strip(input, mode: .locationOnly, outputDirectory: directory)

        #expect(result.wasReencoded)
        try expectNoLocation(in: result.outputURL)
        try expectCameraLensAndDateKept(in: result.outputURL)
        #expect(result.keptAuxiliary == [.depth])
        let paths = try DepthFixture.tagPaths(of: result.outputURL)
        #expect(!paths.contains("photoshop:City"))
        #expect(paths.contains("depthData:Quality"))
    }
}

@Test func placeInJPEGDepthMetadataIsRemoved() async throws {
    try await checkPlaceInDepthRemoved(.jpeg)
}

@Test(heicTrait)
func placeInHEICDepthMetadataIsRemoved() async throws {
    try await checkPlaceInDepthRemoved(.heic)
}

@Test(arguments: ["photoshop:State", "photoshop:Country", "Iptc4xmpCore:Location", "Iptc4xmpCore:CountryCode"])
func everyXMPPlaceFailsTheAuxiliaryCheck(path: String) async throws {
    try await withTemporaryDirectory { directory in
        let input = try DepthFixture.write(.jpeg, planting: path, in: directory)
        let source = try #require(CGImageSourceCreateWithURL(input as CFURL, nil))
        #expect(!AuxiliaryData.isClean(source, mode: .locationOnly))
    }
}

// MARK: - The definition

@Test(arguments: [
    // GPS.
    ("exif:GPSLatitude", kCGImageMetadataNamespaceExif as String, "GPSLatitude", true),
    // The IPTC place fields' XMP forms.
    ("photoshop:City", kCGImageMetadataNamespacePhotoshop as String, "City", true),
    ("photoshop:State", kCGImageMetadataNamespacePhotoshop as String, "State", true),
    ("photoshop:Country", kCGImageMetadataNamespacePhotoshop as String, "Country", true),
    ("Iptc4xmpCore:Location", kCGImageMetadataNamespaceIPTCCore as String, "Location", true),
    ("Iptc4xmpCore:CountryCode", kCGImageMetadataNamespaceIPTCCore as String, "CountryCode", true),
    ("Iptc4xmpCore:IIM2-026", kCGImageMetadataNamespaceIPTCCore as String, "IIM2-026", true),
    ("Iptc4xmpCore:IIM2-027", kCGImageMetadataNamespaceIPTCCore as String, "IIM2-027", true),
    ("Iptc4xmpExt:LocationShown", kCGImageMetadataNamespaceIPTCExtension as String, "LocationShown", true),
    // A custom prefix does not hide a place.
    ("ps:City", kCGImageMetadataNamespacePhotoshop as String, "City", true),
    // Not places: a position in the picture, and a word from elsewhere.
    ("exif:SubjectLocation", kCGImageMetadataNamespaceExif as String, "SubjectLocation", false),
    ("xmpMM:State", "http://ns.adobe.com/xap/1.0/mm/", "State", false),
    ("photoshop:DateCreated", kCGImageMetadataNamespacePhotoshop as String, "DateCreated", false),
    ("tiff:Make", kCGImageMetadataNamespaceTIFF as String, "Make", false),
])
func locationTags(path: String, namespace: String, name: String, expected: Bool) {
    #expect(LocationMetadata.isLocationTag(path: path, namespace: namespace, name: name) == expected)
}

@Test(arguments: [
    ("photoshop:City", MetadataCategory.location),
    ("Iptc4xmpCore:CountryCode", .location),
    ("exif:GPSLatitude", .location),
    ("photoshop:DateCreated", .date),
    ("tiff:Make", .camera),
    ("exif:SubjectLocation", .other),
])
func xmpPathCategories(path: String, expected: MetadataCategory) {
    #expect(MetadataClassifier.category(xmpPath: path) == expected)
}

@Test func iptcKeyCategories() {
    for key in iptcPlaceKeys + [kCGImagePropertyIPTCContentLocationName, kCGImagePropertyIPTCExtLocationCreated] {
        #expect(MetadataClassifier.category(dictionary: kCGImagePropertyIPTCDictionary, key: key) == .location, "\(key)")
    }
    #expect(MetadataClassifier.category(dictionary: kCGImagePropertyIPTCDictionary, key: kCGImagePropertyIPTCKeywords) == .other)
    #expect(MetadataClassifier.category(dictionary: kCGImagePropertyIPTCDictionary, key: kCGImagePropertyIPTCDateCreated) == .date)
    #expect(MetadataClassifier.category(dictionary: kCGImagePropertyGPSDictionary, key: kCGImagePropertyGPSLatitude) == .location)
}

@Test func removingLocationKeepsEverythingElse() {
    let removed = LocationMetadata.removingLocation(from: placeProperties)
    #expect(removed[kCGImagePropertyGPSDictionary] == nil)
    let kept = removed[kCGImagePropertyIPTCDictionary] as? [CFString: Any]
    #expect(kept?.count == 1)
    #expect(kept?[kCGImagePropertyIPTCKeywords] != nil)
    #expect(removed[kCGImagePropertyTIFFDictionary] != nil)
    #expect(removed[kCGImagePropertyExifDictionary] != nil)
}

@Test func anIPTCDictionaryOfOnlyPlacesIsDroppedEntirely() {
    let removed = LocationMetadata.removingLocation(from: [
        kCGImagePropertyIPTCDictionary: [kCGImagePropertyIPTCCity: "Faketown"],
    ])
    #expect(removed[kCGImagePropertyIPTCDictionary] == nil)
}
