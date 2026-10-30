import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import PhotoPrivacy
@testable import PhotoMetadata

// Auxiliary images (depth, mattes, HDR gain maps) carry their own
// metadata. These fixtures attach them in code with the same tags Apple's
// public API writes, plus planted tags that must not survive.
//
// Pixel formats: Float32 depth ('fdep') and the 8-bit one-component
// format ('L008') write on the iOS 27 Simulator; Float16 depth fails to
// write there, so it is not used.

private let heicTrait = ConditionTrait.enabled(
    if: Fixture.canEncodeHEIC,
    "This Simulator runtime cannot encode HEIC, so HEIC fixtures cannot be built."
)

/// A tag to plant in an auxiliary image's metadata: an XMP path with a
/// standard prefix and a string value.
private struct PlantedTag {
    let path: String
    let value: String

    static let gps = PlantedTag(path: "exif:GPSLatitude", value: "40.6892")
    static let model = PlantedTag(path: "tiff:Model", value: "AuxModel")
}

private enum AuxFixture {
    static let depthFormat: UInt32 = 0x6664_6570 // 'fdep', kCVPixelFormatType_DepthFloat32
    static let oneComponent8: UInt32 = 0x4C30_3038 // 'L008', kCVPixelFormatType_OneComponent8

    /// Metadata with the tags Apple writes for depth data, plus `planted`.
    static func depthMetadata(planting planted: [PlantedTag]) -> CGMutableImageMetadata {
        let metadata = CGImageMetadataCreateMutable()
        CGImageMetadataRegisterNamespaceForPrefix(metadata, AuxiliaryData.depthDataNamespace as CFString, "depthData" as CFString, nil)
        CGImageMetadataRegisterNamespaceForPrefix(metadata, AuxiliaryData.portraitLightingNamespace as CFString, "portraitLightingEffect" as CFString, nil)
        for (path, value) in [
            ("depthData:Accuracy", "relative"),
            ("depthData:Filtered", "False"),
            ("depthData:Quality", "high"),
            ("depthData:PortraitScore", "0.9"),
            ("depthData:PortraitScoreIsHigh", "True"),
            ("portraitLightingEffect:EffectStrength", "0.5"),
        ] {
            CGImageMetadataSetValueWithPath(metadata, nil, path as CFString, value as CFString)
        }
        plant(planted, in: metadata)
        return metadata
    }

    /// Metadata with the tag Apple writes for an HDR gain map, plus
    /// `planted`.
    static func gainMapMetadata(planting planted: [PlantedTag]) -> CGMutableImageMetadata {
        let metadata = CGImageMetadataCreateMutable()
        CGImageMetadataRegisterNamespaceForPrefix(metadata, AuxiliaryData.hdrGainMapNamespace as CFString, "HDRGainMap" as CFString, nil)
        CGImageMetadataSetValueWithPath(metadata, nil, "HDRGainMap:HDRGainMapVersion" as CFString, 131072 as CFNumber)
        plant(planted, in: metadata)
        return metadata
    }

    private static func plant(_ tags: [PlantedTag], in metadata: CGMutableImageMetadata) {
        for tag in tags {
            CGImageMetadataSetValueWithPath(metadata, nil, tag.path as CFString, tag.value as CFString)
        }
    }

    static func info(width: Int, height: Int, bytesPerPixel: Int, format: UInt32, metadata: CGImageMetadata?) -> [CFString: Any] {
        let data: Data
        if bytesPerPixel == 4 {
            data = [Float32](repeating: 1.25, count: width * height).withUnsafeBytes { Data($0) }
        } else {
            data = Data((0..<(width * height)).map { UInt8($0 % 251) })
        }
        var info: [CFString: Any] = [
            kCGImageAuxiliaryDataInfoData: data,
            kCGImageAuxiliaryDataInfoDataDescription: [
                kCGImagePropertyWidth: width,
                kCGImagePropertyHeight: height,
                kCGImagePropertyBytesPerRow: width * bytesPerPixel,
                kCGImagePropertyPixelFormat: format,
            ],
        ]
        if let metadata {
            info[kCGImageAuxiliaryDataInfoMetadata] = metadata
        }
        return info
    }

