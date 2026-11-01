import Foundation

/// What ``ImageProcessor/shareExtensionPixelBudget`` means for the images
/// in one share: which sizes fit, and the size used when the chosen one
/// does not.
///
/// This only works out options for the session. It never changes the
/// user's saved options, so the app keeps "Original Size".
public struct ShareSheetSizeLimit: Sendable, Equatable {
    /// The upright sizes of the shared images whose size is known.
    public let sizes: [ImagePixelSize]
    /// The largest output, in pixels.
    public let pixelBudget: Int

    public init(sizes: [ImagePixelSize], pixelBudget: Int = ImageProcessor.shareExtensionPixelBudget) {
        self.sizes = sizes
        self.pixelBudget = pixelBudget
    }

    /// Whether `resize` would make any output larger than the budget.
    public func exceeds(_ resize: ImageToolsOptions.Resize) -> Bool {
        sizes.contains { resize.outputPixelCount(for: $0) > pixelBudget }
    }

    /// The options to run with: `options` as they are when every output
    /// fits, otherwise the same options with a long edge of
    /// ``fallbackLongEdge``.
    public func effectiveOptions(for options: ImageToolsOptions) -> ImageToolsOptions {
        guard exceeds(options.sanitized.resize) else { return options }
        var effective = options
        effective.resize = .longEdge(fallbackLongEdge)
        return effective
    }

    /// Whether ``effectiveOptions(for:)`` changes the size of `options`.
    public func isFallbackUsed(for options: ImageToolsOptions) -> Bool {
        exceeds(options.sanitized.resize)
    }

    /// The long edge used when the chosen size does not fit:
    /// ``ImageProcessor/shareExtensionFallbackLongEdge``, or less for a
    /// near-square image. A 4096 × 4096 output is 16.8 MP, over the budget,
    /// and would fail, so such an image lowers the edge for the session.
    /// Images that fit at the edge have no say in it.
    public var fallbackLongEdge: Int {
        sizes.reduce(ImageProcessor.shareExtensionFallbackLongEdge) { edge, size in
            let fits = ImageToolsOptions.Resize.longEdge(edge).outputPixelCount(for: size) <= pixelBudget
            return fits ? edge : min(edge, largestLongEdge(for: size))
        }
    }

    /// The largest long edge at which an image of `size` fits the budget.
    private func largestLongEdge(for size: ImagePixelSize) -> Int {
        let aspect = Double(size.longEdge) / Double(max(1, min(size.width, size.height)))
        var edge = min(size.longEdge, Int((Double(pixelBudget) * aspect).squareRoot()))
        // The short edge is rounded, so the estimate can be slightly over.
        while edge > 1, ImageToolsOptions.Resize.longEdge(edge).outputPixelCount(for: size) > pixelBudget {
            edge -= 1
        }
        return max(1, edge)
    }

    /// The limit in whole megapixels, as shown to the user.
    public var megapixels: Int { pixelBudget / 1_000_000 }

    /// Says that this share uses ``fallbackLongEdge`` instead of the chosen
    /// size. The edge is passed as text so it reads "4096", not "4,096".
    public var fallbackNotice: String {
        String(localized: "Using a \(String(fallbackLongEdge)) px long edge here to stay within the share sheet's \(megapixels) MP limit. Full size is available in the app.")
    }

    /// Explains the sizes marked "App Only".
    public var appOnlyNotice: String {
        String(localized: "Sizes marked App Only go over the share sheet's \(megapixels) MP limit for these images. Full size is available in the app.")
    }
}
