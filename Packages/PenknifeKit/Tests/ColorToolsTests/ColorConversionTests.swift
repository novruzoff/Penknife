import Foundation
import Testing
@testable import ColorTools

// Conversions against published values: OKLCH from CSS Color 4 and
// Ottosson's reference code, HSL from CSS, WCAG ratios from WCAG 2.x.

private func srgb(_ hex: String) -> ColorValue {
    ColorParser.hex(hex)!
}

private func close(_ a: Double, _ b: Double, _ tolerance: Double = 1e-4) -> Bool {
    abs(a - b) <= tolerance
}

private func close(_ a: ColorValue, _ b: ColorValue, _ tolerance: Double = 1e-6) -> Bool {
    a.space == b.space && close(a.red, b.red, tolerance) && close(a.green, b.green, tolerance)
        && close(a.blue, b.blue, tolerance) && close(a.alpha, b.alpha, tolerance)
}

// MARK: - Known values

@Test(arguments: [
    ("#FF0000", 0.627955, 0.257683, 29.233885),
    ("#00FF00", 0.866440, 0.294827, 142.495339),
    ("#0000FF", 0.452014, 0.313214, 264.052021),
    ("#FF8800", 0.744202, 0.181171, 56.458460),
])
func oklchMatchesReferenceValues(hex: String, lightness: Double, chroma: Double, hue: Double) {
    let value = ColorConversion.oklch(srgb(hex))
    #expect(close(value.lightness, lightness))
    #expect(close(value.chroma, chroma))
    #expect(close(value.hue, hue, 1e-3))
}

@Test func grayHasNoHue() {
    let white = ColorConversion.oklch(.white)
    #expect(close(white.lightness, 1))
    #expect(white.chroma < 1e-4)
    #expect(white.hue == 0)
    #expect(close(ColorConversion.oklch(.black).lightness, 0))
}

@Test(arguments: [
    ("#FF8800", 32.0, 1.0, 0.5),
    ("#808080", 0.0, 0.0, 0.50196),
    ("#336699", 210.0, 0.5, 0.4),
    ("#FFFFFF", 0.0, 0.0, 1.0),
])
func hslMatchesCSS(hex: String, hue: Double, saturation: Double, lightness: Double) {
    let value = ColorConversion.hsl(srgb(hex))
    #expect(close(value.hue, hue, 1e-3))
    #expect(close(value.saturation, saturation, 1e-3))
    #expect(close(value.lightness, lightness, 1e-3))
}

@Test func hsbOfOrange() {
    let value = ColorConversion.hsb(srgb("#FF8800"))
    #expect(close(value.hue, 32, 1e-3))
    #expect(close(value.saturation, 1))
    #expect(close(value.brightness, 1))
}

// MARK: - Round trips

private let samples: [ColorValue] = [
    srgb("#000000"), srgb("#FFFFFF"), srgb("#FF8800"), srgb("#336699"), srgb("#12AB34"),
    srgb("#7F7F7F"), srgb("#FEDCBA"), srgb("#0000FF"), ColorValue(.sRGB, red: 0.2, green: 0.4, blue: 0.6, alpha: 0.5),
]

@Test(arguments: samples)
func oklchRoundTrips(color: ColorValue) {
    let back = ColorConversion.color(ColorConversion.oklch(color), in: .sRGB, alpha: color.alpha)
    #expect(close(back, color, 1e-6))
}

@Test(arguments: samples)
func displayP3RoundTrips(color: ColorValue) {
    let p3 = ColorConversion.convert(color, to: .displayP3)
    #expect(p3.space == .displayP3)
    // Every sRGB color fits in Display P3.
    #expect(p3.isInside(1e-9))
    #expect(close(ColorConversion.convert(p3, to: .sRGB), color, 1e-9))
}

@Test(arguments: samples)
func hslAndHsbRoundTrip(color: ColorValue) {
    let fromHSL = ColorConversion.color(ColorConversion.hsl(color), alpha: color.alpha)
    let fromHSB = ColorConversion.color(ColorConversion.hsb(color), alpha: color.alpha)
    #expect(close(fromHSL, color, 1e-9))
    #expect(close(fromHSB, color, 1e-9))
}