    /// Writes a fixture with ``Fixture/fullProperties`` on the main image
    /// and a depth map, a portrait matte and an Apple HDR gain map.
    static func write(
        _ format: Fixture.Format,
        in directory: URL,
        depthPlanting: [PlantedTag] = [],
        gainMapPlanting: [PlantedTag] = []
    ) throws -> URL {
        let url = directory.appending(path: "Aux").appendingPathExtension(format.fileExtension)
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, format.type.identifier as CFString, 1, nil) else {
            throw FixtureError.cannotEncode(format)
        }
        CGImageDestinationAddImage(destination, Fixture.makeImage(), Fixture.fullProperties as CFDictionary)
        CGImageDestinationAddAuxiliaryDataInfo(destination, kCGImageAuxiliaryDataTypeDepth, info(
            width: 16, height: 12, bytesPerPixel: 4, format: depthFormat,
            metadata: depthMetadata(planting: depthPlanting)
        ) as CFDictionary)
        CGImageDestinationAddAuxiliaryDataInfo(destination, kCGImageAuxiliaryDataTypePortraitEffectsMatte, info(
            width: 16, height: 12, bytesPerPixel: 1, format: oneComponent8, metadata: nil
        ) as CFDictionary)
        CGImageDestinationAddAuxiliaryDataInfo(destination, kCGImageAuxiliaryDataTypeHDRGainMap, info(
            width: 24, height: 16, bytesPerPixel: 1, format: oneComponent8,
            metadata: gainMapMetadata(planting: gainMapPlanting)
        ) as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw FixtureError.cannotEncode(format)
        }
        return url
    }

    /// The auxiliary info dictionary of one type in a file's primary image.
    static func info(of url: URL, type: CFString) -> [CFString: Any]? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), type) as? [CFString: Any]
    }

    /// Every tag in the metadata of one auxiliary type, recursively, as
    /// namespace and name, without ImageIO's own flags.
    static func tags(of url: URL, type: CFString) -> [AuxiliaryData.TagName] {
        guard let info = info(of: url, type: type), let metadata = AuxiliaryData.metadata(of: info) else { return [] }
        var tags: [AuxiliaryData.TagName] = []
        CGImageMetadataEnumerateTagsUsingBlock(metadata, nil, [kCGImageMetadataEnumerateRecursively: true] as CFDictionary) { _, tag in
            let namespace = CGImageMetadataTagCopyNamespace(tag) as String? ?? ""
            let name = CGImageMetadataTagCopyName(tag) as String? ?? ""
            if namespace != AuxiliaryData.imageIONamespace {
                tags.append(AuxiliaryData.TagName(namespace: namespace, name: name))
            }
            return true
        }
        return tags
    }

    static func allowlist(for type: CFString) -> Set<AuxiliaryData.TagName> {
        AuxiliaryData.entries.first { $0.type == type }?.allowed ?? []
    }
}

private let exifNamespace = kCGImageMetadataNamespaceExif as String
private let tiffNamespace = kCGImageMetadataNamespaceTIFF as String

/// The main image keeps its orientation and color profile.
private func expectMainImageAppearanceKept(_ url: URL) {
    let properties = Fixture.properties(of: url)
    #expect((properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue == Fixture.orientation)
    #expect(properties[kCGImagePropertyProfileName] as? String == Fixture.profileName)
}

// MARK: - GPS planted in depth metadata

private func checkGPSInDepthRemoved(_ format: Fixture.Format, mode: StripMode) async throws {
    try await withTemporaryDirectory { directory in
        let input = try AuxFixture.write(format, in: directory, depthPlanting: [.gps])
        #expect(AuxFixture.tags(of: input, type: kCGImageAuxiliaryDataTypeDepth).contains { $0.name == "GPSLatitude" })

        let result = try PhotoMetadataStripper.strip(input, mode: mode, outputDirectory: directory)
        let depthTags = AuxFixture.tags(of: result.outputURL, type: kCGImageAuxiliaryDataTypeDepth)

        #expect(!depthTags.contains { $0.namespace == exifNamespace || $0.name.contains("GPS") })
        // The map itself survives, through the re-encode path.
        #expect(result.wasReencoded)
        #expect(result.keptAuxiliary.contains(.depth))
        #expect(!result.removedAuxiliary.contains(.depth))
        expectMainImageAppearanceKept(result.outputURL)
    }
}

@Test(arguments: StripMode.allCases)
func gpsInJPEGDepthMetadataIsRemoved(mode: StripMode) async throws {
    try await checkGPSInDepthRemoved(.jpeg, mode: mode)
}

@Test(heicTrait, arguments: StripMode.allCases)
func gpsInHEICDepthMetadataIsRemoved(mode: StripMode) async throws {
    try await checkGPSInDepthRemoved(.heic, mode: mode)
}

// MARK: - Camera model planted in gain-map metadata

