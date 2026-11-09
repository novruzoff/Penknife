import Foundation
import Testing
@testable import TextTools

@Test func textToolsStringsComeFromItsCatalog() throws {
    let catalog = try ModuleCatalog.english("Sources/Tools/TextTools/Localizable.xcstrings")
    #expect(String(localized: TextToolsEngine.descriptor.title) == (try ModuleCatalog.format(catalog, "Text Tools")))
    #expect(catalog["%lld min"] != nil)
    // The hash picker marks the insecure algorithms.
    #expect(catalog["MD5 (Not Secure)"] != nil)
    // The empty result column on regular width.
    #expect(catalog["No Result"] != nil)
}
