import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import PhotoPrivacy
@testable import PhotoMetadata

/// Formats every Simulator can encode. HEIC has its own tests below,
/// which are skipped when the runtime has no HEIC encoder.
private let alwaysEncodable: [Fixture.Format] = [.jpeg, .png]

private let heicTrait = ConditionTrait.enabled(
    if: Fixture.canEncodeHEIC,
    "This Simulator runtime cannot encode HEIC, so HEIC fixtures cannot be built."
)

// MARK: - Reading

/// Checks that `read()` reports every fake value written into a fixture.
private func checkReadReportsFixture(_ format: Fixture.Format) async throws {
    try await withTemporaryDirectory { directory in
        let url = try Fixture.write(format, in: directory)
        let summary = try ImageMetadataSummary.read(from: url)

        #expect(summary.hasLocation)
        let coordinate = try #require(summary.coordinate)
        #expect(abs(coordinate.latitude - Fixture.latitude) < 0.0001)
        #expect(abs(coordinate.longitude - Fixture.longitude) < 0.0001)
        #expect(summary.cameraMake == Fixture.make)
        #expect(summary.cameraModel == Fixture.model)
        #expect(summary.lens == Fixture.lens)
        #expect(summary.captureDate == Fixture.date)
        #expect(summary.software == Fixture.software)
        #expect(summary.hasOtherMetadata)
        #expect(summary.categories == Set(MetadataCategory.allCases))
    }
}

@Test(arguments: alwaysEncodable)
func readReportsFixtureMetadata(format: Fixture.Format) async throws {
    try await checkReadReportsFixture(format)
}

@Test(heicTrait)
func readReportsHEICFixtureMetadata() async throws {
    try await checkReadReportsFixture(.heic)
}

@Test(arguments: alwaysEncodable)
func readReportsImageWithOnlyOrientationAsClean(format: Fixture.Format) async throws {
    try await withTemporaryDirectory { directory in
        let url = try Fixture.write(format, in: directory, properties: [kCGImagePropertyOrientation: Fixture.orientation])
        let summary = try ImageMetadataSummary.read(from: url)
        #expect(summary.isClean)
        #expect(summary.coordinate == nil)
    }
}

@Test func categoryListTitleUsesDisplayOrder() {
    let categories: Set<MetadataCategory> = [.date, .location, .camera]
    #expect(categories.listTitle == "Location, Camera, Date")
}

// MARK: - All metadata

/// Strips all metadata from a fixture and checks the copy directly with
/// ImageIO, not only through the summary.
private func checkAllMetadataRemoved(_ format: Fixture.Format) async throws {
    try await withTemporaryDirectory { directory in
        let input = try Fixture.write(format, in: directory)
        let result = try PhotoMetadataStripper.strip(input, mode: .allMetadata, outputDirectory: directory)

        #expect(result.before.categories == Set(MetadataCategory.allCases))
        #expect(result.after.isClean)
        #expect(result.removed == Set(MetadataCategory.allCases))
        #expect(try ImageMetadataSummary.read(from: result.outputURL) == result.after)

        let properties = Fixture.properties(of: result.outputURL)
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        #expect(properties[kCGImagePropertyGPSDictionary] == nil)
        #expect(tiff[kCGImagePropertyTIFFMake] == nil)
        #expect(tiff[kCGImagePropertyTIFFModel] == nil)
        #expect(tiff[kCGImagePropertyTIFFSoftware] == nil)
        #expect(tiff[kCGImagePropertyTIFFDateTime] == nil)
        #expect(exif[kCGImagePropertyExifLensModel] == nil)
        #expect(exif[kCGImagePropertyExifLensMake] == nil)
        #expect(exif[kCGImagePropertyExifDateTimeOriginal] == nil)
        #expect(exif[kCGImagePropertyExifUserComment] == nil)
        #expect(properties[kCGImagePropertyIPTCDictionary] == nil)
        #expect(properties[kCGImagePropertyMakerAppleDictionary] == nil)
        #expect(!Fixture.xmpPaths(of: result.outputURL).contains { $0.contains("GPS") })

        // Orientation and color profile survive.
        #expect((properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue == Fixture.orientation)
        #expect(properties[kCGImagePropertyProfileName] as? String == Fixture.profileName)
    }
}

@Test(arguments: alwaysEncodable)
func allMetadataRemovesEverythingButOrientationAndProfile(format: Fixture.Format) async throws {
    try await checkAllMetadataRemoved(format)
}

@Test(heicTrait)
func allMetadataCleansHEIC() async throws {
    try await checkAllMetadataRemoved(.heic)
}

// MARK: - Location only

