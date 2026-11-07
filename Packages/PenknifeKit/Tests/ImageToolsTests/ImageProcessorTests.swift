import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
import PenknifeCore
import PenknifeTools
@testable import ImageTools
@testable import PhotoMetadata

/// Processes one file into a fresh "Out" folder inside `directory`.
private func process(_ input: URL, _ options: ImageToolsOptions, in directory: URL, pixelBudget: Int? = nil) throws -> ImageToolsResult {
    let output = directory.appending(path: "Out-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    var used: Set<String> = []
    return try ImageProcessor.process(input, options: options, outputDirectory: output, pixelBudget: pixelBudget, usedNames: &used)
}

// MARK: - Resize

@Test func longEdgeResizeKeepsAspectRatio() async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.jpeg, width: 400, height: 200, in: directory)
        let result = try process(input, ImageToolsOptions(resize: .longEdge(100)), in: directory)
        #expect(result.pixelWidth == 100)
        #expect(result.pixelHeight == 50)
        #expect(result.flags.contains(.resized))
        #expect(!result.flags.contains(.notEnlarged))
        // The file agrees with the result.
        let properties = ImageFixture.properties(of: result.outputURL)
        #expect((properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue == 100)
    }
}

@Test func percentResizeScalesBothEdges() async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.jpeg, width: 400, height: 200, in: directory)
        let result = try process(input, ImageToolsOptions(resize: .percent(50)), in: directory)
        #expect(result.pixelWidth == 200)
        #expect(result.pixelHeight == 100)
    }
}

@Test(arguments: [
    (100, 100, 100, 50),  // width limits
    (300, 60, 120, 60),   // height limits
])
func fitResizeStaysInsideTheBox(boxWidth: Int, boxHeight: Int, width: Int, height: Int) async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.jpeg, width: 400, height: 200, in: directory)
        let result = try process(input, ImageToolsOptions(resize: .fit(width: boxWidth, height: boxHeight)), in: directory)
        #expect(result.pixelWidth == width)
        #expect(result.pixelHeight == height)
        #expect(result.pixelWidth <= boxWidth && result.pixelHeight <= boxHeight)
    }
}

@Test(arguments: [
    ImageToolsOptions.Resize.longEdge(1000),
    .fit(width: 2000, height: 2000),
])
func neverUpscales(resize: ImageToolsOptions.Resize) async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.jpeg, width: 400, height: 200, in: directory)
        let result = try process(input, ImageToolsOptions(resize: resize), in: directory)
        #expect(result.pixelWidth == 400)
        #expect(result.pixelHeight == 200)
        #expect(result.flags.contains(.notEnlarged))
        #expect(!result.flags.contains(.resized))
    }
}

@Test func fullSizeIsNeitherResizedNorEnlarged() async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.jpeg, width: 400, height: 200, in: directory)
        for resize in [ImageToolsOptions.Resize.none, .percent(100)] {
            let result = try process(input, ImageToolsOptions(resize: resize), in: directory)
            #expect(result.pixelWidth == 400 && result.pixelHeight == 200)
            #expect(result.flags.isDisjoint(with: [.resized, .notEnlarged]))
        }
    }
}

// MARK: - Orientation and color

/// The stored image is 80x40 with a blue left edge. Orientation 6 means
/// "rotate 90 degrees clockwise to display", so upright it is 40x80 with
/// the blue edge along the top.
@Test func orientationIsBakedIntoPixels() async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.jpeg, width: 80, height: 40, properties: [kCGImagePropertyOrientation: 6], in: directory)
        let result = try process(input, ImageToolsOptions(format: .png), in: directory)

        #expect(result.pixelWidth == 40)
        #expect(result.pixelHeight == 80)
        let properties = ImageFixture.properties(of: result.outputURL)
        #expect((properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1 == 1)

        let pixels = try #require(ImageFixture.pixels(of: result.outputURL))
        func pixel(x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
            let i = (y * pixels.width + x) * 4
            return (pixels.bytes[i], pixels.bytes[i + 1], pixels.bytes[i + 2])
        }
        let top = pixel(x: 20, y: 2)
        let bottom = pixel(x: 20, y: 78)
        #expect(top.b > 200 && top.r < 60 && top.g < 60, "Top row should be the blue edge, got \(top)")
        #expect(!(bottom.b > 200 && bottom.r < 60 && bottom.g < 60), "Bottom row should not be blue, got \(bottom)")
    }
}

