import CoreGraphics
import Foundation
import ImageIO
import PenknifeCore
import Testing
import UniformTypeIdentifiers
@testable import ImageTools
@testable import ImageToolsUI

// The share extension's 16 MP limit: full-size iPhone photos must succeed
// with untouched settings, the replacement size lasts one session, and the
// saved options and the app keep full size.

private let photo12MP = ImagePixelSize(width: 4032, height: 3024)
private let photo24MP = ImagePixelSize(width: 5712, height: 4284)
private let photo48MP = ImagePixelSize(width: 8064, height: 6048)

private let fallback = ImageToolsOptions.Resize.longEdge(4096)

/// A large image written quickly: one fill, so no per-pixel drawing.
private func writeLargeImage(_ type: UTType, size: ImagePixelSize, name: String = "Photo", orientation: Int = 1, in directory: URL) throws -> URL {
    let context = try #require(CGContext(
        data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    context.setFillColor(CGColor(gray: 0.5, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height))
    let image = try #require(context.makeImage())

    let fileExtension = type == .jpeg ? "jpg" : (type.preferredFilenameExtension ?? "img")
    let url = directory.appending(path: name).appendingPathExtension(fileExtension)
    let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, [kCGImagePropertyOrientation: orientation] as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { throw FixtureError.cannotEncode }
    return url
}

// MARK: - The limit's values

@Test func theLimitIsSixteenMegapixelsWithAFallbackOf4096() {
    #expect(ImageProcessor.shareExtensionPixelBudget == 16_000_000)
    #expect(ImageProcessor.shareExtensionFallbackLongEdge == 4096)
    #expect(ShareSheetSizeLimit(sizes: []).pixelBudget == ImageProcessor.shareExtensionPixelBudget)
}

// MARK: - Effective options

/// Every resize option against each photo size. `nil` means the options
/// fit and are used as chosen.
@Test(arguments: [
    // 12 MP fits everything: nothing is ever enlarged.
    (photo12MP, ImageToolsOptions.Resize.none, nil),
    (photo12MP, .longEdge(2048), nil),
    (photo12MP, .longEdge(8000), nil),
    (photo12MP, .percent(50), nil),
    (photo12MP, .percent(100), nil),
    (photo12MP, .fit(width: 1920, height: 1080), nil),
    (photo12MP, .fit(width: 8000, height: 8000), nil),
    // 24 MP: only sizes that keep more than 16 MP are replaced.
    (photo24MP, .none, fallback),
    (photo24MP, .longEdge(2048), nil),
    (photo24MP, .longEdge(4500), nil),
    (photo24MP, .longEdge(5000), fallback),
    (photo24MP, .longEdge(8000), fallback),
    (photo24MP, .percent(50), nil),
    (photo24MP, .percent(100), fallback),
    (photo24MP, .fit(width: 1920, height: 1080), nil),
    (photo24MP, .fit(width: 8000, height: 8000), fallback),
    // 48 MP: half size is 12 MP, so 50% stays as chosen.
    (photo48MP, .none, fallback),
    (photo48MP, .longEdge(2048), nil),
    (photo48MP, .longEdge(8000), fallback),
    (photo48MP, .percent(50), nil),
    (photo48MP, .percent(100), fallback),
    (photo48MP, .fit(width: 1920, height: 1080), nil),
    (photo48MP, .fit(width: 8000, height: 8000), fallback),
] as [(ImagePixelSize, ImageToolsOptions.Resize, ImageToolsOptions.Resize?)])
func effectiveOptionsInTheExtension(size: ImagePixelSize, resize: ImageToolsOptions.Resize, replacement: ImageToolsOptions.Resize?) {
    let limit = ShareSheetSizeLimit(sizes: [size])
    let options = ImageToolsOptions(resize: resize)
    let effective = limit.effectiveOptions(for: options)

    #expect(effective.resize == replacement ?? resize)
    #expect(limit.isFallbackUsed(for: options) == (replacement != nil))
    // Whatever was chosen, the run passes the processor's budget check.
    #expect(effective.resize.outputPixelCount(for: size) <= limit.pixelBudget)
}

@Test func onlyTheSizeIsReplaced() {
    let options = ImageToolsOptions(format: .png, resize: .none, compression: .targetSize(bytes: 1000), removeLocation: false)
    var expected = options
    expected.resize = fallback
    #expect(ShareSheetSizeLimit(sizes: [photo48MP]).effectiveOptions(for: options) == expected)
}

@Test func outOfRangeValuesAreJudgedAsTheProcessorWillSeeThem() {
    // Sanitized to 100%, which is full size.
    let limit = ShareSheetSizeLimit(sizes: [photo48MP])
    #expect(limit.effectiveOptions(for: ImageToolsOptions(resize: .percent(500))).resize == fallback)
}