/// Strips only location from a fixture and checks that the camera
/// details stay.
private func checkLocationOnly(_ format: Fixture.Format) async throws {
    try await withTemporaryDirectory { directory in
        let input = try Fixture.write(format, in: directory)
        let result = try PhotoMetadataStripper.strip(input, mode: .locationOnly, outputDirectory: directory)

        #expect(!result.after.hasLocation)
        #expect(result.after.coordinate == nil)
        #expect(result.removed.contains(.location))
        #expect(!result.removed.contains(.camera))

        // Camera details are still in the file.
        let after = try ImageMetadataSummary.read(from: result.outputURL)
        #expect(after.cameraMake == Fixture.make)
        #expect(after.cameraModel == Fixture.model)
        #expect(after.lens == Fixture.lens)
        #expect(after.captureDate == Fixture.date)
        #expect(after.software == Fixture.software)

        let properties = Fixture.properties(of: result.outputURL)
        #expect(properties[kCGImagePropertyGPSDictionary] == nil)
        #expect(!Fixture.xmpPaths(of: result.outputURL).contains { $0.contains("GPS") })
        #expect((properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue == Fixture.orientation)
        #expect(properties[kCGImagePropertyProfileName] as? String == Fixture.profileName)
    }
}

@Test(arguments: alwaysEncodable)
func locationOnlyRemovesGPSAndKeepsCamera(format: Fixture.Format) async throws {
    try await checkLocationOnly(format)
}

@Test(heicTrait)
func locationOnlyCleansHEIC() async throws {
    try await checkLocationOnly(.heic)
}

// MARK: - Lossless JPEG

@Test(arguments: StripMode.allCases)
func jpegIsCopiedLosslessly(mode: StripMode) async throws {
    try await withTemporaryDirectory { directory in
        let input = try Fixture.write(.jpeg, in: directory)
        let result = try PhotoMetadataStripper.strip(input, mode: mode, outputDirectory: directory)

        #expect(!result.wasReencoded)
        #expect(result.outputURL.pathExtension == "jpg")

        // The decoder produces exactly the same pixels from both files.
        let original = try #require(Fixture.decodedPixels(of: input))
        let cleaned = try #require(Fixture.decodedPixels(of: result.outputURL))
        #expect(cleaned.bytesPerRow == original.bytesPerRow)
        #expect(cleaned.bitmapInfo == original.bitmapInfo)
        #expect(cleaned.data == original.data)
    }
}

// MARK: - Input safety and naming

/// The original's bytes before and after stripping in every mode.
private func checkInputUnchanged(_ format: Fixture.Format) async throws {
    try await withTemporaryDirectory { directory in
        let input = try Fixture.write(format, in: directory)
        let original = try Data(contentsOf: input)

        for mode in StripMode.allCases {
            _ = try PhotoMetadataStripper.strip(input, mode: mode, outputDirectory: directory)
            #expect(try Data(contentsOf: input) == original, "\(format) input changed by \(mode)")
        }
    }
}

@Test(arguments: alwaysEncodable)
func inputFileIsNeverChanged(format: Fixture.Format) async throws {
    try await checkInputUnchanged(format)
}

@Test(heicTrait)
func heicInputFileIsNeverChanged() async throws {
    try await checkInputUnchanged(.heic)
}

@Test func outputIsNamedAfterInputWithCleanSuffix() async throws {
    try await withTemporaryDirectory { directory in
        let input = try Fixture.write(.jpeg, named: "Holiday", in: directory)
        let outputDirectory = directory.appending(path: "Out")
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: false)

        let result = try PhotoMetadataStripper.strip(input, mode: .allMetadata, outputDirectory: outputDirectory)
        #expect(result.outputURL.lastPathComponent == "Holiday (clean).jpg")
        #expect(result.outputURL.deletingLastPathComponent().standardizedFileURL == outputDirectory.standardizedFileURL)
    }
}

@Test func existingOutputNameIsNeverOverwritten() async throws {
    try await withTemporaryDirectory { directory in
        let input = try Fixture.write(.jpeg, named: "Holiday", in: directory)

        // A file already uses the first choice of name.
        let taken = directory.appending(path: "Holiday (clean).jpg")
        let placeholder = Data("not an image".utf8)
        try placeholder.write(to: taken)

        let first = try PhotoMetadataStripper.strip(input, mode: .allMetadata, outputDirectory: directory)
        let second = try PhotoMetadataStripper.strip(input, mode: .allMetadata, outputDirectory: directory)

        #expect(first.outputURL.lastPathComponent == "Holiday (clean) 2.jpg")
        #expect(second.outputURL.lastPathComponent == "Holiday (clean) 3.jpg")
        #expect(try Data(contentsOf: taken) == placeholder)
    }
}

