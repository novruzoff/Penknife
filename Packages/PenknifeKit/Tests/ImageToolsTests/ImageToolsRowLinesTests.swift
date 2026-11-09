import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ImageTools
@testable import ImageToolsUI

// Image rows show the quality only in Target Size mode, where each image's
// quality differs; with a fixed quality it is the slider's value. One image
// has no Total row: its own row already shows its sizes.

private func result(quality: Double?, flags: Set<ImageToolsResult.Flag> = []) -> ImageToolsResult {
    ImageToolsResult(
        outputURL: URL(filePath: "/tmp/IMG_0001.jpg"),
        format: .jpeg,
        pixelWidth: 1024,
        pixelHeight: 768,
        byteSize: 380_000,
        originalByteSize: 2_400_000,
        quality: quality,
        flags: flags
    )
}

@Test func aFixedQualityShowsNoQualityLine() {
    let lines = ImageToolsRowLines(result: result(quality: 0.8), compression: .quality(0.8))
    #expect(lines.quality == nil)
    #expect(lines.size.contains("× 768 pixels"))
    #expect(lines.bytes.contains(" to "))
    #expect(!lines.bytes.contains("over target"))
}

@Test func targetSizeShowsTheQualityFound() {
    let lines = ImageToolsRowLines(result: result(quality: 0.62), compression: .targetSize(bytes: 500_000))
    #expect(lines.quality == "Quality 62%")
}

@Test func targetSizeWithALosslessFormatShowsNoQuality() {
    let lines = ImageToolsRowLines(result: result(quality: nil, flags: [.qualityIgnored]), compression: .targetSize(bytes: 500_000))
    #expect(lines.quality == nil)
}

@Test func aMissedTargetSaysSoOnTheSizeLine() {
    let lines = ImageToolsRowLines(result: result(quality: 0.1, flags: [.targetSizeNotReached]), compression: .targetSize(bytes: 100_000))
    #expect(lines.bytes.hasSuffix("(over target)"))
    #expect(lines.quality == "Quality 10%")
}

@Test(arguments: [(0, false), (1, false), (2, true), (10, true)])
func theTotalRowNeedsTwoImages(count: Int, shows: Bool) {
    #expect(ImageToolsRowLines.showsTotal(itemCount: count) == shows)
}
