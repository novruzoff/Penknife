import CoreGraphics
import Foundation
import ImageIO
import PenknifeCore
import Testing
import UniformTypeIdentifiers
@testable import ImageTools
@testable import ImageToolsUI

// The share extension's 16 MP limit: full-size iPhone photos must succeed
// with untouched settings, each image over the limit uses the largest
// power-of-two reduction that fits (so ImageIO decodes it subsampled), the
// replacement size lasts one session, and the saved options and the app
// keep full size.

private let photo12MP = ImagePixelSize(width: 4032, height: 3024)
private let photo24MP = ImagePixelSize(width: 5712, height: 4284)
private let photo48MP = ImagePixelSize(width: 8064, height: 6048)

/// Half of each photo's edges: what the share sheet uses for 24 and 48 MP.
private let half24MP = ImageToolsOptions.Resize.longEdge(2856)
private let half48MP = ImageToolsOptions.Resize.longEdge(4032)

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

@Test func theLimitIsSixteenMegapixels() {
    #expect(ImageProcessor.shareExtensionPixelBudget == 16_000_000)
    #expect(ShareSheetSizeLimit(sizes: []).pixelBudget == ImageProcessor.shareExtensionPixelBudget)
}

// MARK: - Power-of-two reductions

/// The smallest divisor that fits, and the output it gives.
@Test(arguments: [
    // 24 MP and 48 MP fit at half size: 6.1 MP and 12.2 MP.
    (photo24MP, 2, 2856, 2142),
    (photo48MP, 2, 4032, 3024),
    // Square: 36.6 MP and 18.4 MP; half is 9.1 MP and 4.6 MP.
    (ImagePixelSize(width: 6048, height: 6048), 2, 3024, 3024),
    (ImagePixelSize(width: 4284, height: 4284), 2, 2142, 2142),
    // Portrait keeps its orientation.
    (ImagePixelSize(width: 6048, height: 8064), 2, 3024, 4032),
    // 108 MP: half is 27 MP, over the limit, so a quarter.
    (ImagePixelSize(width: 12000, height: 9000), 4, 3000, 2250),
    // 300 MP panorama strip: an eighth.
    (ImagePixelSize(width: 40000, height: 7500), 8, 5000, 938),
    // Odd edges round down, never above the fraction.
    (ImagePixelSize(width: 5713, height: 4285), 2, 2856, 2142),
] as [(ImagePixelSize, Int, Int, Int)])
func fallbackUsesTheLargestPowerOfTwoReductionThatFits(size: ImagePixelSize, divisor: Int, width: Int, height: Int) {
    let limit = ShareSheetSizeLimit(sizes: [size])
    #expect(limit.fallbackDivisor(for: size) == divisor)
    let resize = limit.fallbackResize(for: size)
    #expect(resize == .longEdge(size.longEdge / divisor))
    #expect(resize.outputPixelCount(for: size) == width * height)
    #expect(resize.outputPixelCount(for: size) <= limit.pixelBudget)
    // The next larger output, one step less reduction, would not fit.
    if divisor > 2 {
        #expect(ImageToolsOptions.Resize.longEdge(size.longEdge / (divisor / 2)).outputPixelCount(for: size) > limit.pixelBudget)
    }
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
    // 24 MP: only sizes that keep more than 16 MP are replaced, by half.
    (photo24MP, .none, half24MP),
    (photo24MP, .longEdge(2048), nil),
    (photo24MP, .longEdge(4500), nil),
    (photo24MP, .longEdge(5000), half24MP),
    (photo24MP, .longEdge(8000), half24MP),
    (photo24MP, .percent(50), nil),
    (photo24MP, .percent(100), half24MP),
    (photo24MP, .fit(width: 1920, height: 1080), nil),
    (photo24MP, .fit(width: 8000, height: 8000), half24MP),
    // 48 MP: half size is 12 MP, so 50% stays as chosen.
    (photo48MP, .none, half48MP),
    (photo48MP, .longEdge(2048), nil),
    (photo48MP, .longEdge(8000), half48MP),
    (photo48MP, .percent(50), nil),
    (photo48MP, .percent(100), half48MP),
    (photo48MP, .fit(width: 1920, height: 1080), nil),
    (photo48MP, .fit(width: 8000, height: 8000), half48MP),
] as [(ImagePixelSize, ImageToolsOptions.Resize, ImageToolsOptions.Resize?)])
func effectiveOptionsInTheExtension(size: ImagePixelSize, resize: ImageToolsOptions.Resize, replacement: ImageToolsOptions.Resize?) {
    let limit = ShareSheetSizeLimit(sizes: [size])
    let options = ImageToolsOptions(resize: resize)
    let effective = limit.effectiveOptions(for: options, size: size)

    #expect(effective.resize == replacement ?? resize)
    #expect(limit.isFallbackUsed(for: options) == (replacement != nil))
    #expect((limit.fallbackNotice(for: options) != nil) == (replacement != nil))
    // Whatever was chosen, the run passes the processor's budget check.
    #expect(effective.resize.outputPixelCount(for: size) <= limit.pixelBudget)
}

@Test func onlyTheSizeIsReplaced() {
    let options = ImageToolsOptions(format: .png, resize: .none, compression: .targetSize(bytes: 1000), removeLocation: false)
    var expected = options
    expected.resize = half48MP
    #expect(ShareSheetSizeLimit(sizes: [photo48MP]).effectiveOptions(for: options, size: photo48MP) == expected)
}