@Test func matchingExtensionKeepsItsSpelling() async throws {
    try await withTemporaryDirectory { directory in
        let written = try Fixture.write(.jpeg, named: "IMG_0001", in: directory)
        let input = directory.appending(path: "IMG_0001.JPEG")
        try FileManager.default.moveItem(at: written, to: input)

        let result = try PhotoMetadataStripper.strip(input, mode: .allMetadata, outputDirectory: directory)
        #expect(result.outputURL.lastPathComponent == "IMG_0001 (clean).JPEG")
    }
}

@Test(arguments: [
    ("photo.HEIC", "public.heic", "HEIC"),
    ("photo.jpeg", "public.jpeg", "jpeg"),
    ("photo.gif", "public.jpeg", "jpg"),
    ("photo", "public.png", "png"),
])
func fileExtensionFollowsWrittenFormat(name: String, typeIdentifier: String, expected: String) {
    let input = URL(filePath: "/tmp").appending(path: name)
    #expect(PhotoMetadataStripper.fileExtension(for: input, typeIdentifier: typeIdentifier) == expected)
}

@Test func reencodedPNGStaysPNG() async throws {
    try await withTemporaryDirectory { directory in
        let input = try Fixture.write(.png, in: directory)
        let result = try PhotoMetadataStripper.strip(input, mode: .allMetadata, outputDirectory: directory)
        #expect(result.outputURL.pathExtension == "png")
        #expect(UTType(filenameExtension: result.outputURL.pathExtension) == .png)
    }
}

// MARK: - Unsupported input

@Test func textFileIsRejected() async throws {
    try await withTemporaryDirectory { directory in
        let url = directory.appending(path: "notes.txt")
        try Data("These are not pixels.".utf8).write(to: url)

        #expect(throws: PhotoPrivacyError.notAnImage(name: "notes.txt")) {
            try PhotoMetadataStripper.strip(url, mode: .allMetadata, outputDirectory: directory)
        }
        #expect(throws: PhotoPrivacyError.notAnImage(name: "notes.txt")) {
            try ImageMetadataSummary.read(from: url)
        }
    }
}

@Test func fileWithImageExtensionButOtherDataIsRejected() async throws {
    try await withTemporaryDirectory { directory in
        let url = directory.appending(path: "fake.jpg")
        try Data((0..<256).map { UInt8($0) }).write(to: url)
        #expect(throws: PhotoPrivacyError.self) {
            try PhotoMetadataStripper.strip(url, mode: .allMetadata, outputDirectory: directory)
        }
        // Nothing was written next to it.
        let contents = try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))
        #expect(contents == ["fake.jpg"])
    }
}

@Test func emptyFileIsRejected() async throws {
    try await withTemporaryDirectory { directory in
        let url = directory.appending(path: "empty.png")
        try Data().write(to: url)
        #expect(throws: PhotoPrivacyError.notAnImage(name: "empty.png")) {
            try PhotoMetadataStripper.strip(url, mode: .allMetadata, outputDirectory: directory)
        }
    }
}

@Test func folderIsRejectedAsUnreadable() async throws {
    try await withTemporaryDirectory { directory in
        let folder = directory.appending(path: "folder.jpg", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        #expect(throws: PhotoPrivacyError.unreadableFile(name: "folder.jpg")) {
            try PhotoMetadataStripper.strip(folder, mode: .allMetadata, outputDirectory: directory)
        }
    }
}

@Test func missingFileIsRejected() async throws {
    try await withTemporaryDirectory { directory in
        let url = directory.appending(path: "missing.jpg")
        #expect(throws: PhotoPrivacyError.unreadableFile(name: "missing.jpg")) {
            try PhotoMetadataStripper.strip(url, mode: .allMetadata, outputDirectory: directory)
        }
    }
}

@Test(arguments: ["com.adobe.raw-image", "com.canon.cr2-raw-image", "com.nikon.raw-image"])
func rawTypesAreRejected(typeIdentifier: String) {
    #expect(throws: PhotoPrivacyError.rawImage(name: "photo")) {
        try ImageFile.validate(typeIdentifier: typeIdentifier, name: "photo")
    }
}

@Test(arguments: ["com.adobe.pdf", "public.plain-text", "not.a.type"])
func nonImageTypesAreRejected(typeIdentifier: String) {
    #expect(throws: PhotoPrivacyError.notAnImage(name: "file")) {
        try ImageFile.validate(typeIdentifier: typeIdentifier, name: "file")
    }
}

@Test func errorsHaveReadableMessages() {
    let errors: [PhotoPrivacyError] = [
        .unreadableFile(name: "a.jpg"),
        .notAnImage(name: "a.txt"),
        .rawImage(name: "a.dng"),
        .couldNotWrite(name: "a.jpg"),
        .metadataRemains(name: "a.jpg"),
        .wrongInputCount(11),
        .unsupportedInput(.text),
    ]
    for error in errors {
        let message = error.errorDescription ?? ""
        #expect(!message.isEmpty)
        #expect(message.hasSuffix("."))
    }
}