@Test(arguments: [ImageToolsOptions.Format.jpeg, .png])
func displayP3StaysDisplayP3(format: ImageToolsOptions.Format) async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.jpeg, in: directory)
        #expect(ImageFixture.properties(of: input)[kCGImagePropertyProfileName] as? String == "Display P3")
        let result = try process(input, ImageToolsOptions(format: format, resize: .percent(50)), in: directory)
        #expect(ImageFixture.properties(of: result.outputURL)[kCGImagePropertyProfileName] as? String == "Display P3")
    }
}

@Test(heicTrait)
func displayP3StaysDisplayP3InHEIC() async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.jpeg, in: directory)
        let result = try process(input, ImageToolsOptions(format: .heic), in: directory)
        #expect(ImageFixture.properties(of: result.outputURL)[kCGImagePropertyProfileName] as? String == "Display P3")
    }
}

// MARK: - Conversion

@Test func jpegToPNG() async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.jpeg, in: directory)
        let result = try process(input, ImageToolsOptions(format: .png), in: directory)
        #expect(result.format == .png)
        #expect(result.outputURL.pathExtension == "png")
        #expect(result.quality == nil)
        #expect(result.flags.contains(.qualityIgnored))
        #expect(CGImageSourceGetType(try #require(CGImageSourceCreateWithURL(result.outputURL as CFURL, nil))) as String? == UTType.png.identifier)
    }
}

@Test func pngWithAlphaToJPEGIsFlattenedOntoWhite() async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.png, width: 40, height: 20, alpha: true, in: directory)
        let result = try process(input, ImageToolsOptions(format: .jpeg), in: directory)
        #expect(result.format == .jpeg)
        #expect(result.outputURL.pathExtension == "jpg")
        #expect(result.flags.contains(.alphaFlattened))

        // A pixel in the transparent half is white.
        let pixels = try #require(ImageFixture.pixels(of: result.outputURL))
        let i = (10 * pixels.width + 35) * 4
        #expect(pixels.bytes[i] > 245 && pixels.bytes[i + 1] > 245 && pixels.bytes[i + 2] > 245)
    }
}

@Test func opaqueSourceIsNotReportedAsFlattened() async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.jpeg, in: directory)
        let result = try process(input, ImageToolsOptions(format: .jpeg), in: directory)
        #expect(!result.flags.contains(.alphaFlattened))
    }
}

/// The note needs both: a source that records alpha, and an output that
/// cannot keep it.
@Test func alphaNoteNeedsSourceAlphaAndAJPEGOutput() async throws {
    let withAlpha: [CFString: Any] = [kCGImagePropertyHasAlpha: true]
    #expect(ImageProcessor.reportsAlphaFlattened(sourceProperties: withAlpha, outputType: .jpeg))
    #expect(!ImageProcessor.reportsAlphaFlattened(sourceProperties: withAlpha, outputType: .png))
    #expect(!ImageProcessor.reportsAlphaFlattened(sourceProperties: [kCGImagePropertyHasAlpha: false], outputType: .jpeg))
    // A source that does not say, like a camera JPEG: no note.
    #expect(!ImageProcessor.reportsAlphaFlattened(sourceProperties: [:], outputType: .jpeg))

    try await withTemporaryDirectory { directory in
        // Transparent PNG kept as PNG: nothing was filled.
        let transparent = try ImageFixture.write(.png, width: 40, height: 20, alpha: true, in: directory)
        #expect(!(try process(transparent, ImageToolsOptions(format: .png), in: directory)).flags.contains(.alphaFlattened))
        // JPEG source to JPEG: no note.
        let jpeg = try ImageFixture.write(.jpeg, named: "Camera", in: directory)
        #expect(!(try process(jpeg, ImageToolsOptions(format: .original), in: directory)).flags.contains(.alphaFlattened))
    }
}

@Test(heicTrait)
func heicToJPEG() async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.heic, in: directory)
        let result = try process(input, ImageToolsOptions(format: .jpeg), in: directory)
        #expect(result.format == .jpeg)
        #expect(result.outputURL.lastPathComponent == "Photo-penknife.jpg")
    }
}

@Test func originalFormatKeepsTheSourceFormat() async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.png, in: directory)
        let result = try process(input, ImageToolsOptions(format: .original), in: directory)
        #expect(result.format == .png)
    }
}