private func checkModelInGainMapRemovedByRemoveAll(_ format: Fixture.Format) async throws {
    try await withTemporaryDirectory { directory in
        let input = try AuxFixture.write(format, in: directory, gainMapPlanting: [.model])
        let result = try PhotoMetadataStripper.strip(input, mode: .allMetadata, outputDirectory: directory)

        let gainTags = AuxFixture.tags(of: result.outputURL, type: kCGImageAuxiliaryDataTypeHDRGainMap)
        #expect(!gainTags.contains { $0.namespace == tiffNamespace })
        #expect(gainTags.contains(AuxiliaryData.TagName(namespace: AuxiliaryData.hdrGainMapNamespace, name: "HDRGainMapVersion")))
        #expect(result.keptAuxiliary.contains(.hdrGainMap))
        expectMainImageAppearanceKept(result.outputURL)
    }
}

@Test func modelInJPEGGainMapIsRemovedByRemoveAll() async throws {
    try await checkModelInGainMapRemovedByRemoveAll(.jpeg)
}

@Test(heicTrait)
func modelInHEICGainMapIsRemovedByRemoveAll() async throws {
    try await checkModelInGainMapRemovedByRemoveAll(.heic)
}

/// A camera model is not location, so Remove Location keeps it and needs
/// no re-encode.
@Test func modelInGainMapStaysWithRemoveLocation() async throws {
    try await withTemporaryDirectory { directory in
        let input = try AuxFixture.write(.jpeg, in: directory, gainMapPlanting: [.model])
        let result = try PhotoMetadataStripper.strip(input, mode: .locationOnly, outputDirectory: directory)
        #expect(!result.wasReencoded)
        #expect(AuxFixture.tags(of: result.outputURL, type: kCGImageAuxiliaryDataTypeHDRGainMap).contains { $0.namespace == tiffNamespace })
    }
}

// MARK: - Clean auxiliary metadata

private func checkCleanAuxiliaryStaysLossless(_ format: Fixture.Format) async throws {
    try await withTemporaryDirectory { directory in
        let input = try AuxFixture.write(format, in: directory)
        let result = try PhotoMetadataStripper.strip(input, mode: .locationOnly, outputDirectory: directory)

        #expect(!result.wasReencoded)
        #expect(result.keptAuxiliary == [.depth, .matte, .hdrGainMap])
        #expect(result.removedAuxiliary.isEmpty)

        // Each map and its Apple tags are still there. Only the Float32
        // depth values are compared byte for byte: ImageIO stores the
        // 8-bit maps (matte, gain map) compressed and may compress them
        // again when it writes the file, even on a lossless copy of the
        // main image, so for those only the size is compared.
        for type in [kCGImageAuxiliaryDataTypeDepth, kCGImageAuxiliaryDataTypePortraitEffectsMatte, kCGImageAuxiliaryDataTypeHDRGainMap] {
            let before = try #require(AuxFixture.info(of: input, type: type))
            let after = try #require(AuxFixture.info(of: result.outputURL, type: type))
            if type == kCGImageAuxiliaryDataTypeDepth {
                #expect(after[kCGImageAuxiliaryDataInfoData] as? Data == before[kCGImageAuxiliaryDataInfoData] as? Data, "Depth data changed")
            } else {
                #expect((after[kCGImageAuxiliaryDataInfoData] as? Data)?.count == (before[kCGImageAuxiliaryDataInfoData] as? Data)?.count, "\(type) size changed")
            }
            #expect(Set(AuxFixture.tags(of: result.outputURL, type: type)) == Set(AuxFixture.tags(of: input, type: type)))
        }
        #expect(Set(AuxFixture.tags(of: result.outputURL, type: kCGImageAuxiliaryDataTypeDepth)) == AuxFixture.allowlist(for: kCGImageAuxiliaryDataTypeDepth))

        // The main image lost its location as usual.
        #expect(!result.after.hasLocation)
        expectMainImageAppearanceKept(result.outputURL)
    }
}

@Test func cleanJPEGAuxiliaryStaysLosslessWithRemoveLocation() async throws {
    try await checkCleanAuxiliaryStaysLossless(.jpeg)
}

@Test(heicTrait)
func cleanHEICAuxiliaryStaysLosslessWithRemoveLocation() async throws {
    try await checkCleanAuxiliaryStaysLossless(.heic)
}

// MARK: - Re-encode path

