import ColorTools
import CoreGraphics
import Foundation
import Observation
import PenknifeCore
import SwiftUI

extension ColorValue {
    /// The Core Graphics color, in this color's own space.
    var cgColor: CGColor {
        let name = space == .sRGB ? CGColorSpace.sRGB : CGColorSpace.displayP3
        let c = clamped
        return CGColor(colorSpace: CGColorSpace(name: name)!, components: [c.red, c.green, c.blue, c.alpha])
            ?? CGColor(gray: 0, alpha: 1)
    }

    /// The same color with full opacity.
    var opaque: ColorValue {
        ColorValue(space, red: red, green: green, blue: blue, alpha: 1)
    }

    /// The SwiftUI color, in this color's own space.
    var swiftUIColor: Color {
        let c = clamped
        return Color(space == .sRGB ? .sRGB : .displayP3, red: c.red, green: c.green, blue: c.blue, opacity: c.alpha)
    }

    /// Reads a color from the system color picker: sRGB when it fits,
    /// otherwise Display P3. `nil` when it cannot be converted.
    init?(cgColor: CGColor) {
        guard let extended = CGColorSpace(name: CGColorSpace.extendedSRGB),
              let srgb = cgColor.converted(to: extended, intent: .defaultIntent, options: nil),
              let components = srgb.components, components.count >= 3
        else { return nil }
        let alpha = components.count >= 4 ? Double(components[3]) : 1
        let candidate = ColorValue(.sRGB, red: Double(components[0]), green: Double(components[1]), blue: Double(components[2]), alpha: alpha)
        if candidate.isInside(1e-4) {
            self = candidate.clamped
        } else {
            self = ColorConversion.convert(candidate, to: .displayP3).clamped
        }
    }
}

/// The state behind the Color Picker screens: the current color, the photo
/// it may come from, and where in the photo it was picked.
///
/// - A chosen photo is copied into the model's own scratch folder
///   (``ScratchDirectory``), deleted when the model is released.
/// - Decoding happens off the main actor; a load that finishes after a
///   newer one started, or after the photo was cleared, is discarded
///   (``generation``).
/// - While a press-and-drag moves the point (``isDragging``), only
///   ``color`` and ``samplePoint`` change, for the swatch, HEX and point;
///   ``description``, which every value row reads, is brought up to date
///   when the drag ends, so a drag doesn't rebuild the whole form.
@MainActor
@Observable
final class ColorPickerModel {
    /// The color picked, kept up to date while dragging.
    private(set) var color: ColorValue = ColorValue(.sRGB, red: 0.0, green: 0.478, blue: 1.0)

    /// The color in every format, for the value rows: ``color`` except
    /// during a drag, when it stays at the color the drag started from.
    private(set) var description: ColorDescription = ColorDescription(ColorValue(.sRGB, red: 0.0, green: 0.478, blue: 1.0))

    /// Whether a press-and-drag is moving the point. Ending it brings
    /// ``description`` up to date.
    var isDragging = false {
        didSet {
            if !isDragging { description = ColorDescription(color) }
        }
    }

    /// The decoded photo, once loaded.
    private(set) var sampler: PixelSampler?

    /// Where the color was picked, as fractions of the photo's size;
    /// `nil` when it was not picked from the photo.
    private(set) var samplePoint: CGPoint?

    /// Whether picking averages the 3 × 3 pixels around the point.
    var averages = false {
        didSet {
            if let samplePoint { sample(at: samplePoint) }
        }
    }

    private(set) var isLoading = false

    /// Whether a color was picked here, from the photo, the color well,
    /// the palette or typed; Contrast Checker offers it only then.
    private(set) var hasPickedColor = false

    /// Why the photo could not be loaded.
    private(set) var message: String?

    /// Decodes a photo; ``PixelSampler`` unless a test passes its own.
    typealias Decoder = @Sendable (_ file: URL, _ maxPixels: Int) async -> Result<PixelSampler, any Error>

    @ObservationIgnored private(set) var generation = 0
    @ObservationIgnored private var scratch: ScratchDirectory?
    private let workParent: URL
    private let maxPixels: Int
    @ObservationIgnored private let decoder: Decoder

    init(workParent: URL = WorkDirectory.temporaryParent(), maxPixels: Int = PixelSampler.appScreenMaxPixels, decoder: Decoder? = nil) {
        self.workParent = workParent
        self.maxPixels = maxPixels
        self.decoder = decoder ?? { file, maxPixels in await Self.decode(file, maxPixels: maxPixels) }
    }

    /// The photo copy's folder, once made; tests use it.
    var workDirectoryURL: URL? { scratch?.directory.url }

