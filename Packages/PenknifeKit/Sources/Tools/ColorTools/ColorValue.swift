import Foundation

/// The RGB color spaces Color Picker works in. Both use the sRGB transfer
/// curve and the D65 white point; Display P3 has wider primaries, so it
/// holds colors sRGB cannot show.
public enum RGBSpace: String, Sendable, Codable, CaseIterable {
    case sRGB
    case displayP3
}

/// A color as gamma-encoded RGB components from 0 to 1 in one RGB space,
/// plus alpha from 0 to 1.
///
/// Components are stored as given; ``clamped`` limits them to 0...1. A
/// color converted from a wider space can have components outside 0...1,
/// which is how ``isInside(_:)`` detects that it is out of gamut.
public struct ColorValue: Sendable, Codable, Hashable {
    public var space: RGBSpace
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(_ space: RGBSpace = .sRGB, red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.space = space
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// Components limited to 0...1; non-finite values become 0.
    public var clamped: ColorValue {
        func clamp(_ value: Double) -> Double { value.isFinite ? min(max(value, 0), 1) : 0 }
        return ColorValue(space, red: clamp(red), green: clamp(green), blue: clamp(blue), alpha: clamp(alpha))
    }

    /// Whether every RGB component is within 0...1, allowing for rounding.
    public func isInside(_ tolerance: Double = 1e-6) -> Bool {
        [red, green, blue].allSatisfy { $0 >= -tolerance && $0 <= 1 + tolerance }
    }

    /// Fixed reference colors.
    public static let black = ColorValue(red: 0, green: 0, blue: 0)
    public static let white = ColorValue(red: 1, green: 1, blue: 1)
}

/// A color's linear-light components in one RGB space.
struct LinearRGB: Equatable {
    var red: Double
    var green: Double
    var blue: Double
}

/// CIE XYZ, D65 white, Y = 1 for white.
struct XYZ: Equatable {
    var x: Double
    var y: Double
    var z: Double
}

/// The OKLab color space (Björn Ottosson, 2020): L from 0 (black) to 1
/// (white), a and b around 0.
public struct OKLab: Sendable, Equatable {
    public var lightness: Double
    public var a: Double
    public var b: Double
}

/// OKLab in polar form: lightness, chroma and hue in degrees, as CSS
/// `oklch()` writes it.
public struct OKLCH: Sendable, Equatable {
    public var lightness: Double
    public var chroma: Double
    /// 0..<360; meaningless (reported as 0) when chroma is close to 0.
    public var hue: Double
}

/// Hue, saturation and lightness, the CSS `hsl()` model. Hue in degrees
/// 0..<360; saturation and lightness 0...1.
public struct HSL: Sendable, Equatable {
    public var hue: Double
    public var saturation: Double
    public var lightness: Double
}

/// Hue, saturation and brightness (also called HSV). Hue in degrees
/// 0..<360; saturation and brightness 0...1.
public struct HSB: Sendable, Equatable {
    public var hue: Double
    public var saturation: Double
    public var brightness: Double
}