@Test func portraitPhotosUseTheSameLimit() {
    let portrait = ImagePixelSize(width: 6048, height: 8064)
    let effective = ShareSheetSizeLimit(sizes: [portrait]).effectiveOptions(for: ImageToolsOptions())
    #expect(effective.resize == fallback)
    #expect(effective.resize.outputPixelCount(for: portrait) == 4096 * 3072)
}

/// 4096 × 4096 is 16.8 MP, so the usual fallback would still be refused.
@Test(arguments: [
    ImagePixelSize(width: 6048, height: 6048),
    ImagePixelSize(width: 4284, height: 4284),
])
func squarePhotosGetAnEdgeThatReallyFits(size: ImagePixelSize) {
    let limit = ShareSheetSizeLimit(sizes: [size])
    let effective = limit.effectiveOptions(for: ImageToolsOptions())
    #expect(effective.resize == .longEdge(4000))
    #expect(effective.resize.outputPixelCount(for: size) <= limit.pixelBudget)
    #expect(limit.fallbackNotice.contains("4000"))
}

@Test func theFallbackCoversTheWholeBatch() {
    let limit = ShareSheetSizeLimit(sizes: [photo12MP, photo48MP])
    #expect(limit.effectiveOptions(for: ImageToolsOptions()).resize == fallback)
    #expect(fallback.outputPixelCount(for: photo12MP) == 4032 * 3024)
}

@Test func anImageThatFitsDoesNotLowerTheFallback() {
    let limit = ShareSheetSizeLimit(sizes: [ImagePixelSize(width: 1000, height: 1000), photo48MP])
    #expect(limit.fallbackLongEdge == 4096)
}

@Test func unknownSizesLeaveTheOptionsAlone() {
    // The processor still has the final say for an unreadable file.
    #expect(ShareSheetSizeLimit(sizes: []).effectiveOptions(for: ImageToolsOptions()).resize == .none)
}

@Test func noticesStateTheRealNumbers() {
    let limit = ShareSheetSizeLimit(sizes: [photo48MP])
    #expect(limit.megapixels == 16)
    #expect(limit.fallbackNotice.contains("4096 px"))
    #expect(limit.fallbackNotice.contains("16 MP"))
    #expect(limit.fallbackNotice.contains("app"))
    #expect(limit.appOnlyNotice.contains("16 MP"))
}

// MARK: - Reading sizes

@Test func pixelSizeIsUpright() async throws {
    try await withTemporaryDirectory { directory in
        let rotated = try writeLargeImage(.jpeg, size: ImagePixelSize(width: 300, height: 200), orientation: 6, in: directory)
        #expect(ImageProcessor.pixelSize(of: rotated) == ImagePixelSize(width: 200, height: 300))

        let missing = directory.appending(path: "Missing.jpg")
        #expect(ImageProcessor.pixelSize(of: missing) == nil)
    }
}

// MARK: - The share screen's model

/// A store of its own, so nothing touches real settings.
private func withStore<T>(_ body: (SettingsStore) async throws -> T) async throws -> T {
    let suite = "ImageToolsTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    return try await body(SettingsStore(defaults: defaults))
}

/// A real full-size photo with untouched settings, as the share screen
/// creates its model.
@MainActor
@Test(arguments: [(photo24MP, UTType.jpeg), (photo48MP, .jpeg)])
func fullSizePhotoSharedWithDefaultsSucceeds(size: ImagePixelSize, type: UTType) async throws {
    try await checkDefaultShare(size: size, type: type)
}

@MainActor
@Test(heicTrait, arguments: [photo24MP, photo48MP])
func fullSizeHEICSharedWithDefaultsSucceeds(size: ImagePixelSize) async throws {
    try await checkDefaultShare(size: size, type: .heic)
}

@MainActor
private func checkDefaultShare(size: ImagePixelSize, type: UTType) async throws {
    try await withTemporaryDirectory { directory in
        let photo = try writeLargeImage(type, size: size, in: directory)
        let model = ImageToolsModel(
            files: [photo],
            workParent: directory.appending(path: "Work"),
            pixelBudget: ImageProcessor.shareExtensionPixelBudget
        )
        await model.process()

        let item = try #require(model.items.first)
        #expect(item.errorMessage == nil)
        let result = try #require(item.result)
        #expect(result.pixelWidth == 4096)
        #expect(result.pixelHeight == 3072)
        #expect(result.flags.contains(.resized))
        #expect(model.allProcessed)
        #expect(model.sizeLimit?.isFallbackUsed(for: model.options) == true)
        model.tearDown()
    }
}

