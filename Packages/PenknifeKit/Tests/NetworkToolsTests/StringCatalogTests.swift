import Foundation
import Testing
@testable import NetworkTools

@Test func networkToolsStringsComeFromItsCatalog() throws {
    let catalog = try ModuleCatalog.english("Sources/Tools/NetworkTools/Localizable.xcstrings")
    // "\"%1$@\" has no %2$@ records."
    let message = NetworkToolsError.noRecords(type: "MX", host: "example.com").errorDescription
    #expect(message == (try ModuleCatalog.format(catalog, "\"%@\" has no %@ records.", "example.com", "MX")))
    #expect(message == "\"example.com\" has no MX records.")
}

@Test func networkToolsUIStringsComeFromItsCatalog() throws {
    let catalog = try ModuleCatalog.english("Sources/Tools/NetworkToolsUI/Localizable.xcstrings")
    #expect(catalog["HTTPS Inspector"] != nil)
    #expect(try ModuleCatalog.format(catalog, "%lld %@", 301, "Moved") == "301 Moved")
}
