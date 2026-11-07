import Foundation
import ImageIO
import Testing
@testable import PhotoPrivacy
@testable import PhotoMetadata

// Which auxiliary images a photo has is read from the file's description
// (CGImageSourceCopyProperties) instead of by copying each one. These
// check that it gives exactly what the copy-based check gives, and that
// the copy-based check is still used when the description lists nothing.

private enum PresenceFixture {
    enum Contents: String, CaseIterable, CustomTestStringConvertible {
        case gainMapAndDepth, portraitMatte, none
        var testDescription: String { rawValue }

        var expected: Set<AuxiliaryKind> {
            switch self {
            case .gainMapAndDepth: [.hdrGainMap, .depth]
            case .portraitMatte: [.matte]
            case .none: []
            }
        }
    }

    static func info(width: Int, height: Int, bytesPerPixel: Int, format: UInt32) -> CFDictionary {
        [
            kCGImageAuxiliaryDataInfoData: Data(repeating: 7, count: width * height * bytesPerPixel),
            kCGImageAuxiliaryDataInfoDataDescription: [
                kCGImagePropertyWidth: width,
                kCGImagePropertyHeight: height,
                kCGImagePropertyBytesPerRow: width * bytesPerPixel,
                kCGImagePropertyPixelFormat: format,
            ],
        ] as CFDictionary
    }

    static func write(_ contents: Contents, as format: Fixture.Format, in directory: URL) throws -> URL {
        let url = directory.appending(path: contents.rawValue).appendingPathExtension(format.fileExtension)
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, format.type.identifier as CFString, 1, nil) else {
            throw FixtureError.cannotEncode(format)
        }
        CGImageDestinationAddImage(destination, Fixture.makeImage(), Fixture.fullProperties as CFDictionary)
        let depthFloat32: UInt32 = 0x6664_6570 // 'fdep'
        let oneComponent8: UInt32 = 0x4C30_3038 // 'L008'
        switch contents {
        case .gainMapAndDepth:
            CGImageDestinationAddAuxiliaryDataInfo(destination, kCGImageAuxiliaryDataTypeHDRGainMap, info(width: 24, height: 16, bytesPerPixel: 1, format: oneComponent8))
            CGImageDestinationAddAuxiliaryDataInfo(destination, kCGImageAuxiliaryDataTypeDepth, info(width: 16, height: 12, bytesPerPixel: 4, format: depthFloat32))
        case .portraitMatte:
            CGImageDestinationAddAuxiliaryDataInfo(destination, kCGImageAuxiliaryDataTypePortraitEffectsMatte, info(width: 16, height: 12, bytesPerPixel: 1, format: oneComponent8))
        case .none:
            break
        }
        guard CGImageDestinationFinalize(destination) else { throw FixtureError.cannotEncode(format) }
        return url
    }

    static func source(_ url: URL) throws -> (CGImageSource, Int) {
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        return (source, CGImageSourceGetPrimaryImageIndex(source))
    }

    static func fileProperties(_ source: CGImageSource) -> [CFString: Any] {
        CGImageSourceCopyProperties(source, nil) as? [CFString: Any] ?? [:]
    }
}

private func checkPresenceMatchesCopy(_ contents: PresenceFixture.Contents, _ format: Fixture.Format) async throws {
    try await withTemporaryDirectory { directory in
        let url = try PresenceFixture.write(contents, as: format, in: directory)
        let (source, index) = try PresenceFixture.source(url)

        let copied = AuxiliaryData.kinds(in: source, at: index)
        #expect(copied == contents.expected)
        #expect(AuxiliaryData.presentKinds(in: source, at: index) == copied)
        #expect(AuxiliaryKind.present(at: url) == copied)

        // Files with auxiliary images list them, so nothing is copied.
        let listed = AuxiliaryData.listedKinds(in: PresenceFixture.fileProperties(source), at: index)
        if contents == .none {
            #expect(listed == nil)
        } else {
            #expect(listed == copied)
        }
    }
}

