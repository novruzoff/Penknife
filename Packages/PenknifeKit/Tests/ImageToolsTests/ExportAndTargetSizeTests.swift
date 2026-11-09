import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ImageTools
@testable import ImageToolsUI
@testable import PenknifeUI

// A1: every exported file has a name, so the Files exporter never gets an
// empty one (NSFileWrapper raised "preferredFilename cannot be empty").

@Test func exportedFilesKeepTheirOwnNames() {
    let files = ExportedFile.files([URL(filePath: "/tmp/a/Sunrise-penknife.jpg"), URL(filePath: "/tmp/b/Harbor-penknife.heic")], fallbackStem: "Penknife Image")
    #expect(files.map(\.name) == ["Sunrise-penknife.jpg", "Harbor-penknife.heic"])
}

@Test(arguments: [
    ("/tmp/a/.jpg", "Penknife Image 1.jpg"),
    ("/", "Penknife Image 1"),
    ("/tmp/a/ .png", "Penknife Image 1.png"),
])
func aFileWithoutANameGetsAFallback(path: String, name: String) {
    #expect(ExportedFile.files([URL(filePath: path)], fallbackStem: "Penknife Image").first?.name == name)
}

@Test func noFallbackStemStillGivesAName() {
    #expect(!ExportedFile(url: URL(filePath: "/"), fallbackName: "").name.isEmpty)
}

// A2 and A3: Target Size never overflows, and its limit is the largest
// chosen image.

@Test func kilobytesBecomeBytesWithoutOverflow() {
    #expect(TargetSize.bytes(forKilobytes: 500) == 500_000)
    #expect(TargetSize.bytes(forKilobytes: 5_000_000_000) == 5_000_000_000_000)
    #expect(TargetSize.bytes(forKilobytes: Int.max) == Int.max)
    #expect(TargetSize.bytes(forKilobytes: 0) == 1000)
    #expect(TargetSize.bytes(forKilobytes: -7) == 1000)
}

@Test func theLimitCoversTheWholeImage() {
    #expect(TargetSize.limitKilobytes(forBytes: 6_100_000) == 6100)
    #expect(TargetSize.limitKilobytes(forBytes: 6_100_001) == 6101)
    #expect(TargetSize.limitKilobytes(forBytes: 1) == 1)
    #expect(TargetSize.limitKilobytes(forBytes: 0) == 1)
    #expect(TargetSize.kilobytes(forBytes: 999) == 1)
}

@MainActor
@Test func targetSizeIsLimitedToTheLargestChosenImage() async throws {
    try await withTemporaryDirectory { directory in
        let model = ImageToolsModel(workParent: directory.appending(path: "Work"))
        #expect(model.largestInputBytes == nil, "Target Size must be disabled before images are chosen")
        let small = try ImageFixture.write(.png, named: "Small", width: 8, height: 8, in: directory)
        let large = try ImageFixture.write(.png, named: "Large", width: 200, height: 200, in: directory)
        await model.importFiles([small, large])
        let sizes = [small, large].map { (try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }
        #expect(model.largestInputBytes == sizes.max())
        model.tearDown()
    }
}

// A target is a ceiling: the copy is never larger than it unless even the
// lowest quality is. Full quality is used when it fits.

@Test func aTargetEqualToTheSourceSizeIsNeverExceeded() async throws {
    try await withTemporaryDirectory { directory in
        let source = try ImageFixture.write(.jpeg, named: "Photo", width: 800, height: 600, in: directory)
        let size = try #require(try source.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        var names = Set<String>()
        // The case that went wrong: a full-quality encode is larger than
        // the source, as the 17 kB → 36 kB copy was. Encoded directly:
        // Image Tools' own Quality mode now caps it.
        let image = try #require(CGImageSourceCreateWithURL(source as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
        let full = directory.appending(path: "full.jpg")
        try #require(ImageProcessor.encode(image, to: full, type: .jpeg, properties: [:], quality: 1))
        let fullSize = try #require(try full.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        try #require(fullSize > size, "The fixture doesn't grow at full quality, so this test proves nothing")

        let result = try ImageProcessor.process(source, options: ImageToolsOptions(format: .jpeg, compression: .targetSize(bytes: size)), outputDirectory: directory, usedNames: &names)
        #expect(result.byteSize <= size, "\(result.byteSize) bytes for a \(size)-byte target")
        #expect(!result.flags.contains(.targetSizeNotReached))
    }
}

@Test func fullQualityIsUsedWhenItFits() async throws {
    try await withTemporaryDirectory { directory in
        let source = try ImageFixture.write(.jpeg, named: "Photo", width: 300, height: 200, in: directory)
        for target in [Int.max, 50_000_000] {
            var names = Set<String>()
            let output = directory.appending(path: "Out-\(target)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            let result = try ImageProcessor.process(source, options: ImageToolsOptions(format: .jpeg, compression: .targetSize(bytes: target)), outputDirectory: output, usedNames: &names)
            #expect(result.quality == 1)
            #expect(result.byteSize <= target)
            #expect(!result.flags.contains(.targetSizeNotReached))
        }
    }
}

@Test func aTargetBelowTheImageSizeStillCompresses() async throws {
    try await withTemporaryDirectory { directory in
        let source = try ImageFixture.write(.jpeg, named: "Photo", width: 300, height: 200, in: directory)
        let size = try #require(try source.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        var names = Set<String>()
        let result = try ImageProcessor.process(source, options: ImageToolsOptions(format: .jpeg, compression: .targetSize(bytes: size / 2)), outputDirectory: directory, usedNames: &names)
        #expect((result.quality ?? 1) < 1)
        #expect(result.byteSize <= size / 2 || result.flags.contains(.targetSizeNotReached))
    }
}

@Test func onlyAnUnreachableTargetIsOverTarget() async throws {
    try await withTemporaryDirectory { directory in
        let source = try ImageFixture.write(.jpeg, named: "Photo", width: 800, height: 600, in: directory)
        var names = Set<String>()
        let result = try ImageProcessor.process(source, options: ImageToolsOptions(format: .jpeg, compression: .targetSize(bytes: 100)), outputDirectory: directory, usedNames: &names)
        #expect(result.flags.contains(.targetSizeNotReached))
        #expect(result.quality == ImageProcessor.lowestTargetQuality)
    }
}

@Test(arguments: [0, -1, Int.min, Int.max])
func absurdOptionsAreClampedBeforeWork(value: Int) {
    let sizes = ImageToolsOptions(resize: .fit(width: value, height: value)).sanitized
    if case .fit(let width, let height) = sizes.resize {
        #expect((1...ImageToolsOptions.maxPixels).contains(width))
        #expect((1...ImageToolsOptions.maxPixels).contains(height))
    }
    let edge = ImageToolsOptions(resize: .longEdge(value)).sanitized
    if case .longEdge(let pixels) = edge.resize { #expect((1...ImageToolsOptions.maxPixels).contains(pixels)) }
    let percent = ImageToolsOptions(resize: .percent(value)).sanitized
    if case .percent(let scale) = percent.resize { #expect((1...100).contains(scale)) }
    let target = ImageToolsOptions(compression: .targetSize(bytes: value)).sanitized
    if case .targetSize(let bytes) = target.compression { #expect(bytes >= 1) }
}
