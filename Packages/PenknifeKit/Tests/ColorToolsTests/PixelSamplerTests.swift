import CoreGraphics
import Foundation
import ImageIO
import PenknifeCore
import Synchronization
import Testing
import UniformTypeIdentifiers
@testable import ColorTools
@testable import ColorToolsUI

// Sampling exact pixels from generated images, the 3 × 3 average, color
// spaces, orientation and large images; then the engine, the palette and
// the screen's model.

/// Runs `body` with a fresh folder that is deleted afterwards.
func withFolder<T>(_ body: (URL) async throws -> T) async throws -> T {
    let folder = FileManager.default.temporaryDirectory.appending(path: "ColorToolsTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    return try await body(folder)
}

/// Writes a PNG whose pixel (x, y), from the top left, is `pixel(x, y)` as
/// 8-bit RGB in `space`.
func writePNG(
    width: Int, height: Int, space: CFString = CGColorSpace.sRGB, orientation: Int = 1,
    type: UTType = .png, name: String = "Image.png", in folder: URL, pixel: (Int, Int) -> (UInt8, UInt8, UInt8)
) throws -> URL {
    var bytes = [UInt8](repeating: 255, count: width * height * 4)
    for y in 0..<height {
        for x in 0..<width {
            let (r, g, b) = pixel(x, y)
            let offset = (y * width + x) * 4
            bytes[offset] = r
            bytes[offset + 1] = g
            bytes[offset + 2] = b
        }
    }
    let colorSpace = try #require(CGColorSpace(name: space))
    let image = try bytes.withUnsafeMutableBytes { buffer -> CGImage in
        let context = try #require(CGContext(
            data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        return try #require(context.makeImage())
    }
    let url = folder.appending(path: name)
    let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, [kCGImagePropertyOrientation: orientation] as CFDictionary)
    #expect(CGImageDestinationFinalize(destination))
    return url
}

private func byteValues(_ color: ColorValue) -> [Int] {
    [color.red, color.green, color.blue].map { Int(($0 * 255).rounded()) }
}

/// A 4 × 3 image where every pixel has its own color.
private func grid(_ x: Int, _ y: Int) -> (UInt8, UInt8, UInt8) {
    (UInt8(x * 60), UInt8(y * 100), UInt8(200 - x * 10 - y * 20))
}

// MARK: - Exact pixels

@Test func everyPixelIsReadExactly() async throws {
    try await withFolder { folder in
        let url = try writePNG(width: 4, height: 3, in: folder, pixel: grid)
        let sampler = try PixelSampler(contentsOf: url)
        #expect(sampler.width == 4 && sampler.height == 3)
        #expect(sampler.space == .sRGB)
        #expect(sampler.convertedFrom == nil)
        #expect(sampler.scale == 1)
        for y in 0..<3 {
            for x in 0..<4 {
                let (r, g, b) = grid(x, y)
                #expect(byteValues(sampler.color(x: x, y: y)) == [Int(r), Int(g), Int(b)])
            }
        }
        // Outside the image is clamped to the edge.
        #expect(sampler.color(x: -5, y: 99) == sampler.color(x: 0, y: 2))
    }
}

@Test func aDisplayP3ImageIsSampledInDisplayP3() async throws {
    try await withFolder { folder in
        let url = try writePNG(width: 2, height: 2, space: CGColorSpace.displayP3, in: folder) { _, _ in (255, 0, 0) }
        let sampler = try PixelSampler(contentsOf: url)
        #expect(sampler.space == .displayP3)
        #expect(sampler.convertedFrom == nil)
        let color = sampler.color(x: 0, y: 0)
        #expect(byteValues(color) == [255, 0, 0])
        // P3 red is outside sRGB.
        #expect(ColorDescription(color).isOutsideSRGB)
    }
}

@Test func anotherColorSpaceIsConvertedToDisplayP3AndSaysSo() async throws {
    try await withFolder { folder in
        let url = try writePNG(width: 2, height: 2, space: CGColorSpace.adobeRGB1998, in: folder) { _, _ in (10, 200, 30) }
        let sampler = try PixelSampler(contentsOf: url)
        #expect(sampler.space == .displayP3)
        #expect(sampler.convertedFrom != nil)
    }
}

@Test func theAverageIsTakenInLinearLight() async throws {
    try await withFolder { folder in
        // A checkerboard of black and white.
        let url = try writePNG(width: 3, height: 3, in: folder) { x, y in
            (x + y) % 2 == 0 ? (0, 0, 0) : (255, 255, 255)
        }
        let sampler = try PixelSampler(contentsOf: url)
        #expect(byteValues(sampler.color(x: 1, y: 1)) == [0, 0, 0])
        // 4 white of 9 in linear light is 0.444, encoded 178, not the 113
        // that averaging encoded values would give.
        let average = sampler.color(x: 1, y: 1, averaging: true)
        #expect(byteValues(average) == [178, 178, 178])
        // At a corner only the 4 pixels inside count: 2 white of 4.
        let corner = sampler.color(x: 0, y: 0, averaging: true)
        #expect(byteValues(corner) == [188, 188, 188])
    }
}