@Test(arguments: PresenceFixture.Contents.allCases)
private func jpegPresenceFromPropertiesMatchesCopy(_ contents: PresenceFixture.Contents) async throws {
    try await checkPresenceMatchesCopy(contents, .jpeg)
}

@Test(.enabled(if: Fixture.canEncodeHEIC, "This Simulator runtime cannot encode HEIC."), arguments: PresenceFixture.Contents.allCases)
private func heicPresenceFromPropertiesMatchesCopy(_ contents: PresenceFixture.Contents) async throws {
    try await checkPresenceMatchesCopy(contents, .heic)
}

/// When the description lists no auxiliary images, or one this code does
/// not know, the copy-based check decides.
@Test func propertiesWithoutAuxiliaryInfoFallBackToTheCopy() async throws {
    let depth = kCGImageAuxiliaryDataTypeDepth as String
    func contents(_ images: [[CFString: Any]]) -> [CFString: Any] {
        [kCGImagePropertyFileContentsDictionary: [kCGImagePropertyImages: images]]
    }
    // Nothing listed.
    #expect(AuxiliaryData.listedKinds(in: [:], at: 0) == nil)
    #expect(AuxiliaryData.listedKinds(in: contents([[kCGImagePropertyImageIndex: 0]]), at: 0) == nil)
    #expect(AuxiliaryData.listedKinds(in: contents([[kCGImagePropertyImageIndex: 0, kCGImagePropertyAuxiliaryData: [] as [Any]]]), at: 0) == nil)
    // A type not in the SDK list.
    #expect(AuxiliaryData.listedKinds(in: contents([[
        kCGImagePropertyImageIndex: 0,
        kCGImagePropertyAuxiliaryData: [[kCGImagePropertyAuxiliaryDataType: depth], [kCGImagePropertyAuxiliaryDataType: "kCGImageAuxiliaryDataTypeSomethingNew"]],
    ]]), at: 0) == nil)
    // Another image's list does not count for this one.
    #expect(AuxiliaryData.listedKinds(in: contents([
        [kCGImagePropertyImageIndex: 0],
        [kCGImagePropertyImageIndex: 1, kCGImagePropertyAuxiliaryData: [[kCGImagePropertyAuxiliaryDataType: depth]]],
    ]), at: 0) == nil)
    #expect(AuxiliaryData.listedKinds(in: contents([
        [kCGImagePropertyImageIndex: 0],
        [kCGImagePropertyImageIndex: 1, kCGImagePropertyAuxiliaryData: [[kCGImagePropertyAuxiliaryDataType: depth]]],
    ]), at: 1) == [.depth])

    // A real file whose description lists nothing still gets the copy-based
    // answer: a plain JPEG has no file contents dictionary at all.
    try await withTemporaryDirectory { directory in
        let url = try PresenceFixture.write(.none, as: .jpeg, in: directory)
        let (source, index) = try PresenceFixture.source(url)
        #expect(PresenceFixture.fileProperties(source)[kCGImagePropertyFileContentsDictionary] == nil)
        #expect(AuxiliaryData.presentKinds(in: source, at: index) == AuxiliaryData.kinds(in: source, at: index))
    }
}

/// Photo Privacy reports the same auxiliary data with the cheaper read.
@Test(arguments: [Fixture.Format.jpeg])
func stripReportsAuxiliaryFromTheCheaperRead(_ format: Fixture.Format) async throws {
    try await withTemporaryDirectory { directory in
        let url = try PresenceFixture.write(.gainMapAndDepth, as: format, in: directory)
        let result = try PhotoMetadataStripper.strip(url, mode: .locationOnly, outputDirectory: directory)
        #expect(result.keptAuxiliary.union(result.removedAuxiliary) == [.hdrGainMap, .depth])
    }
}
