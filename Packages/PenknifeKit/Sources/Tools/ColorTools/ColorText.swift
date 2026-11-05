import Foundation

/// Why typed color text could not be read.
public enum ColorParseError: Error, Equatable, LocalizedError {
    case empty
    case unrecognized

    public var errorDescription: String? {
        switch self {
        case .empty:
            String(localized: "Type a color, e.g. #FF8800, rgb(255, 136, 0) or hsl(32, 100%, 50%).", bundle: .module)
        case .unrecognized:
            String(localized: "That isn't a color Penknife can read. Use HEX (#RGB, #RRGGBB, #RRGGBBAA), RGB (0 to 255) or HSL.", bundle: .module)
        }
    }
}

/// Reads typed colors: HEX, RGB and HSL, in sRGB.
public enum ColorParser {
    /// Reads `text` as HEX, then RGB, then HSL.
    public static func parse(_ text: String) throws(ColorParseError) -> ColorValue {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw .empty }
        if let color = hex(trimmed) ?? rgb(trimmed) ?? hsl(trimmed) { return color }
        throw .unrecognized
    }

    /// `#RGB`, `#RRGGBB` or `#RRGGBBAA`, with or without `#`, any case.
    public static func hex(_ text: String) -> ColorValue? {
        var digits = Substring(text.trimmingCharacters(in: .whitespaces))
        if digits.hasPrefix("#") { digits = digits.dropFirst() }
        guard [3, 6, 8].contains(digits.count), digits.allSatisfy(\.isHexDigit) else { return nil }
        let expanded = digits.count == 3 ? String(digits.flatMap { [$0, $0] }) : String(digits)
        var values: [Double] = []
        var index = expanded.startIndex
        while index < expanded.endIndex {
            let next = expanded.index(index, offsetBy: 2)
            guard let byte = UInt8(expanded[index..<next], radix: 16) else { return nil }
            values.append(Double(byte) / 255)
            index = next
        }
        return ColorValue(.sRGB, red: values[0], green: values[1], blue: values[2], alpha: values.count == 4 ? values[3] : 1)
    }

    /// `rgb(255, 136, 0)`, `rgba(255, 136, 0, 0.5)`, `255 136 0` or
    /// `255, 136, 0`: three values from 0 to 255 and an optional alpha
    /// from 0 to 1 (or a percentage).
    public static func rgb(_ text: String) -> ColorValue? {
        guard let parts = arguments(text, functions: ["rgba", "rgb"]), parts.count == 3 || parts.count == 4 else { return nil }
        var channels: [Double] = []
        for part in parts.prefix(3) {
            guard let value = Double(part), (0...255).contains(value) else { return nil }
            channels.append(value / 255)
        }
        var alpha = 1.0
        if parts.count == 4 {
            guard let value = alphaValue(parts[3]) else { return nil }
            alpha = value
        }
        return ColorValue(.sRGB, red: channels[0], green: channels[1], blue: channels[2], alpha: alpha)
    }

    /// `hsl(32, 100%, 50%)`, `hsla(...)` or `32 100% 50%`: hue in degrees
    /// (wrapped), saturation and lightness from 0 to 100, and an optional
    /// alpha. Inside `hsl()` the `%` is optional; three bare numbers
    /// without `%` are read as RGB by ``parse(_:)``, which tries RGB first.
    public static func hsl(_ text: String) -> ColorValue? {
        guard let parts = arguments(text, functions: ["hsla", "hsl"]), parts.count == 3 || parts.count == 4 else { return nil }
        let hueText = parts[0].hasSuffix("deg") ? String(parts[0].dropLast(3)) : parts[0]
        guard let hue = Double(hueText), hue.isFinite,
              let saturation = percent(parts[1]), let lightness = percent(parts[2])
        else { return nil }
        var alpha = 1.0
        if parts.count == 4 {
            guard let value = alphaValue(parts[3]) else { return nil }
            alpha = value
        }
        return ColorConversion.color(HSL(hue: hue, saturation: saturation, lightness: lightness), alpha: alpha)
    }

    /// The values inside `name(...)`, or of a bare list, split on commas,
    /// spaces and a `/` before alpha. `nil` when the text has another shape.
    private static func arguments(_ text: String, functions: [String]) -> [String]? {
        var body = text.trimmingCharacters(in: .whitespaces).lowercased()
        if let name = functions.first(where: { body.hasPrefix($0 + "(") }) {
            guard body.hasSuffix(")") else { return nil }
            body = String(body.dropFirst(name.count + 1).dropLast())
        } else if body.contains("(") || body.contains(")") {
            return nil
        }
        let parts = body
            .split(whereSeparator: { $0 == "," || $0 == " " || $0 == "/" })
            .map(String.init)
            .filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts
    }

    /// "50%" or "50" as 0.5; values outside 0...100 are rejected.
    private static func percent(_ text: String) -> Double? {
        let number = text.hasSuffix("%") ? String(text.dropLast()) : text
        guard let value = Double(number), (0...100).contains(value) else { return nil }
        return value / 100
    }

    /// Alpha as 0...1, or as a percentage.
    private static func alphaValue(_ text: String) -> Double? {
        if text.hasSuffix("%") { return percent(text) }
        guard let value = Double(text), (0...1).contains(value) else { return nil }
        return value
    }
}

