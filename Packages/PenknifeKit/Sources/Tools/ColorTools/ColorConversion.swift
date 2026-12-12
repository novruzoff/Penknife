import Foundation

/// Conversions between Color Picker's color models, done in code with
/// published constants so results are identical everywhere:
///
/// - sRGB transfer curve: IEC 61966-2-1 (also used by Display P3).
/// - RGB to XYZ matrices for sRGB and Display P3 (D65): CSS Color Module
///   Level 4, section 18 ("Sample code for color conversions").
/// - OKLab: Björn Ottosson, "A perceptual color space for image
///   processing" (2020), the matrices CSS Color 4 also uses.
/// - HSL and HSB: the standard hexcone formulas (CSS Color 4 for HSL).
public enum ColorConversion {
    // MARK: - Transfer curve

    /// Gamma-encoded to linear light. Odd extension keeps the sign, so
    /// out-of-range values from a wider space survive a round trip.
    static func linearize(_ value: Double) -> Double {
        let magnitude = abs(value)
        let linear = magnitude <= 0.04045 ? magnitude / 12.92 : pow((magnitude + 0.055) / 1.055, 2.4)
        return value < 0 ? -linear : linear
    }

    /// Linear light to gamma-encoded.
    static func encode(_ value: Double) -> Double {
        let magnitude = abs(value)
        let encoded = magnitude <= 0.0031308 ? magnitude * 12.92 : 1.055 * pow(magnitude, 1 / 2.4) - 0.055
        return value < 0 ? -encoded : encoded
    }

    static func linear(_ color: ColorValue) -> LinearRGB {
        LinearRGB(red: linearize(color.red), green: linearize(color.green), blue: linearize(color.blue))
    }

    // MARK: - XYZ

    // Matrices as given in CSS Color Module Level 4's color conversion
    // sample code, https://www.w3.org/TR/css-color-4/. Copyright © 2026
    // World Wide Web Consortium. See THIRD_PARTY_NOTICES.md.
    private static let sRGBToXYZ: [[Double]] = [
        [506_752.0 / 1_228_815, 87_881.0 / 245_763, 12_673.0 / 70_218],
        [87_098.0 / 409_605, 175_762.0 / 245_763, 12_673.0 / 175_545],
        [7_918.0 / 409_605, 87_881.0 / 737_289, 1_001_167.0 / 1_053_270],
    ]

    private static let xyzToSRGB: [[Double]] = [
        [12_831.0 / 3_959, -329.0 / 214, -1_974.0 / 3_959],
        [-851_781.0 / 878_810, 1_648_619.0 / 878_810, 36_519.0 / 878_810],
        [705.0 / 12_673, -2_585.0 / 12_673, 705.0 / 667],
    ]

    private static let p3ToXYZ: [[Double]] = [
        [608_311.0 / 1_250_200, 189_793.0 / 714_400, 198_249.0 / 1_000_160],
        [35_783.0 / 156_275, 247_089.0 / 357_200, 198_249.0 / 2_500_400],
        [0, 32_229.0 / 714_400, 5_220_557.0 / 5_000_800],
    ]

    private static let xyzToP3: [[Double]] = [
        [446_124.0 / 178_915, -333_277.0 / 357_830, -72_051.0 / 178_915],
        [-14_852.0 / 17_905, 63_121.0 / 35_810, 423.0 / 17_905],
        [11_844.0 / 330_415, -50_337.0 / 660_830, 316_169.0 / 330_415],
    ]

    private static func multiply(_ m: [[Double]], _ v: (Double, Double, Double)) -> (Double, Double, Double) {
        (
            m[0][0] * v.0 + m[0][1] * v.1 + m[0][2] * v.2,
            m[1][0] * v.0 + m[1][1] * v.1 + m[1][2] * v.2,
            m[2][0] * v.0 + m[2][1] * v.1 + m[2][2] * v.2
        )
    }

    static func xyz(_ color: ColorValue) -> XYZ {
        let l = linear(color)
        let r = multiply(color.space == .sRGB ? sRGBToXYZ : p3ToXYZ, (l.red, l.green, l.blue))
        return XYZ(x: r.0, y: r.1, z: r.2)
    }

    static func color(_ xyz: XYZ, in space: RGBSpace, alpha: Double) -> ColorValue {
        let l = multiply(space == .sRGB ? xyzToSRGB : xyzToP3, (xyz.x, xyz.y, xyz.z))
        return ColorValue(space, red: encode(l.0), green: encode(l.1), blue: encode(l.2), alpha: alpha)
    }

    /// `color` expressed in `space`, without clamping: a Display P3 color
    /// outside sRGB gets components below 0 or above 1.
    public static func convert(_ color: ColorValue, to space: RGBSpace) -> ColorValue {
        guard color.space != space else { return color }
        return self.color(xyz(color), in: space, alpha: color.alpha)
    }

    /// Relative luminance (CIE Y, 0 for black, 1 for white), as WCAG 2.x
    /// defines it for sRGB. Computed from the color's own space, so a
    /// Display P3 color is measured without being clamped first.
    public static func relativeLuminance(_ color: ColorValue) -> Double {
        xyz(color.clamped).y
    }

    // MARK: - OKLab and OKLCH

    public static func oklab(_ color: ColorValue) -> OKLab {
        let srgb = linear(convert(color, to: .sRGB))
        let l = 0.4122214708 * srgb.red + 0.5363325363 * srgb.green + 0.0514459929 * srgb.blue
        let m = 0.2119034982 * srgb.red + 0.6806995451 * srgb.green + 0.1073969566 * srgb.blue
        let s = 0.0883024619 * srgb.red + 0.2817188376 * srgb.green + 0.6299787005 * srgb.blue
        let l_ = cbrt(l), m_ = cbrt(m), s_ = cbrt(s)
        return OKLab(
            lightness: 0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_,
            a: 1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_,
            b: 0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_
        )
    }

