import Foundation
import Testing
@testable import VideoCompressor

@Test func videoCompressorStringsComeFromItsCatalog() throws {
    let catalog = try ModuleCatalog.english("Sources/Tools/VideoCompressor/Localizable.xcstrings")
    #expect(VideoCompressorError.notAVideo(name: "Clip.mov").errorDescription == (try ModuleCatalog.format(catalog, "\"%@\" is not a video Penknife can read.", "Clip.mov")))
}

@Test func videoCompressorUIStringsComeFromItsCatalog() throws {
    let catalog = try ModuleCatalog.english("Sources/Tools/VideoCompressorUI/Localizable.xcstrings")
    #expect(catalog["Compress in Jobs"] != nil)
    #expect(catalog["Remove Location and Personal Details"] != nil)
}
