import Foundation
import Testing
@testable import ColorTools

// Typed colors and the text shown for colors.

private func bytes(_ color: ColorValue) -> [Int] {
    [color.red, color.green, color.blue, color.alpha].map { Int(($0 * 255).rounded()) }
}

@Test(arguments: [
    ("#F80", [255, 136, 0, 255]),
    ("#FF8800", [255, 136, 0, 255]),
    ("ff8800", [255, 136, 0, 255]),
    ("  #Ff8800 ", [255, 136, 0, 255]),
    ("#FF880080", [255, 136, 0, 128]),
    ("rgb(255, 136, 0)", [255, 136, 0, 255]),
    ("RGB(255 136 0)", [255, 136, 0, 255]),
    ("rgba(255, 136, 0, 0.5)", [255, 136, 0, 128]),
    ("rgb(255 136 0 / 50%)", [255, 136, 0, 128]),
    ("255, 136, 0", [255, 136, 0, 255]),
    ("255 136 0", [255, 136, 0, 255]),
    ("hsl(32, 100%, 50%)", [255, 136, 0, 255]),
    ("hsl(32 100 50)", [255, 136, 0, 255]),
    ("32 100% 50%", [255, 136, 0, 255]),
    ("hsl(392deg 100% 50%)", [255, 136, 0, 255]),
    ("hsla(32, 100%, 50%, 0.5)", [255, 136, 0, 128]),
])
func validColorsAreRead(text: String, expected: [Int]) throws {
    #expect(bytes(try ColorParser.parse(text)) == expected)
}

@Test(arguments: [
    "#FF88", "#GG8800", "#FF88001", "rgb(256, 0, 0)", "rgb(1, 2)", "rgb(1, 2, 3", "rgb(-1, 0, 0)",
    "rgba(1, 2, 3, 2)", "hsl(32, 120%, 50%)", "hsl(abc, 10%, 10%)", "red", "12", "rgb()", "1 2 3 4 5",
])
func invalidColorsAreRejected(text: String) {
    #expect(throws: ColorParseError.unrecognized) {
        try ColorParser.parse(text)
    }
}

@Test func emptyTextIsReportedAsEmpty() {
    #expect(throws: ColorParseError.empty) {
        try ColorParser.parse("   ")
    }
}

@Test func formatsForAnSRGBColor() throws {
    let description = ColorDescription(try ColorParser.parse("#FF8800"))
    #expect(!description.isOutsideSRGB)
    #expect(description.hex == "#FF8800")
    #expect(description.rgb == "rgb(255 136 0)")
    #expect(description.hsl == "hsl(32 100% 50%)")
    #expect(description.hsb == "hsb(32 100% 100%)")
    #expect(description.oklch == "oklch(0.7442 0.1812 56.46)")
    #expect(description.swiftUISnippet == "Color(.sRGB, red: 1.000, green: 0.533, blue: 0.000, opacity: 1.000)")
    #expect(description.uiColorSnippet == "UIColor(red: 1.000, green: 0.533, blue: 0.000, alpha: 1.000)")
    #expect(!description.summary.contains("Display P3"))
}

@Test func alphaIsShownInEveryFormat() throws {
    let description = ColorDescription(try ColorParser.parse("#FF880080"))
    #expect(description.hex == "#FF880080")
    #expect(description.rgb == "rgb(255 136 0 / 0.502)")
    #expect(description.oklch.hasSuffix(" / 0.502)"))
}

@Test func aColorOutsideSRGBNamesItsNearestSRGBColor() {
    let p3Red = ColorValue(.displayP3, red: 1, green: 0, blue: 0)
    let description = ColorDescription(p3Red)
    #expect(description.isOutsideSRGB)
    #expect(description.displayP3 == "color(display-p3 1 0 0)")
    // The HEX is the nearest sRGB color, which is a red.
    #expect(description.hex.hasPrefix("#FF"))
    #expect(description.swiftUISnippet == "Color(.displayP3, red: 1.000, green: 0.000, blue: 0.000, opacity: 1.000)")
    #expect(description.uiColorSnippet == "UIColor(displayP3Red: 1.000, green: 0.000, blue: 0.000, alpha: 1.000)")
    #expect(description.summary.contains("Display P3 color(display-p3 1 0 0)"))
    #expect(description.summary.contains("Outside sRGB"))
}