@Test func cameraMetadataIsKeptAndMakerNotesAreNot() async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.jpeg, properties: ImageFixture.richProperties, in: directory)
        #expect(ImageFixture.properties(of: input)[kCGImagePropertyMakerAppleDictionary] != nil)
        let result = try process(input, ImageToolsOptions(format: .jpeg, resize: .percent(50)), in: directory)
        let properties = ImageFixture.properties(of: result.outputURL)
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        #expect(tiff[kCGImagePropertyTIFFMake] as? String == ImageFixture.make)
        #expect(properties[kCGImagePropertyMakerAppleDictionary] == nil)
    }
}

// MARK: - Compression

@Test func lowerQualityGivesSmallerOrEqualFiles() async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.jpeg, width: 256, height: 256, in: directory)
        var sizes: [Int] = []
        for quality in [0.2, 0.5, 0.9] {
            sizes.append(try process(input, ImageToolsOptions(format: .jpeg, compression: .quality(quality)), in: directory).byteSize)
        }
        // Allow 2% for encoder noise between neighbouring qualities.
        for (lower, higher) in zip(sizes, sizes.dropFirst()) {
            #expect(Double(lower) <= Double(higher) * 1.02, "Sizes not monotonic: \(sizes)")
        }
        #expect(sizes[0] < sizes[2])
    }
}

@Test func reachableTargetSizeIsMet() async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.jpeg, width: 256, height: 256, in: directory)
        // A size the encoder can reach: what quality 0.5 produces.
        let target = try process(input, ImageToolsOptions(format: .jpeg, compression: .quality(0.5)), in: directory).byteSize
        let result = try process(input, ImageToolsOptions(format: .jpeg, compression: .targetSize(bytes: target)), in: directory)
        #expect(result.byteSize <= target)
        #expect(!result.flags.contains(.targetSizeNotReached))
        let quality = try #require(result.quality)
        #expect(quality >= ImageProcessor.lowestTargetQuality && quality <= 1)
    }
}

@Test func unreachableTargetSizeIsReportedAndClosestKept() async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.jpeg, width: 256, height: 256, in: directory)
        let result = try process(input, ImageToolsOptions(format: .jpeg, compression: .targetSize(bytes: 200)), in: directory)
        #expect(result.flags.contains(.targetSizeNotReached))
        #expect(result.quality == ImageProcessor.lowestTargetQuality)
        #expect(result.byteSize > 200)
        #expect(FileManager.default.fileExists(atPath: result.outputURL.path(percentEncoded: false)))
    }
}

@Test func pngIgnoresQualityAndReportsAMissedTarget() async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.jpeg, in: directory)
        let result = try process(input, ImageToolsOptions(format: .png, compression: .targetSize(bytes: 100)), in: directory)
        #expect(result.flags.contains(.qualityIgnored))
        #expect(result.flags.contains(.targetSizeNotReached))
        #expect(result.quality == nil)
    }
}

// MARK: - Location

@Test func removeLocationLeavesNoLocationInMainImageOrAuxiliaryData() async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.jpeg, properties: ImageFixture.richProperties, depthWithGPS: true, in: directory)
        #expect(try ImageMetadataSummary.read(from: input).hasLocation)
        #expect(AuxiliaryKind.present(at: input).contains(.depth))

        let result = try process(input, ImageToolsOptions(format: .jpeg, removeLocation: true), in: directory)
        let properties = ImageFixture.properties(of: result.outputURL)
        #expect(properties[kCGImagePropertyGPSDictionary] == nil)
        #expect(try !ImageMetadataSummary.read(from: result.outputURL).hasLocation)
        let iptc = properties[kCGImagePropertyIPTCDictionary] as? [CFString: Any] ?? [:]
        #expect(iptc[kCGImagePropertyIPTCCity] == nil)
        // Checked the way Photo Privacy checks its own copies.
        #expect(PhotoMetadataStripper.isFree(of: .locationOnly, at: result.outputURL))
        // No auxiliary data at all, so none with a position.
        #expect(AuxiliaryKind.present(at: result.outputURL).isEmpty)
        #expect(result.flags.isSuperset(of: [.locationRemoved, .depthNotKept]))
    }
}