    /// The color with OKLab coordinates `lab`, in `space`, unclamped.
    public static func color(_ lab: OKLab, in space: RGBSpace, alpha: Double = 1) -> ColorValue {
        let l_ = lab.lightness + 0.3963377774 * lab.a + 0.2158037573 * lab.b
        let m_ = lab.lightness - 0.1055613458 * lab.a - 0.0638541728 * lab.b
        let s_ = lab.lightness - 0.0894841775 * lab.a - 1.2914855480 * lab.b
        let l = l_ * l_ * l_, m = m_ * m_ * m_, s = s_ * s_ * s_
        let srgb = ColorValue(
            .sRGB,
            red: encode(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
            green: encode(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
            blue: encode(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s),
            alpha: alpha
        )
        return convert(srgb, to: space)
    }

    /// Chroma below this is treated as gray, whose hue is undefined.
    static let achromaticChroma = 0.000_04

    public static func oklch(_ color: ColorValue) -> OKLCH {
        let lab = oklab(color)
        let chroma = (lab.a * lab.a + lab.b * lab.b).squareRoot()
        var hue = chroma < achromaticChroma ? 0 : atan2(lab.b, lab.a) * 180 / .pi
        if hue < 0 { hue += 360 }
        return OKLCH(lightness: lab.lightness, chroma: chroma, hue: hue)
    }

    public static func color(_ lch: OKLCH, in space: RGBSpace, alpha: Double = 1) -> ColorValue {
        let radians = lch.hue * .pi / 180
        return color(OKLab(lightness: lch.lightness, a: lch.chroma * cos(radians), b: lch.chroma * sin(radians)), in: space, alpha: alpha)
    }

    /// The distance between two colors in OKLab ("deltaE OK").
    static func deltaEOK(_ first: ColorValue, _ second: ColorValue) -> Double {
        let a = oklab(first), b = oklab(second)
        let dl = a.lightness - b.lightness, da = a.a - b.a, db = a.b - b.b
        return (dl * dl + da * da + db * db).squareRoot()
    }

    // MARK: - HSL and HSB

    /// HSL of the color's components in its own space (clamped).
    public static func hsl(_ color: ColorValue) -> HSL {
        let c = color.clamped
        let maximum = max(c.red, c.green, c.blue), minimum = min(c.red, c.green, c.blue)
        let lightness = (maximum + minimum) / 2
        let delta = maximum - minimum
        guard delta > 1e-12 else { return HSL(hue: 0, saturation: 0, lightness: lightness) }
        let saturation = delta / (1 - abs(2 * lightness - 1))
        return HSL(hue: hue(c, maximum: maximum, delta: delta), saturation: min(saturation, 1), lightness: lightness)
    }

    /// HSB of the color's components in its own space (clamped).
    public static func hsb(_ color: ColorValue) -> HSB {
        let c = color.clamped
        let maximum = max(c.red, c.green, c.blue), minimum = min(c.red, c.green, c.blue)
        let delta = maximum - minimum
        guard delta > 1e-12, maximum > 0 else { return HSB(hue: 0, saturation: 0, brightness: maximum) }
        return HSB(hue: hue(c, maximum: maximum, delta: delta), saturation: delta / maximum, brightness: maximum)
    }

    private static func hue(_ c: ColorValue, maximum: Double, delta: Double) -> Double {
        var hue: Double
        if maximum == c.red {
            hue = (c.green - c.blue) / delta
        } else if maximum == c.green {
            hue = (c.blue - c.red) / delta + 2
        } else {
            hue = (c.red - c.green) / delta + 4
        }
        hue *= 60
        if hue < 0 { hue += 360 }
        return hue >= 360 ? hue - 360 : hue
    }

    /// The sRGB color for an HSL value. Hue wraps; saturation and
    /// lightness are clamped to 0...1.
    public static func color(_ hsl: HSL, alpha: Double = 1) -> ColorValue {
        let hue = hsl.hue.truncatingRemainder(dividingBy: 360) + (hsl.hue < 0 ? 360 : 0)
        let s = min(max(hsl.saturation, 0), 1), l = min(max(hsl.lightness, 0), 1)
        // CSS Color 4, "Converting HSL colors to sRGB colors".
        // Ported from the spec's sample function hslToRgb: material derived
        // from CSS Color Module Level 4, https://www.w3.org/TR/css-color-4/.
        // Copyright © 2026 World Wide Web Consortium. W3C Software and
        // Document License, see THIRD_PARTY_NOTICES.md.
        func channel(_ n: Double) -> Double {
            let k = (n + hue / 30).truncatingRemainder(dividingBy: 12)
            let a = s * min(l, 1 - l)
            return l - a * max(-1, min(k - 3, 9 - k, 1))
        }
        return ColorValue(.sRGB, red: channel(0), green: channel(8), blue: channel(4), alpha: alpha)
    }

    /// The sRGB color for an HSB value.
    public static func color(_ hsb: HSB, alpha: Double = 1) -> ColorValue {
        let hue = hsb.hue.truncatingRemainder(dividingBy: 360) + (hsb.hue < 0 ? 360 : 0)
        let s = min(max(hsb.saturation, 0), 1), v = min(max(hsb.brightness, 0), 1)
        func channel(_ n: Double) -> Double {
            let k = (n + hue / 60).truncatingRemainder(dividingBy: 6)
            return v - v * s * max(0, min(k, 4 - k, 1))
        }
        return ColorValue(.sRGB, red: channel(5), green: channel(3), blue: channel(1), alpha: alpha)
    }
}
