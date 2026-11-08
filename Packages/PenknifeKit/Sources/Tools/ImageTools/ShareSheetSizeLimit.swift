import Foundation
import UniformTypeIdentifiers

/// What a share-sheet pixel budget (``budget(for:sourceTypes:)``) means
/// for the images in one share: which sizes fit, and the size each image
/// uses when the chosen one does not.
///
/// This only works out options for the session. It never changes the
/// user's saved options, so the app keeps "Original Size".
///
/// Why the fallback is a power-of-two reduction, not a fixed long edge:
/// ImageIO's thumbnail decode (`CGImageSourceCreateThumbnailAtIndex`) can
/// decode JPEG and HEIC at a reduced scale only when the requested size is
/// at most half, a quarter, an eighth... of the source. Any other size
/// decodes the full image first and scales it down, so the full bitmap is
/// in memory. Measured on the iOS 27 Simulator, a 48 MP JPEG peaked at
/// 276 MB for a fixed 4096 px long edge and 145 MB for exactly half its
/// size (4032 px); the HEIC decode alone fell from 163 MB to 65 MB. So an
/// image over the budget uses the smallest power-of-two reduction (1/2,
/// 1/4, 1/8...) whose output fits, which is the largest output that both
/// fits and decodes subsampled.
public struct ShareSheetSizeLimit: Sendable, Equatable {
    /// The upright sizes of the shared images whose size is known.
    public let sizes: [ImagePixelSize]
    /// The largest output, in pixels.
    public let pixelBudget: Int

    /// The largest divisor tried. 1/64 of even a 16,384 px edge is 256 px,
    /// so any real image fits long before this.
    static let maxDivisor = 64

    // MARK: - Budgets per format

    /// The largest output, in pixels, the share extension makes in a format.
    ///
    /// The encoders need very different amounts of memory beside the
    /// decoded bitmap. Peak memory measured for a 12 MP output decoded from
    /// a HEIC photo (ImageIO, decode plus encode, above the process's
    /// starting footprint): PNG about 108 MB, HEIC about 96 MB, JPEG about
    /// 70 MB, so roughly 9, 8 and 6 bytes per output pixel. The share
    /// extension is ended above about 120 MB in all, including its own
    /// interface, so PNG and HEIC keep the work near 55 to 65 MB. JPEG is
    /// allowed about 75 MB, so a 12 MP iPhone photo (4032 × 3024, 12.19 MP)
    /// stays full size; the 70 MB measured for exactly that fits.
    ///
    /// | Output                          | Bytes per pixel | Budget  |
    /// |---------------------------------|-----------------|---------|
    /// | PNG, TIFF and other lossless    | ~9              | 6 MP    |
    /// | HEIC, HEIF, AVIF                | ~8              | 8 MP    |
    /// | JPEG                            | ~6              | 12.5 MP |
    public static func budget(forOutput type: UTType) -> Int {
        if type.conforms(to: .jpeg) { return 12_500_000 }
        if ImageProcessor.isLossy(type) { return 8_000_000 }
        return 6_000_000
    }

    /// The budget for a share whose images are of `sourceTypes`, converted
    /// to `format`: the smallest budget among the formats written, since
    /// "Original" keeps each image's own format. While no source type is
    /// known, "Original" uses the smallest budget of all.
    public static func budget(for format: ImageToolsOptions.Format, sourceTypes: [UTType]) -> Int {
        // Any source gives the same output for a fixed format.
        let sources = sourceTypes.isEmpty && format != .original ? [UTType.png] : sourceTypes
        return sources
            .map { budget(forOutput: ImageProcessor.resolvedType(format, source: $0)) }
            .min() ?? budget(forOutput: .png)
    }

    public init(sizes: [ImagePixelSize], pixelBudget: Int = ImageProcessor.shareExtensionPixelBudget) {
        self.sizes = sizes
        self.pixelBudget = pixelBudget
    }

    /// Whether `resize` would make any output larger than the budget.
    public func exceeds(_ resize: ImageToolsOptions.Resize) -> Bool {
        sizes.contains { exceeds(resize, for: $0) }
    }

    /// Whether `resize` would make the output for an image of `size`
    /// larger than the budget.
    func exceeds(_ resize: ImageToolsOptions.Resize, for size: ImagePixelSize) -> Bool {
        resize.outputPixelCount(for: size) > pixelBudget
    }

    /// Whether ``effectiveOptions(for:size:)`` changes the size of
    /// `options` for any of the images.
    public func isFallbackUsed(for options: ImageToolsOptions) -> Bool {
        exceeds(options.sanitized.resize)
    }

    /// The options to run one image of `size` with: `options` as they are
    /// when its output fits, otherwise the same options with the size
    /// replaced by ``fallbackResize(for:)``. Only the size is replaced. An
    /// unknown size leaves the options alone; the processor still refuses
    /// an output over the budget before decoding.
    public func effectiveOptions(for options: ImageToolsOptions, size: ImagePixelSize?) -> ImageToolsOptions {
        guard let size, exceeds(options.sanitized.resize, for: size) else { return options }
        var effective = options
        effective.resize = fallbackResize(for: size)
        return effective
    }

    /// The smallest power of two, from 2 up, that the width and height of
    /// an image of `size` can be divided by so the output fits the budget.
    public func fallbackDivisor(for size: ImagePixelSize) -> Int {
        var divisor = 2
        while divisor < Self.maxDivisor,
              exceeds(.longEdge(reducedLongEdge(size, by: divisor)), for: size) {
            divisor *= 2
        }
        return divisor
    }

    /// The size an image of `size` uses when its chosen size is over the
    /// budget: its long edge divided by ``fallbackDivisor(for:)``.
    public func fallbackResize(for size: ImagePixelSize) -> ImageToolsOptions.Resize {
        .longEdge(reducedLongEdge(size, by: fallbackDivisor(for: size)))
    }

    /// The long edge divided by `divisor`, rounded down so the request is
    /// never above the fraction ImageIO can decode subsampled.
    private func reducedLongEdge(_ size: ImagePixelSize, by divisor: Int) -> Int {
        max(1, size.longEdge / divisor)
    }

    /// Says how this share replaces the chosen size, or `nil` when every
    /// image fits as chosen. With one reduced image the notice gives its
    /// new size; numbers are passed as text so they read "4032", not
    /// "4,032".
    public func fallbackNotice(for options: ImageToolsOptions) -> String? {
        let resize = options.sanitized.resize
        let reduced = sizes.filter { exceeds(resize, for: $0) }
        guard let first = reduced.first else { return nil }

        if reduced.count == 1 {
            let output = fallbackResize(for: first)
            let scale = Double(output.targetLongEdge(for: first)) / Double(first.longEdge)
            let width = String(Int((Double(first.width) * scale).rounded()))
            let height = String(Int((Double(first.height) * scale).rounded()))
            return String(localized: "Using \(width) × \(height) px here so it fits in the share sheet's memory. Full size is available in the app.", bundle: .module)
        }
        if reduced.allSatisfy({ fallbackDivisor(for: $0) == 2 }) {
            return String(localized: "Large images use half their width and height here so they fit in the share sheet's memory. Full size is available in the app.", bundle: .module)
        }
        return String(localized: "Large images use half their width and height or less here so they fit in the share sheet's memory. Full size is available in the app.", bundle: .module)
    }

    /// Explains the sizes marked "App Only".
    public var appOnlyNotice: String {
        String(localized: "Sizes marked App Only don't fit in the share sheet's memory for these images. Full size is available in the app.", bundle: .module)
    }
}
