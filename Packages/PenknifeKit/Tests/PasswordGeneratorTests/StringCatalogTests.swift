import Foundation
import Testing
@testable import PasswordGenerator

@Test func passwordGeneratorStringsComeFromItsCatalog() throws {
    let catalog = try ModuleCatalog.english("Sources/Tools/PasswordGenerator/Localizable.xcstrings")
    #expect(String(localized: PasswordStrength.strong.title) == (try ModuleCatalog.format(catalog, "Strong")))
    // A positional key: "%1$@, %2$lld bits".
    #expect(try ModuleCatalog.format(catalog, "%@, %lld bits", "Strong", 96) == "Strong, 96 bits")
}