@Test func orientationIsApplied() async throws {
    try await withFolder { folder in
        // Stored 4 × 3, displayed rotated 90° clockwise (orientation 6),
        // as a TIFF, which stores orientation and is lossless.
        let url = try writePNG(width: 4, height: 3, orientation: 6, type: .tiff, name: "Image.tiff", in: folder, pixel: grid)
        let sampler = try PixelSampler(contentsOf: url)
        #expect(sampler.width == 3 && sampler.height == 4)
        // After rotating clockwise, the stored bottom-left pixel is top left.
        let (r, g, b) = grid(0, 2)
        #expect(byteValues(sampler.color(x: 0, y: 0)) == [Int(r), Int(g), Int(b)])
    }
}

@Test func largeImagesAreReducedByAPowerOfTwo() async throws {
    try await withFolder { folder in
        let url = try writePNG(width: 400, height: 300, in: folder) { _, _ in (40, 80, 120) }
        let sampler = try PixelSampler(contentsOf: url, maxPixels: 40_000)
        #expect(sampler.originalWidth == 400)
        #expect(sampler.width == 200 && sampler.height == 150)
        #expect(sampler.scale == 0.5)
        #expect(byteValues(sampler.color(atFraction: CGPoint(x: 0.5, y: 0.5))) == [40, 80, 120])
    }
}

@Test func emptyMissingAndNonImageFilesAreReported() async throws {
    try await withFolder { folder in
        let empty = folder.appending(path: "empty.png")
        try Data().write(to: empty)
        #expect(throws: PixelSamplerError.notAnImage(name: "empty.png")) { try PixelSampler(contentsOf: empty) }

        #expect(throws: PixelSamplerError.unreadableFile(name: "missing.png")) {
            try PixelSampler(contentsOf: folder.appending(path: "missing.png"))
        }

        let text = folder.appending(path: "notes.png")
        try Data("not an image".utf8).write(to: text)
        #expect(throws: PixelSamplerError.notAnImage(name: "notes.png")) { try PixelSampler(contentsOf: text) }
    }
}

// MARK: - Engine

@Test func theEngineDescribesATypedColor() async throws {
    try await withFolder { folder in
        let output = try await ColorPickerEngine().run([.text("#FF8800")], options: .empty, context: ToolContext(host: .appIntent, workDirectory: folder))
        guard case .text(let text) = output else {
            Issue.record("Expected text")
            return
        }
        #expect(text.contains("HEX #FF8800"))
        #expect(text.contains("RGB rgb(255 136 0)"))
    }
}

@Test func theEngineSamplesASharedImageAtTheGivenPoint() async throws {
    try await withFolder { folder in
        let url = try writePNG(width: 4, height: 3, in: folder, pixel: grid)
        let options = ToolOptions([ColorPickerEngine.OptionKey.x: "0", ColorPickerEngine.OptionKey.y: "0"])
        let output = try await ColorPickerEngine().run([.imageFile(url)], options: options, context: ToolContext(host: .shareExtension, workDirectory: folder))
        guard case .text(let text) = output else {
            Issue.record("Expected text")
            return
        }
        #expect(text.contains("RGB rgb(0 0 200)"))
    }
}

@Test func theEngineRejectsOtherInputs() async throws {
    try await withFolder { folder in
        let context = ToolContext(host: .app, workDirectory: folder)
        await #expect(throws: ColorPickerError.wrongInputCount(0)) {
            _ = try await ColorPickerEngine().run([], options: .empty, context: context)
        }
        await #expect(throws: ColorPickerError.unsupportedInput(.pdf)) {
            _ = try await ColorPickerEngine().run([.pdfFile(folder)], options: .empty, context: context)
        }
        await #expect(throws: ColorParseError.unrecognized) {
            _ = try await ColorPickerEngine().run([.text("not a color")], options: .empty, context: context)
        }
    }
}

@Test func theDescriptorMatchesThePlan() {
    let descriptor = ColorPickerEngine.descriptor
    #expect(descriptor.id == "colorPicker")
    #expect(descriptor.category == .media)
    #expect(descriptor.tier == .free)
    #expect(descriptor.share?.acceptedKinds == [.image])
    #expect(descriptor.share?.maxItems == 1)
    #expect(descriptor.share?.weight == .light)
    #expect(ColorPickerSettings.paletteKey.name == "penknife.colorPicker.palette")
}

// MARK: - Palette