@Test func hueWrapsAround() {
    let red = ColorConversion.color(HSL(hue: 360, saturation: 1, lightness: 0.5))
    let alsoRed = ColorConversion.color(HSL(hue: -360, saturation: 1, lightness: 0.5))
    #expect(close(red, srgb("#FF0000")))
    #expect(close(alsoRed, srgb("#FF0000")))
}

// MARK: - Gamut

@Test func displayP3PrimariesAreOutsideSRGB() {
    for p3 in [
        ColorValue(.displayP3, red: 1, green: 0, blue: 0),
        ColorValue(.displayP3, red: 0, green: 1, blue: 0),
        ColorValue(.displayP3, red: 0, green: 0, blue: 1),
    ] {
        #expect(!GamutMapping.isInsideSRGB(p3))
        #expect(!ColorConversion.convert(p3, to: .sRGB).isInside())
        let nearest = GamutMapping.nearestSRGB(p3)
        #expect(nearest.space == .sRGB)
        #expect(nearest.isInside())
        // Mapping keeps the hue close and only gives up chroma.
        let before = ColorConversion.oklch(p3), after = ColorConversion.oklch(nearest)
        #expect(abs(before.hue - after.hue) < 6)
        #expect(after.chroma < before.chroma)
    }
}

@Test func colorsInsideSRGBAreUnchanged() {
    let orange = srgb("#FF8800")
    #expect(GamutMapping.isInsideSRGB(orange))
    #expect(close(GamutMapping.nearestSRGB(orange), orange))
    // The same color written in Display P3 still fits in sRGB.
    let asP3 = ColorConversion.convert(orange, to: .displayP3)
    #expect(GamutMapping.isInsideSRGB(asP3))
    #expect(close(GamutMapping.nearestSRGB(asP3), orange, 1e-6))
}

@Test func p3WhiteAndBlackMapToSRGBWhiteAndBlack() {
    #expect(close(GamutMapping.nearestSRGB(ColorValue(.displayP3, red: 1, green: 1, blue: 1)), .white, 1e-6))
    #expect(close(GamutMapping.nearestSRGB(ColorValue(.displayP3, red: 0, green: 0, blue: 0)), .black, 1e-6))
}

// MARK: - Contrast

@Test func blackOnWhiteIsTwentyOneToOne() {
    let result = ContrastResult(text: .black, background: .white)
    #expect(close(result.ratio, 21, 1e-9))
    #expect(result.passesAAANormal && result.passesAAALarge && result.passesAANormal && result.passesAALarge)
    // The order of the two colors does not matter.
    #expect(close(ContrastResult(text: .white, background: .black).ratio, 21, 1e-9))
}

@Test func theSameColorIsOneToOne() {
    let result = ContrastResult(text: srgb("#336699"), background: srgb("#336699"))
    #expect(close(result.ratio, 1, 1e-9))
    #expect(!result.passesAALarge)
}

@Test func grayOnWhiteAroundTheAALine() {
    // #767676 is the lightest gray that passes AA for normal text on white.
    let passes = ContrastResult(text: srgb("#767676"), background: .white)
    #expect(close(passes.ratio, 4.54, 0.01))
    #expect(passes.passesAANormal)
    #expect(!passes.passesAAANormal)

    let fails = ContrastResult(text: srgb("#777777"), background: .white)
    #expect(close(fails.ratio, 4.48, 0.01))
    #expect(!fails.passesAANormal)
    #expect(fails.passesAALarge)
    #expect(fails.passesAAALarge == false)
}

@Test func transparentTextIsBlendedOverTheBackground() {
    let halfBlack = ColorValue(.sRGB, red: 0, green: 0, blue: 0, alpha: 0.5)
    let result = ContrastResult(text: halfBlack, background: .white)
    #expect(close(result.ratio, 3.98, 0.01))
}