/// HEIC "Remove All" always re-encodes when the main image has an XMP
/// item with personal tags; JPEG re-encodes here because of the planted
/// auxiliary tags. Either way, the maps come back with allowlisted tags
/// only.
private func checkReencodeKeepsAllowlistedAuxiliary(_ format: Fixture.Format) async throws {
    try await withTemporaryDirectory { directory in
        let input = try AuxFixture.write(
            format,
            in: directory,
            depthPlanting: [.gps, .model, PlantedTag(path: "exifEX:BodySerialNumber", value: "SN-123")],
            gainMapPlanting: [.model]
        )
        let result = try PhotoMetadataStripper.strip(input, mode: .allMetadata, outputDirectory: directory)

        #expect(result.wasReencoded)
        #expect(result.keptAuxiliary == [.depth, .matte, .hdrGainMap])
        #expect(result.removedAuxiliary.isEmpty)

        for type in [kCGImageAuxiliaryDataTypeDepth, kCGImageAuxiliaryDataTypePortraitEffectsMatte, kCGImageAuxiliaryDataTypeHDRGainMap] {
            let tags = Set(AuxFixture.tags(of: result.outputURL, type: type))
            #expect(tags.isSubset(of: AuxFixture.allowlist(for: type)), "Unexpected tags for \(type): \(tags)")
        }
        // The allowlisted tags themselves are carried over.
        #expect(Set(AuxFixture.tags(of: result.outputURL, type: kCGImageAuxiliaryDataTypeDepth)) == AuxFixture.allowlist(for: kCGImageAuxiliaryDataTypeDepth))

        // The depth values are unchanged by the re-encode.
        let before = try #require(AuxFixture.info(of: input, type: kCGImageAuxiliaryDataTypeDepth))
        let after = try #require(AuxFixture.info(of: result.outputURL, type: kCGImageAuxiliaryDataTypeDepth))
        #expect(after[kCGImageAuxiliaryDataInfoData] as? Data == before[kCGImageAuxiliaryDataInfoData] as? Data)

        #expect(result.after.isClean)
        expectMainImageAppearanceKept(result.outputURL)
    }
}

@Test func reencodedJPEGKeepsAuxiliaryWithAllowlistedMetadata() async throws {
    try await checkReencodeKeepsAllowlistedAuxiliary(.jpeg)
}

@Test(heicTrait)
func reencodedHEICKeepsAuxiliaryWithAllowlistedMetadata() async throws {
    try await checkReencodeKeepsAllowlistedAuxiliary(.heic)
}

/// PNG cannot store auxiliary images, so a re-encoded PNG reports none
/// kept; a PNG fixture has none to begin with, so nothing is reported lost.
@Test func pngHasNoAuxiliaryData() async throws {
    try await withTemporaryDirectory { directory in
        let input = try Fixture.write(.png, in: directory)
        let result = try PhotoMetadataStripper.strip(input, mode: .allMetadata, outputDirectory: directory)
        #expect(result.keptAuxiliary.isEmpty)
        #expect(result.removedAuxiliary.isEmpty)
    }
}

// MARK: - Classification

@Test(arguments: [
    ("exif:GPSLatitude", kCGImageMetadataNamespaceExif as String, "GPSLatitude", true),
    ("photoshop:City", kCGImageMetadataNamespacePhotoshop as String, "City", true),
    ("Iptc4xmpExt:LocationCreated", kCGImageMetadataNamespaceIPTCExtension as String, "LocationCreated", true),
    ("tiff:Model", kCGImageMetadataNamespaceTIFF as String, "Model", false),
    ("depthData:Quality", AuxiliaryData.depthDataNamespace, "Quality", false),
])
func locationLikeTags(path: String, namespace: String, name: String, expected: Bool) {
    #expect(AuxiliaryData.isLocationLike(path: path, namespace: namespace, name: name) == expected)
}

@Test func everySDKAuxiliaryTypeIsChecked() {
    let types = Set(AuxiliaryData.entries.map { $0.type as String })
    let sdk = Set([
        kCGImageAuxiliaryDataTypeDepth, kCGImageAuxiliaryDataTypeDisparity,
        kCGImageAuxiliaryDataTypePortraitEffectsMatte,
        kCGImageAuxiliaryDataTypeSemanticSegmentationSkinMatte, kCGImageAuxiliaryDataTypeSemanticSegmentationHairMatte,
        kCGImageAuxiliaryDataTypeSemanticSegmentationTeethMatte, kCGImageAuxiliaryDataTypeSemanticSegmentationGlassesMatte,
        kCGImageAuxiliaryDataTypeSemanticSegmentationSkyMatte,
        kCGImageAuxiliaryDataTypeHDRGainMap, kCGImageAuxiliaryDataTypeISOGainMap,
    ].map { $0 as String })
    #expect(types == sdk)
}