@Test func keepingLocationKeepsGPS() async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.jpeg, properties: ImageFixture.richProperties, in: directory)
        let result = try process(input, ImageToolsOptions(format: .jpeg, removeLocation: false), in: directory)
        let summary = try ImageMetadataSummary.read(from: result.outputURL)
        let coordinate = try #require(summary.coordinate)
        #expect(abs(coordinate.latitude - ImageFixture.latitude) < 0.0001)
        let iptc = ImageFixture.properties(of: result.outputURL)[kCGImagePropertyIPTCDictionary] as? [CFString: Any] ?? [:]
        #expect(iptc[kCGImagePropertyIPTCCity] as? String == ImageFixture.city)
        #expect(!result.flags.contains(.locationRemoved))
    }
}

@Test func locationRemovedIsOnlyReportedWhenThereWasSome() async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.jpeg, in: directory)
        let result = try process(input, ImageToolsOptions(removeLocation: true), in: directory)
        #expect(!result.flags.contains(.locationRemoved))
    }
}

// MARK: - Batches and names

@Test func duplicateSourceNamesGetUniqueOutputNames() async throws {
    try await withTemporaryDirectory { directory in
        let first = directory.appending(path: "A")
        let second = directory.appending(path: "B")
        try FileManager.default.createDirectory(at: first, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: second, withIntermediateDirectories: true)
        let inputs = [try ImageFixture.write(.jpeg, in: first), try ImageFixture.write(.jpeg, in: second)]
        let output = directory.appending(path: "Out")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

        let results = ImageProcessor.process(inputs, options: ImageToolsOptions(format: .jpeg), outputDirectory: output)
        let names = try results.map { try $0.get().outputURL.lastPathComponent }
        #expect(names == ["Photo-penknife.jpg", "Photo-penknife-2.jpg"])
    }
}

@Test func existingFilesAreNeverReplaced() async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.jpeg, in: directory)
        let output = directory.appending(path: "Out")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let taken = output.appending(path: "Photo-penknife.jpg")
        try Data("keep me".utf8).write(to: taken)

        let results = ImageProcessor.process([input], options: ImageToolsOptions(format: .jpeg), outputDirectory: output)
        #expect(try results[0].get().outputURL.lastPathComponent == "Photo-penknife-2.jpg")
        #expect(try Data(contentsOf: taken) == Data("keep me".utf8))
    }
}

@Test func oneCorruptInputDoesNotFailTheBatch() async throws {
    try await withTemporaryDirectory { directory in
        let good1 = try ImageFixture.write(.jpeg, named: "One", in: directory)
        let corrupt = directory.appending(path: "Broken.jpg")
        try Data((0..<512).map { UInt8($0 % 256) }).write(to: corrupt)
        let good2 = try ImageFixture.write(.png, named: "Three", in: directory)
        let output = directory.appending(path: "Out")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

        let results = ImageProcessor.process([good1, corrupt, good2], options: ImageToolsOptions(), outputDirectory: output)
        #expect(results.count == 3)
        #expect((try? results[0].get()) != nil)
        #expect((try? results[2].get()) != nil)
        #expect(throws: ImageToolsError.self) { try results[1].get() }
        // Only the two outputs are left; no staging folders.
        let contents = try FileManager.default.contentsOfDirectory(atPath: output.path(percentEncoded: false)).sorted()
        #expect(contents == ["One-penknife.jpg", "Three-penknife.png"])
    }
}

@Test func outputOverThePixelBudgetFailsBeforeDecoding() async throws {
    try await withTemporaryDirectory { directory in
        let input = try ImageFixture.write(.jpeg, width: 400, height: 200, in: directory)
        #expect(throws: ImageToolsError.tooLargeForShareSheet(name: "Photo.jpg", megapixels: 1)) {
            try process(input, ImageToolsOptions(), in: directory, pixelBudget: 10_000)
        }
        // A smaller size fits the same budget.
        let small = try process(input, ImageToolsOptions(resize: .longEdge(100)), in: directory, pixelBudget: 10_000)
        #expect(small.pixelWidth == 100)
    }
}

/// RAW fixtures cannot be written with ImageIO, so RAW rejection is not
/// covered here; a missing file is.
@Test func missingFileIsReportedAsUnreadable() async throws {
    try await withTemporaryDirectory { directory in
        let missing = directory.appending(path: "missing.jpg")
        #expect(throws: ImageToolsError.unreadableFile(name: "missing.jpg")) {
            try process(missing, ImageToolsOptions(), in: directory)
        }
    }
}

/// Zero-byte and unreadable files are caught before ImageIO, so the error
/// is the same on every iOS version.
@Test func emptyFileIsNotAnImage() async throws {
    try await withTemporaryDirectory { directory in
        let empty = directory.appending(path: "empty.jpg")
        try Data().write(to: empty)
        #expect(throws: ImageToolsError.notAnImage(name: "empty.jpg")) {
            try process(empty, ImageToolsOptions(), in: directory)
        }
    }
}