@MainActor
@Test func squarePhotoSharedWithDefaultsSucceeds() async throws {
    try await withTemporaryDirectory { directory in
        let photo = try writeLargeImage(.jpeg, size: ImagePixelSize(width: 6048, height: 6048), in: directory)
        let model = ImageToolsModel(files: [photo], workParent: directory.appending(path: "Work"), pixelBudget: ImageProcessor.shareExtensionPixelBudget)
        await model.process()

        let result = try #require(model.items.first?.result)
        #expect(result.pixelWidth == 4000)
        #expect(result.pixelHeight == 4000)
        model.tearDown()
    }
}

@MainActor
@Test func twelveMegapixelPhotoKeepsItsFullSizeInTheExtension() async throws {
    try await withTemporaryDirectory { directory in
        let photo = try writeLargeImage(.jpeg, size: photo12MP, in: directory)
        let model = ImageToolsModel(files: [photo], workParent: directory.appending(path: "Work"), pixelBudget: ImageProcessor.shareExtensionPixelBudget)
        await model.process()

        let result = try #require(model.items.first?.result)
        #expect(result.pixelWidth == 4032)
        #expect(!result.flags.contains(.resized))
        #expect(model.sizeLimit?.isFallbackUsed(for: model.options) == false)
        model.tearDown()
    }
}

/// The share screen saves ``ImageToolsModel/options`` when they change, so
/// a session that replaces the size must leave them exactly as loaded.
@MainActor
@Test func storedOptionIsUnchangedAfterAnExtensionSession() async throws {
    try await withStore { store in
        try await withTemporaryDirectory { directory in
            let chosen = ImageToolsOptions(format: .jpeg, resize: .none)
            store.set(chosen, for: ImageToolsSettings.optionsKey)

            let photo = try writeLargeImage(.jpeg, size: photo48MP, in: directory)
            let model = ImageToolsModel(
                files: [photo],
                options: ImageToolsSettings.load(from: store),
                workParent: directory.appending(path: "Work"),
                pixelBudget: ImageProcessor.shareExtensionPixelBudget
            )
            await model.process()

            #expect(model.items.first?.result?.pixelWidth == 4096)
            #expect(model.effectiveOptions.resize == fallback)
            // Nothing for the screen to save, and nothing was saved.
            #expect(model.options == chosen)
            #expect(store.value(for: ImageToolsSettings.optionsKey).resize == .none)

            // The next session, or the app, still sees the choice.
            model.tearDown()
            #expect(ImageToolsSettings.load(from: store) == chosen)
        }
    }
}

@MainActor
@Test func changingAnotherOptionKeepsTheChosenSize() async throws {
    try await withTemporaryDirectory { directory in
        let photo = try writeLargeImage(.jpeg, size: photo48MP, in: directory)
        let model = ImageToolsModel(files: [photo], workParent: directory.appending(path: "Work"), pixelBudget: ImageProcessor.shareExtensionPixelBudget)
        await model.process()

        // What the screen would save after this change.
        model.options.format = .png
        #expect(model.options.resize == .none)
        await model.process()
        #expect(model.items.first?.result?.pixelWidth == 4096)
        #expect(model.items.first?.result?.format == .png)
        model.tearDown()
    }
}

// MARK: - The app and the engine

@MainActor
@Test func theAppStillMakesFullSize() async throws {
    try await withTemporaryDirectory { directory in
        let photo = try writeLargeImage(.jpeg, size: photo48MP, in: directory)
        let model = ImageToolsModel(workParent: directory.appending(path: "Work"))
        await model.importFiles([photo])
        await model.process()

        #expect(model.sizeLimit == nil)
        #expect(model.effectiveOptions == model.options)
        let result = try #require(model.items.first?.result)
        #expect(result.pixelWidth == photo48MP.width)
        #expect(result.pixelHeight == photo48MP.height)
        #expect(!result.flags.contains(.resized))
        model.tearDown()
    }
}

@Test(arguments: [(HostEnvironment.shareExtension, 4096), (.app, photo48MP.width)])
func engineFollowsTheSameRules(host: HostEnvironment, expectedWidth: Int) async throws {
    try await withTemporaryDirectory { directory in
        let photo = try writeLargeImage(.jpeg, size: photo48MP, in: directory)
        let work = directory.appending(path: "Work")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)

        let output = try await ImageToolsEngine().run(
            [.imageFile(photo)],
            options: ImageToolsOptions().toolOptions,
            context: ToolContext(host: host, workDirectory: work)
        )
        guard case .file(let url, _) = output else {
            Issue.record("Expected one file")
            return
        }
        #expect(ImageProcessor.pixelSize(of: url)?.width == expectedWidth)
    }
}
