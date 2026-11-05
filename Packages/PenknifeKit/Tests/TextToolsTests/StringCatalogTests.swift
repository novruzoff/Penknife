import Foundation
import Testing
@testable import TextTools

@Test func textToolsStringsComeFromItsCatalog() throws {
    let catalog = try ModuleCatalog.english("Sources/Tools/TextTools/Localizable.xcstrings")
    #expect(String(localized: TextToolsEngine.descriptor.title) == (try ModuleCatalog.format(catalog, "Text Tools")))
    #expect(catalog["%lld min"] != nil)
}
