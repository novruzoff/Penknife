import Foundation
import Testing
@testable import PDFTools

// PDF to Images' resolution is one of three; a stored value that isn't
// (an absurd dpi would render enormous pages) is read back as 150 dpi.

@Test(arguments: [0, -72, 1, 600, 100_000, Int.max])
func anAbsurdStoredResolutionIsReadAs150(dpi: Int) throws {
    let json = Data(#"{"format":"jpeg","dpi":\#(dpi)}"#.utf8)
    let options = try JSONDecoder().decode(PDFToImagesOptions.self, from: json)
    #expect(options.dpi == 150)
    #expect(options.format == .jpeg)
}

@Test(arguments: PDFToImagesOptions.resolutions)
func eachOfferedResolutionRoundTrips(dpi: Int) throws {
    let options = PDFToImagesOptions(format: .png, dpi: dpi)
    let decoded = try JSONDecoder().decode(PDFToImagesOptions.self, from: JSONEncoder().encode(options))
    #expect(decoded == options)
}

@Test func missingFieldsGetTheDefaults() throws {
    let options = try JSONDecoder().decode(PDFToImagesOptions.self, from: Data("{}".utf8))
    #expect(options == PDFToImagesOptions())
}