private let red = ColorValue(.sRGB, red: 1, green: 0, blue: 0)
private let green = ColorValue(.sRGB, red: 0, green: 1, blue: 0)
private let blue = ColorValue(.sRGB, red: 0, green: 0, blue: 1)

@Test func savingAddsToTheStartWithoutDuplicates() {
    var palette = Palette.adding(red, to: [])
    palette = Palette.adding(green, to: palette)
    #expect(palette.map(\.color) == [green, red])
    let redID = palette[1].id
    palette = Palette.adding(ColorValue(.sRGB, red: 1, green: 0.0001, blue: 0), to: palette)
    #expect(palette.map(\.id) == [redID, palette[1].id])
    #expect(palette.count == 2)
}

@Test func thePaletteKeepsAtMostAHundredColors() {
    var palette: [SavedColor] = []
    for index in 0..<120 {
        palette = Palette.adding(ColorValue(.sRGB, red: Double(index) / 255, green: 0, blue: 0), to: palette)
    }
    #expect(palette.count == ColorPickerSettings.maxPaletteColors)
    #expect(palette.first?.color.red == 119.0 / 255)
}

@Test func paletteColorsCanBeReorderedAndDeleted() {
    let palette = [red, green, blue].map { SavedColor(color: $0) }
    // As List reports dragging the first row below the second.
    #expect(Palette.moving(from: [0], to: 2, in: palette).map(\.color) == [green, red, blue])
    #expect(Palette.moving(from: [2], to: 0, in: palette).map(\.color) == [blue, red, green])
    #expect(Palette.moving(from: [0, 1], to: 3, in: palette).map(\.color) == [blue, red, green])
    #expect(Palette.removing(at: [1], from: palette).map(\.color) == [red, blue])
}

@Test func thePaletteIsStoredInSettings() throws {
    let suite = "ColorToolsTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = SettingsStore(defaults: defaults)
    let palette = Palette.adding(ColorValue(.displayP3, red: 1, green: 0, blue: 0), to: [SavedColor(color: red)])
    store.set(palette, for: ColorPickerSettings.paletteKey)
    #expect(SettingsStore(defaults: defaults).value(for: ColorPickerSettings.paletteKey) == palette)
}

// MARK: - Model

/// Lets a test hold a decode until it chooses to finish it.
private final class HeldDecoder: Sendable {
    let started: AsyncStream<Void>
    private let continuation: AsyncStream<Void>.Continuation
    private let release = Mutex<CheckedContinuation<Void, Never>?>(nil)

    init() {
        (started, continuation) = AsyncStream.makeStream()
    }

    var decoder: ColorPickerModel.Decoder {
        { file, maxPixels in
            await withCheckedContinuation { waiting in
                self.release.withLock { $0 = waiting }
                self.continuation.yield()
            }
            return Result { try PixelSampler(contentsOf: file, maxPixels: maxPixels) }
        }
    }

    func finish() {
        release.withLock { $0?.resume(); $0 = nil }
    }
}

@MainActor
@Test func pickingFromAPhotoSetsTheColor() async throws {
    try await withFolder { folder in
        let url = try writePNG(width: 4, height: 3, in: folder, pixel: grid)
        let model = ColorPickerModel(workParent: folder.appending(path: "Work"))
        await model.importFile(url)
        let sampler = try #require(model.sampler)
        #expect(model.samplePoint == CGPoint(x: 0.5, y: 0.5))

        model.sample(at: CGPoint(x: 0, y: 0))
        #expect(byteValues(model.color) == [0, 0, 200])
        model.nudge(dx: 0.3, dy: 0)
        #expect(byteValues(model.color) == byteValues(sampler.color(x: 1, y: 0)))

        // The copy lives in the model's folder, which clearing deletes.
        let work = try #require(model.workDirectoryURL)
        #expect(FileManager.default.fileExists(atPath: work.path(percentEncoded: false)))
        model.clearPhoto()
        #expect(model.sampler == nil)
        #expect(!FileManager.default.fileExists(atPath: work.path(percentEncoded: false)))
    }
}

@MainActor
@Test func aLoadThatFinishesAfterClearingIsDiscarded() async throws {
    try await withFolder { folder in
        let url = try writePNG(width: 4, height: 3, in: folder, pixel: grid)
        let held = HeldDecoder()
        let model = ColorPickerModel(workParent: folder, decoder: held.decoder)

        let load = Task { await model.loadFile(url) }
        var started = held.started.makeAsyncIterator()
        await started.next()
        model.clearPhoto()
        held.finish()
        await load.value

        #expect(model.sampler == nil)
        #expect(model.isLoading == false)
    }
}

@MainActor
@Test func typedColorsAreUsedOrExplained() {
    let model = ColorPickerModel()
    #expect(model.enter("#336699") == nil)
    #expect(model.description.hex == "#336699")
    #expect(model.enter("nope") != nil)
    #expect(model.description.hex == "#336699")
}
