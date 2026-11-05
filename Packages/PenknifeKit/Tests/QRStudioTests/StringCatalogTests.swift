import Foundation
import Testing
@testable import QRStudio

@Test func qrStudioStringsComeFromItsCatalog() throws {
    let catalog = try ModuleCatalog.english("Sources/Tools/QRStudio/Localizable.xcstrings")
    #expect(String(localized: QRStudioEngine.descriptor.title) == (try ModuleCatalog.format(catalog, "QR Studio")))
    #expect(catalog["Medium (15%)"] != nil)
}