@Test func fileWithoutReadPermissionIsUnreadable() async throws {
    try await withTemporaryDirectory { directory in
        let locked = try ImageFixture.write(.jpeg, named: "locked", in: directory)
        let path = locked.path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path) }
        #expect(throws: ImageToolsError.unreadableFile(name: "locked.jpg")) {
            try process(locked, ImageToolsOptions(), in: directory)
        }
    }
}

// MARK: - Options

@Test func optionsSurviveTheToolOptionsRoundTrip() {
    let options = ImageToolsOptions(format: .heic, resize: .fit(width: 800, height: 600), compression: .targetSize(bytes: 500_000), removeLocation: false)
    #expect(ImageToolsOptions(options.toolOptions) == options)
}

@Test func missingOrBrokenToolOptionsUseDefaults() {
    #expect(ImageToolsOptions(ToolOptions()) == ImageToolsOptions())
    #expect(ImageToolsOptions(ToolOptions([ImageToolsOptions.toolOptionsKey: "{not json"])) == ImageToolsOptions())
}

@Test func sanitizedClampsEveryNumber() {
    let wild = ImageToolsOptions(resize: .percent(500), compression: .quality(7))
    #expect(wild.sanitized.resize == .percent(100))
    #expect(wild.sanitized.compression == .quality(1))
    #expect(ImageToolsOptions(resize: .longEdge(0)).sanitized.resize == .longEdge(1))
    #expect(ImageToolsOptions(resize: .fit(width: -3, height: 1_000_000)).sanitized.resize == .fit(width: 1, height: ImageToolsOptions.maxPixels))
    #expect(ImageToolsOptions(compression: .targetSize(bytes: 0)).sanitized.compression == .targetSize(bytes: 1))
    #expect(ImageToolsOptions(compression: .quality(.nan)).sanitized.compression == .quality(ImageToolsOptions.defaultQuality))
}

// MARK: - Engine and catalog

@Test func descriptorMatchesSpecification() {
    let descriptor = ImageToolsEngine.descriptor
    #expect(descriptor.id == "imageTools")
    #expect(descriptor.category == .media)
    #expect(descriptor.tier == .free)
    #expect(descriptor.hasInAppScreen)
    #expect(descriptor.share?.acceptedKinds == [.image])
    #expect(descriptor.share?.maxItems == 10)
    #expect(descriptor.share?.weight == .light)
}

@Test func registryOffersImageToolsForOneToTenImages() throws {
    let registry = try ToolRegistry(ToolCatalog.engines)
    for count in 1...10 {
        #expect(registry.tools(forShared: [.image], itemCount: count).map(\.id).contains("imageTools"))
    }
    #expect(!registry.tools(forShared: [.image], itemCount: 11).map(\.id).contains("imageTools"))
    #expect(!registry.tools(forShared: [.text], itemCount: 1).map(\.id).contains("imageTools"))
}

@Test func engineReturnsSuccessfulFilesAndSkipsFailures() async throws {
    try await withTemporaryDirectory { directory in
        let good = try ImageFixture.write(.jpeg, in: directory)
        let corrupt = directory.appending(path: "Broken.jpg")
        try Data(repeating: 7, count: 64).write(to: corrupt)
        let work = directory.appending(path: "Work")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)

        let output = try await ImageToolsEngine().run(
            [.imageFile(good), .imageFile(corrupt)],
            options: ImageToolsOptions(format: .png).toolOptions,
            context: ToolContext(host: .app, workDirectory: work)
        )
        guard case .file(let url, let type) = output else {
            Issue.record("Expected one file")
            return
        }
        #expect(type == .png)
        #expect(url.lastPathComponent == "Photo-penknife.png")
    }
}

@Test func engineRejectsWrongInputs() async throws {
    try await withTemporaryDirectory { directory in
        let context = ToolContext(host: .shareExtension, workDirectory: directory)
        await #expect(throws: ImageToolsError.wrongInputCount(0)) {
            try await ImageToolsEngine().run([], options: .empty, context: context)
        }
        await #expect(throws: ImageToolsError.unsupportedInput(.text)) {
            try await ImageToolsEngine().run([.text("hi")], options: .empty, context: context)
        }
    }
}
