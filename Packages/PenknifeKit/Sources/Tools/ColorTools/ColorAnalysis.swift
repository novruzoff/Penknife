import Foundation

/// Whether a color fits in sRGB, and the closest sRGB color when it does
/// not.
public enum GamutMapping {
    /// Whether `color` can be shown exactly in sRGB.
    public static func isInsideSRGB(_ color: ColorValue) -> Bool {
        ColorConversion.convert(color, to: .sRGB).isInside(1e-4)
    }

    /// The closest sRGB color to `color`, by the CSS Color 4 gamut mapping
    /// algorithm ("Binary Search Gamut Mapping with Local MINDE"): keep
    /// OKLCH lightness and hue, lower chroma until clipping the result
    /// changes it by less than a just noticeable difference (deltaE OK
    /// 0.02), then clip. An sRGB color is returned unchanged.
    ///
    /// Derived from the algorithm in CSS Color Module Level 4,
    /// https://www.w3.org/TR/css-color-4/. Copyright © 2026 World Wide Web
    /// Consortium. W3C Software and Document License, see
    /// THIRD_PARTY_NOTICES.md.
    public static func nearestSRGB(_ color: ColorValue) -> ColorValue {
        let srgb = ColorConversion.convert(color, to: .sRGB)
        if srgb.isInside(1e-4) { return srgb.clamped }

        let origin = ColorConversion.oklch(color)
        if origin.lightness >= 1 { return ColorValue(.sRGB, red: 1, green: 1, blue: 1, alpha: color.alpha) }
        if origin.lightness <= 0 { return ColorValue(.sRGB, red: 0, green: 0, blue: 0, alpha: color.alpha) }

        let jnd = 0.02, epsilon = 0.0001
        var low = 0.0, high = origin.chroma
        var current = origin
        var clipped = srgb.clamped
        if ColorConversion.deltaEOK(clipped, srgb) < jnd { return clipped }

        var minInGamut = true
        while high - low > epsilon {
            let chroma = (low + high) / 2
            current.chroma = chroma
            let candidate = ColorConversion.color(current, in: .sRGB, alpha: color.alpha)
            if minInGamut, candidate.isInside(1e-6) {
                low = chroma
                continue
            }
            clipped = candidate.clamped
            let difference = ColorConversion.deltaEOK(clipped, candidate)
            if difference < jnd {
                if jnd - difference < epsilon { break }
                minInGamut = false
                low = chroma
            } else {
                high = chroma
            }
        }
        return clipped
    }
}

/// WCAG 2.x contrast between text and its background.
public struct ContrastResult: Sendable, Equatable {
    /// From 1 (no contrast) to 21 (black on white).
    public let ratio: Double

    /// WCAG 2.2 success criteria 1.4.3 (AA) and 1.4.6 (AAA). "Large" text
    /// is at least 18 pt, or 14 pt bold.
    public var passesAANormal: Bool { ratio >= 4.5 }
    public var passesAALarge: Bool { ratio >= 3 }
    public var passesAAANormal: Bool { ratio >= 7 }
    public var passesAAALarge: Bool { ratio >= 4.5 }

    /// The contrast of `text` over `background`.
    ///
    /// Both colors are measured in sRGB, where WCAG 2.x defines contrast;
    /// a Display P3 color outside sRGB is clipped to it first. Transparent
    /// text is blended over the background, which is what a reader sees.
    /// The background is treated as opaque, because what lies behind it
    /// is unknown.
    public init(text: ColorValue, background: ColorValue) {
        let opaqueBackground = ColorConversion.convert(background, to: .sRGB).clamped
        var shown = ColorConversion.convert(text, to: .sRGB).clamped
        if shown.alpha < 1 {
            // Blending happens in gamma-encoded sRGB, as browsers do.
            let a = shown.alpha
            shown = ColorValue(
                .sRGB,
                red: shown.red * a + opaqueBackground.red * (1 - a),
                green: shown.green * a + opaqueBackground.green * (1 - a),
                blue: shown.blue * a + opaqueBackground.blue * (1 - a)
            )
        }
        let first = ColorConversion.relativeLuminance(shown)
        let second = ColorConversion.relativeLuminance(ColorValue(opaqueBackground.space, red: opaqueBackground.red, green: opaqueBackground.green, blue: opaqueBackground.blue))
        let lighter = max(first, second), darker = min(first, second)
        ratio = (lighter + 0.05) / (darker + 0.05)
    }
}
