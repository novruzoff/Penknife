import Foundation
import Testing
import UniformTypeIdentifiers
import PenknifeCore
import PenknifeTools
@testable import PhotoPrivacy
@testable import PhotoMetadata

private func run(_ inputs: [ToolInput], options: ToolOptions = .empty, in directory: URL) async throws -> ToolOutput {
    try await PhotoPrivacyEngine().run(inputs, options: options, context: ToolContext(host: .shareExtension, workDirectory: directory))
}

/// The input fixtures live in their own folder so the work directory
/// holds only what the engine wrote.
private func makeInputs(_ count: Int, in directory: URL) throws -> [ToolInput] {
    let inputs = directory.appending(path: "Inputs")
    try FileManager.default.createDirectory(at: inputs, withIntermediateDirectories: true)
    return try (0..<count).map { index in
        let format: Fixture.Format = index.isMultiple(of: 2) ? .jpeg : .png
        return .imageFile(try Fixture.write(format, named: "Photo \(index)", in: inputs))
    }
}

private func makeWorkDirectory(in directory: URL) throws -> URL {
    let work = directory.appending(path: "Work")
    try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    return work
}

private func isInside(_ url: URL, _ directory: URL) -> Bool {
    url.deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL
}

@Test func descriptorMatchesSpecification() {
    let descriptor = PhotoPrivacyEngine.descriptor
    #expect(descriptor.id == "photoPrivacy")
    #expect(descriptor.systemImage == "location.slash")
    #expect(descriptor.category == .privacy)
    #expect(descriptor.tier == .free)
    #expect(descriptor.hasInAppScreen)
    #expect(!descriptor.hasAppIntent)
    #expect(descriptor.share?.acceptedKinds == [.image])
    #expect(descriptor.share?.maxItems == 10)
    #expect(descriptor.share?.weight == .light)
}

@Test func catalogListsPhotoPrivacyAfterQRStudio() throws {
    let ids = ToolCatalog.engines.map { type(of: $0).descriptor.id }
    let index = try #require(ids.firstIndex(of: PhotoPrivacyEngine.descriptor.id))
    #expect(index > 0 && ids[index - 1] == "qrStudio")
}

@Test func oneImageReturnsCleanFileInWorkDirectory() async throws {
    try await withTemporaryDirectory { directory in
        let inputs = try makeInputs(1, in: directory)
        let work = try makeWorkDirectory(in: directory)

        guard case .file(let url, let contentType) = try await run(inputs, in: work) else {
            Issue.record("Expected a single file")
            return
        }
        #expect(isInside(url, work))
        #expect(contentType == .jpeg)
        #expect(try ImageMetadataSummary.read(from: url).isClean)
    }
}

@Test func severalImagesReturnCleanFilesInOrder() async throws {
    try await withTemporaryDirectory { directory in
        let inputs = try makeInputs(3, in: directory)
        let work = try makeWorkDirectory(in: directory)

        guard case .files(let urls) = try await run(inputs, in: work) else {
            Issue.record("Expected several files")
            return
        }
        #expect(urls.map(\.lastPathComponent) == ["Photo 0 (clean).jpg", "Photo 1 (clean).png", "Photo 2 (clean).jpg"])
        for url in urls {
            #expect(isInside(url, work))
            #expect(try ImageMetadataSummary.read(from: url).isClean)
        }
    }
}

@Test func tenImagesAreAccepted() async throws {
    try await withTemporaryDirectory { directory in
        let inputs = try makeInputs(10, in: directory)
        let work = try makeWorkDirectory(in: directory)
        guard case .files(let urls) = try await run(inputs, in: work) else {
            Issue.record("Expected several files")
            return
        }
        #expect(urls.count == 10)
    }
}

@Test func locationOnlyOptionKeepsCamera() async throws {
    try await withTemporaryDirectory { directory in
        let inputs = try makeInputs(1, in: directory)
        let work = try makeWorkDirectory(in: directory)

        let options = ToolOptions([PhotoPrivacyEngine.modeOption: StripMode.locationOnly.rawValue])
        guard case .file(let url, _) = try await run(inputs, options: options, in: work) else {
            Issue.record("Expected a single file")
            return
        }
        let summary = try ImageMetadataSummary.read(from: url)
        #expect(!summary.hasLocation)
        #expect(summary.cameraModel == Fixture.model)
    }
}

@Test(arguments: [nil, "allMetadata", "unknown"])
func missingOrUnknownModeRemovesAllMetadata(mode: String?) async throws {
    try await withTemporaryDirectory { directory in
        let inputs = try makeInputs(1, in: directory)
        let work = try makeWorkDirectory(in: directory)

        let options = ToolOptions(mode.map { [PhotoPrivacyEngine.modeOption: $0] } ?? [:])
        guard case .file(let url, _) = try await run(inputs, options: options, in: work) else {
            Issue.record("Expected a single file")
            return
        }
        #expect(try ImageMetadataSummary.read(from: url).isClean)
    }
}

@Test(arguments: [
    ToolInput.text("hello"),
    .url(URL(string: "https://example.com/photo.jpg")!),
    .pdfFile(URL(filePath: "/tmp/document.pdf")),
    .movieFile(URL(filePath: "/tmp/movie.mov")),
])
func wrongKindsAreRejected(input: ToolInput) async throws {
    try await withTemporaryDirectory { directory in
        let work = try makeWorkDirectory(in: directory)
        await #expect(throws: PhotoPrivacyError.unsupportedInput(input.kind)) {
            try await run([input], in: work)
        }
    }
}

@Test func imageMixedWithOtherKindIsRejected() async throws {
    try await withTemporaryDirectory { directory in
        let inputs = try makeInputs(1, in: directory)
        let work = try makeWorkDirectory(in: directory)
        await #expect(throws: PhotoPrivacyError.unsupportedInput(.text)) {
            try await run(inputs + [.text("caption")], in: work)
        }
        // Inputs are checked before any image is cleaned.
        #expect(try FileManager.default.contentsOfDirectory(atPath: work.path(percentEncoded: false)).isEmpty)
    }
}

@Test func zeroInputsAreRejected() async throws {
    try await withTemporaryDirectory { directory in
        let work = try makeWorkDirectory(in: directory)
        await #expect(throws: PhotoPrivacyError.wrongInputCount(0)) {
            try await run([], in: work)
        }
    }
}

@Test func elevenInputsAreRejected() async throws {
    try await withTemporaryDirectory { directory in
        let inputs = try makeInputs(11, in: directory)
        let work = try makeWorkDirectory(in: directory)
        await #expect(throws: PhotoPrivacyError.wrongInputCount(11)) {
            try await run(inputs, in: work)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: work.path(percentEncoded: false)).isEmpty)
    }
}
