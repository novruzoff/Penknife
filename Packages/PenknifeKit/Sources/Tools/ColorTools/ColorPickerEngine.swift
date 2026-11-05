import CoreGraphics
import Foundation
import PenknifeCore

/// The share-sheet, job and intent entry point for Color Picker.
///
/// In-app code uses ``PixelSampler``, ``ColorConversion``, ``ColorParser``
/// and ``ContrastResult`` directly.
///
/// Category: `.media`, the closest existing category (colors are picked
/// from photos); `.developer` was the alternative, for the code snippets.
public struct ColorPickerEngine: ToolEngine {
    public static let descriptor = ToolDescriptor(
        id: "colorPicker",
        title: LocalizedStringResource("Color Picker", bundle: .module),
        summary: LocalizedStringResource("Pick colors from photos, convert them and check contrast.", bundle: .module),
        systemImage: "eyedropper",
        category: .media,
        tier: .free,
        hasInAppScreen: true,
        share: ShareCapability(acceptedKinds: [.image], maxItems: 1, weight: .light),
        hasAppIntent: false
    )

    /// Options keys for ``run(_:options:context:)``.
    public enum OptionKey {
        /// Where to sample, as fractions of the width and height
        /// ("0.5"); the center when missing.
        public static let x = "x"
        public static let y = "y"
        /// "true" to average the 3 × 3 pixels around the point.
        public static let average = "average"
    }

    public init() {}

    /// Describes one color as text, one format per line.
    ///
    /// - An `.imageFile` is sampled at the point in `options` (default:
    ///   the center).
    /// - `.text` is read as HEX, RGB or HSL.
    ///
    /// - Throws: ``PixelSamplerError``, ``ColorParseError``, or
    ///   ``ColorPickerError`` for other inputs.
    @concurrent
    public func run(_ inputs: [ToolInput], options: ToolOptions, context: ToolContext) async throws -> ToolOutput {
        guard inputs.count == 1, let input = inputs.first else { throw ColorPickerError.wrongInputCount(inputs.count) }
        let color: ColorValue
        switch input {
        case .imageFile(let url):
            let maxPixels = context.host == .shareExtension ? PixelSampler.shareExtensionMaxPixels : PixelSampler.appMaxPixels
            let sampler = try PixelSampler(contentsOf: url, maxPixels: maxPixels)
            let x = options[OptionKey.x].flatMap(Double.init) ?? 0.5
            let y = options[OptionKey.y].flatMap(Double.init) ?? 0.5
            color = sampler.color(atFraction: CGPoint(x: min(max(x, 0), 1), y: min(max(y, 0), 1)), averaging: options[OptionKey.average] == "true")
        case .text(let text):
            color = try ColorParser.parse(text)
        default:
            throw ColorPickerError.unsupportedInput(input.kind)
        }
        return .text(ColorDescription(color).summary)
    }
}

/// Errors for inputs Color Picker does not take.
public enum ColorPickerError: Error, Equatable, LocalizedError {
    case wrongInputCount(Int)
    case unsupportedInput(SharedItemKind)

    public var errorDescription: String? {
        switch self {
        case .wrongInputCount(let count):
            String(localized: "Color Picker needs one image or color, but received \(count).", bundle: .module)
        case .unsupportedInput(let kind):
            String(localized: "Color Picker accepts an image or a typed color, but received \(kind.rawValue).", bundle: .module)
        }
    }
}

/// A color kept in the saved palette.
public struct SavedColor: Sendable, Codable, Hashable, Identifiable {
    public let id: UUID
    public var color: ColorValue

    public init(id: UUID = UUID(), color: ColorValue) {
        self.id = id
        self.color = color
    }
}

/// Color Picker's stored settings.
public enum ColorPickerSettings {
    /// The saved palette, in the user's order.
    public static let paletteKey = SettingKey<[SavedColor]>("penknife.colorPicker.palette", default: [])
    /// Whether taps average the 3 × 3 pixels around the point.
    public static let averageKey = SettingKey<Bool>("penknife.colorPicker.average3x3", default: false)
    /// The contrast checker's last text and background colors.
    public static let contrastTextKey = SettingKey<ColorValue>("penknife.colorPicker.contrastText", default: .black)
    public static let contrastBackgroundKey = SettingKey<ColorValue>("penknife.colorPicker.contrastBackground", default: .white)

    /// The most colors the palette keeps; saving more drops the oldest.
    public static let maxPaletteColors = 100
}
