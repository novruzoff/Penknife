import Foundation
import Testing
@testable import ColorTools
@testable import ColorToolsUI

// Add to Palette shows "Added to Palette" while the current color is in
// the palette, by the same rule that keeps the palette free of duplicates,
// and comes back when a different color is picked.

private let red = ColorValue(.sRGB, red: 1, green: 0, blue: 0)
private let green = ColorValue(.sRGB, red: 0, green: 1, blue: 0)

@Test func containsUsesTheSameRuleAsAdding() {
    let palette = Palette.adding(red, to: [])
    #expect(Palette.contains(red, in: palette))
    // Rounds to the same 8-bit values, so adding it wouldn't add a color.
    #expect(Palette.contains(ColorValue(.sRGB, red: 1, green: 0.0001, blue: 0), in: palette))
    #expect(!Palette.contains(green, in: palette))
    // The same values in another color space are another color.
    #expect(!Palette.contains(ColorValue(.displayP3, red: 1, green: 0, blue: 0), in: palette))
    #expect(!Palette.contains(red, in: []))
}

@MainActor
@Test func theModelKnowsWhenItsColorIsInThePalette() {
    let model = ColorPickerModel()
    model.setColor(red)
    var palette: [SavedColor] = []
    #expect(!model.isInPalette(palette))

    // Adding it shows it as added.
    palette = Palette.adding(model.color, to: palette)
    #expect(model.isInPalette(palette))

    // Picking a different color restores the button.
    model.setColor(green)
    #expect(!model.isInPalette(palette))

    // Choosing the saved color again shows it as added again.
    model.setColor(red)
    #expect(model.isInPalette(palette))

    // Removing it from the palette restores the button.
    palette = Palette.removing(at: [0], from: palette)
    #expect(!model.isInPalette(palette))
}