    /// The live color in every format, for the header row's HEX while
    /// dragging. Only the fields read are formatted.
    var liveDescription: ColorDescription { ColorDescription(color) }

    // MARK: - Photo

    /// Copies `file` into the model's folder and loads it. With
    /// `removeSourceFolder`, the picker's own temporary folder is deleted.
    func importFile(_ file: URL, securityScoped: Bool = false, removeSourceFolder: Bool = false) async {
        generation += 1
        let run = generation
        isLoading = true
        message = nil
        do {
            scratch = nil
            let directory = try WorkDirectory.create(in: workParent)
            scratch = ScratchDirectory(directory)
            let copy = try await Self.copy(file, into: directory.url, securityScoped: securityScoped, removeSourceFolder: removeSourceFolder)
            await load(copy, run: run)
        } catch {
            guard run == generation else { return }
            isLoading = false
            message = error.localizedDescription
        }
    }

    /// Shows the loading state at once, while the photo picker is still
    /// transferring the photo, before ``importFile(_:securityScoped:removeSourceFolder:)``.
    /// Returns a token for ``transferFailed(_:token:)`` and
    /// ``isCurrentTransfer(_:)``.
    func beginTransfer() -> Int {
        generation += 1
        isLoading = true
        message = nil
        return generation
    }

    /// Whether `token` is still the newest photo being loaded.
    func isCurrentTransfer(_ token: Int) -> Bool { token == generation }

    /// Ends a transfer that brought no photo, with a message, unless a
    /// newer photo is already being loaded.
    func transferFailed(_ message: String, token: Int) {
        guard token == generation else { return }
        isLoading = false
        self.message = message
    }

    /// Loads a file the model does not own, such as a shared image.
    func loadFile(_ file: URL) async {
        generation += 1
        let run = generation
        isLoading = true
        message = nil
        await load(file, run: run)
    }

    private func load(_ file: URL, run: Int) async {
        let result = await decoder(file, maxPixels)
        // A newer load or a clear happened meanwhile: drop this one.
        guard run == generation else { return }
        isLoading = false
        switch result {
        case .success(let sampler):
            self.sampler = sampler
            sample(at: CGPoint(x: 0.5, y: 0.5))
        case .failure(let error):
            sampler = nil
            samplePoint = nil
            message = error.localizedDescription
        }
    }

    /// Forgets the photo and deletes its copy.
    func clearPhoto() {
        generation += 1
        sampler = nil
        samplePoint = nil
        isLoading = false
        message = nil
        scratch = nil
    }

    /// Picks the color at `point` (fractions of the photo's size).
    func sample(at point: CGPoint) {
        guard let sampler else { return }
        let clamped = CGPoint(x: min(max(point.x, 0), 1), y: min(max(point.y, 0), 1))
        samplePoint = clamped
        hasPickedColor = true
        color = sampler.color(atFraction: clamped, averaging: averages)
        if !isDragging { description = ColorDescription(color) }
    }

    /// Moves the sample point by a fraction of the photo, for VoiceOver.
    func nudge(dx: Double, dy: Double) {
        let point = samplePoint ?? CGPoint(x: 0.5, y: 0.5)
        sample(at: CGPoint(x: point.x + dx, y: point.y + dy))
    }

    // MARK: - Manual entry

    /// Whether the current color is already in `palette`, so Add to
    /// Palette shows it as added.
    func isInPalette(_ palette: [SavedColor]) -> Bool {
        Palette.contains(color, in: palette)
    }

    /// Uses `color`, e.g. from the system color picker or the palette.
    func setColor(_ color: ColorValue) {
        hasPickedColor = true
        self.color = color
        description = ColorDescription(color)
        samplePoint = nil
    }

    /// Reads typed text; returns the problem, or `nil` when it was used.
    func enter(_ text: String) -> String? {
        do {
            setColor(try ColorParser.parse(text))
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: - Background work

    @concurrent
    nonisolated static func decode(_ file: URL, maxPixels: Int) async -> Result<PixelSampler, any Error> {
        Result { try PixelSampler(contentsOf: file, maxPixels: maxPixels) }
    }

    @concurrent
    nonisolated static func copy(_ file: URL, into folder: URL, securityScoped: Bool, removeSourceFolder: Bool) async throws -> URL {
        let accessing = securityScoped && file.startAccessingSecurityScopedResource()
        defer { if accessing { file.stopAccessingSecurityScopedResource() } }
        let destination = folder.appending(path: file.lastPathComponent)
        try FileManager.default.copyItem(at: file, to: destination)
        if removeSourceFolder {
            try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
        }
        return destination
    }
}