/// The text shown and copied for a color.
///
/// HEX, RGB, HSL and HSB describe sRGB, so a Display P3 color outside sRGB
/// is shown by its nearest sRGB color there, and exactly in ``displayP3``
/// and ``oklch``.
public struct ColorDescription: Sendable, Equatable {
    public let color: ColorValue
    /// The color in sRGB: itself, or the nearest sRGB color.
    public let srgb: ColorValue
    /// Whether the color is outside sRGB.
    public let isOutsideSRGB: Bool

    public init(_ color: ColorValue) {
        self.color = color
        isOutsideSRGB = !GamutMapping.isInsideSRGB(color)
        srgb = GamutMapping.nearestSRGB(color)
    }

    private static func byte(_ value: Double) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }

    private static func number(_ value: Double, digits: Int) -> String {
        value.formatted(.number.precision(.fractionLength(0...digits)).locale(Locale(identifier: "en_US_POSIX")).grouping(.never))
    }

    /// "#FF8800", or "#FF880080" with alpha.
    public var hex: String {
        let parts = [srgb.red, srgb.green, srgb.blue] + (srgb.alpha < 1 ? [srgb.alpha] : [])
        return "#" + parts.map { String(format: "%02X", Self.byte($0)) }.joined()
    }

    /// "rgb(255 136 0)", or "rgb(255 136 0 / 0.5)".
    public var rgb: String {
        let channels = [srgb.red, srgb.green, srgb.blue].map { String(Self.byte($0)) }.joined(separator: " ")
        return "rgb(\(channels)\(alphaSuffix))"
    }

    /// "hsl(32 100% 50%)".
    public var hsl: String {
        let value = ColorConversion.hsl(srgb)
        return "hsl(\(Self.number(value.hue, digits: 1)) \(Self.number(value.saturation * 100, digits: 1))% \(Self.number(value.lightness * 100, digits: 1))%\(alphaSuffix))"
    }

    /// "hsb(32 100% 100%)". CSS has no HSB syntax; this follows HSL's.
    public var hsb: String {
        let value = ColorConversion.hsb(srgb)
        return "hsb(\(Self.number(value.hue, digits: 1)) \(Self.number(value.saturation * 100, digits: 1))% \(Self.number(value.brightness * 100, digits: 1))%\(alphaSuffix))"
    }

    /// "oklch(0.7927 0.1711 70.67)", from the exact color.
    public var oklch: String {
        let value = ColorConversion.oklch(color)
        return "oklch(\(Self.number(value.lightness, digits: 4)) \(Self.number(value.chroma, digits: 4)) \(Self.number(value.hue, digits: 2))\(alphaSuffix))"
    }

    /// "color(display-p3 1 0.5 0)", from the exact color.
    public var displayP3: String {
        let p3 = ColorConversion.convert(color, to: .displayP3).clamped
        let channels = [p3.red, p3.green, p3.blue].map { Self.number($0, digits: 4) }.joined(separator: " ")
        return "color(display-p3 \(channels)\(alphaSuffix))"
    }

    private var alphaSuffix: String {
        color.alpha < 1 ? " / \(Self.number(color.alpha, digits: 3))" : ""
    }

    private var swiftComponents: (space: RGBSpace, values: [String]) {
        let source = isOutsideSRGB ? ColorConversion.convert(color, to: .displayP3).clamped : srgb
        return (source.space, [source.red, source.green, source.blue, color.alpha].map { String(format: "%.3f", $0) })
    }

    /// A SwiftUI `Color` initializer for the exact color.
    public var swiftUISnippet: String {
        let (space, v) = swiftComponents
        return "Color(\(space == .sRGB ? ".sRGB" : ".displayP3"), red: \(v[0]), green: \(v[1]), blue: \(v[2]), opacity: \(v[3]))"
    }

    /// A UIKit `UIColor` initializer for the exact color.
    public var uiColorSnippet: String {
        let (space, v) = swiftComponents
        return space == .sRGB
            ? "UIColor(red: \(v[0]), green: \(v[1]), blue: \(v[2]), alpha: \(v[3]))"
            : "UIColor(displayP3Red: \(v[0]), green: \(v[1]), blue: \(v[2]), alpha: \(v[3]))"
    }

    /// Every format, one per line, for Copy All and the engine's output.
    public var summary: String {
        var lines = [
            "HEX \(hex)", "RGB \(rgb)", "HSL \(hsl)", "HSB \(hsb)", "OKLCH \(oklch)",
        ]
        if isOutsideSRGB || color.space == .displayP3 { lines.append("Display P3 \(displayP3)") }
        if isOutsideSRGB {
            lines.append(String(localized: "Outside sRGB; HEX, RGB, HSL and HSB show the nearest sRGB color.", bundle: .module))
        }
        return lines.joined(separator: "\n")
    }
}
