import Foundation
import Testing
@testable import ColorTools

@Test func colorToolsStringsComeFromItsCatalog() throws {
    let catalog = try ModuleCatalog.english("Sources/Tools/ColorTools/Localizable.xcstrings")
    #expect(PixelSamplerError.notAnImage(name: "Swatch.png").errorDescription == (try ModuleCatalog.format(catalog, "\"%@\" is not an image Penknife can read.", "Swatch.png")))
    #expect(String(localized: ColorPickerEngine.descriptor.title) == (try ModuleCatalog.format(catalog, "Color Picker")))
}

@Test func colorToolsUIStringsComeFromItsCatalog() throws {
    let catalog = try ModuleCatalog.english("Sources/Tools/ColorToolsUI/Localizable.xcstrings")
    #expect(catalog["Contrast Checker"] != nil)
    #expect(try ModuleCatalog.format(catalog, "Copy %@", "HEX") == "Copy HEX")
}