@Test func outOfRangeValuesAreJudgedAsTheProcessorWillSeeThem() {
    // Sanitized to 100%, which is full size.
    let limit = ShareSheetSizeLimit(sizes: [photo48MP])
    #expect(limit.effectiveOptions(for: ImageToolsOptions(resize: .percent(500)), size: photo48MP).resize == half48MP)
}

/// Each image is judged on its own: images that fit keep the chosen size,
/// and each large one gets its own reduction.
@Test func aMixedBatchIsReducedPerImage() {
    let huge = ImagePixelSize(width: 12000, height: 9000)
    let limit = ShareSheetSizeLimit(sizes: [photo12MP, photo24MP, photo48MP, huge])
    let options = ImageToolsOptions()
    #expect(limit.isFallbackUsed(for: options))
    #expect(limit.effectiveOptions(for: options, size: photo12MP).resize == .none)
    #expect(limit.effectiveOptions(for: options, size: photo24MP).resize == half24MP)
    #expect(limit.effectiveOptions(for: options, size: photo48MP).resize == half48MP)
    #expect(limit.effectiveOptions(for: options, size: huge).resize == .longEdge(3000))
}

@Test func unknownSizesLeaveTheOptionsAlone() {
    // The processor still has the final say for an unreadable file.
    let limit = ShareSheetSizeLimit(sizes: [])
    #expect(limit.effectiveOptions(for: ImageToolsOptions(), size: nil).resize == .none)
    #expect(limit.fallbackNotice(for: ImageToolsOptions()) == nil)
}

@Test func noticesStateTheRealNumbers() throws {
    let single = try #require(ShareSheetSizeLimit(sizes: [photo48MP]).fallbackNotice(for: ImageToolsOptions()))
    #expect(single.contains("4032 × 3024 px"))
    #expect(single.contains("16 MP"))
    #expect(single.contains("app"))

    // A 12 MP photo is not reduced, so only one image is named.
    let oneOfTwo = try #require(ShareSheetSizeLimit(sizes: [photo12MP, photo24MP]).fallbackNotice(for: ImageToolsOptions()))
    #expect(oneOfTwo.contains("2856 × 2142 px"))

    let halves = try #require(ShareSheetSizeLimit(sizes: [photo24MP, photo48MP]).fallbackNotice(for: ImageToolsOptions()))
    #expect(halves.contains("half their width and height here"))
    #expect(halves.contains("16 MP"))

    let mixed = try #require(ShareSheetSizeLimit(sizes: [photo48MP, ImagePixelSize(width: 12000, height: 9000)]).fallbackNotice(for: ImageToolsOptions()))
    #expect(mixed.contains("half their width and height or less"))

    #expect(ShareSheetSizeLimit(sizes: [photo48MP]).fallbackNotice(for: ImageToolsOptions(resize: .percent(50))) == nil)
    #expect(ShareSheetSizeLimit(sizes: [photo48MP]).appOnlyNotice.contains("16 MP"))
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

/// Shares one photo with default options: it comes out at exactly half
/// its width and height.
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
        #expect(result.pixelWidth == size.width / 2)
        #expect(result.pixelHeight == size.height / 2)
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
        #expect(result.pixelWidth == 3024)
        #expect(result.pixelHeight == 3024)
        model.tearDown()
    }
}

/// A 12 MP and a 48 MP photo shared together: the 12 MP one keeps its
/// full size and only the 48 MP one is halved.
@MainActor
@Test func mixedBatchSharedWithDefaultsReducesOnlyTheLargePhoto() async throws {
    try await withTemporaryDirectory { directory in
        let small = try writeLargeImage(.jpeg, size: photo12MP, name: "Small", in: directory)
        let large = try writeLargeImage(.jpeg, size: photo48MP, name: "Large", in: directory)
        let model = ImageToolsModel(files: [small, large], workParent: directory.appending(path: "Work"), pixelBudget: ImageProcessor.shareExtensionPixelBudget)
        await model.process()

        #expect(model.allProcessed)
        let results = model.items.compactMap(\.result)
        #expect(results.map(\.pixelWidth) == [4032, 4032])
        #expect(results.map(\.pixelHeight) == [3024, 3024])
        #expect(!results[0].flags.contains(.resized))
        #expect(results[1].flags.contains(.resized))
        #expect(model.effectiveOptions(for: model.items[0]).resize == .none)
        #expect(model.effectiveOptions(for: model.items[1]).resize == half48MP)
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

            let item = try #require(model.items.first)
            #expect(item.result?.pixelWidth == 4032)
            #expect(model.effectiveOptions(for: item).resize == half48MP)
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
        #expect(model.items.first?.result?.pixelWidth == 4032)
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
        #expect(model.effectiveOptions(for: try #require(model.items.first)) == model.options)
        let result = try #require(model.items.first?.result)
        #expect(result.pixelWidth == photo48MP.width)
        #expect(result.pixelHeight == photo48MP.height)
        #expect(!result.flags.contains(.resized))
        model.tearDown()
    }
}

@Test(arguments: [(HostEnvironment.shareExtension, 4032), (.app, photo48MP.width)])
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
