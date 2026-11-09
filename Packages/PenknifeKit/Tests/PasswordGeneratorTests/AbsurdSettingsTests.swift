import Foundation
import Testing
@testable import PasswordGenerator

// Saved lengths and word counts outside their ranges (an older build, or
// a hand-edited setting) are brought inside them on load, so generating
// never fails.

@Test(arguments: [Int.min, -1, 0, 3, 129, 1_000_000, Int.max])
func anAbsurdLengthIsClampedOnLoad(length: Int) throws {
    let loaded = PasswordGeneratorSettings.loaded(PasswordOptions(length: length))
    #expect(PasswordOptions.lengthRange.contains(loaded.length))
    #expect(try !PasswordGenerator.password(loaded).isEmpty)
}

@Test(arguments: [Int.min, -1, 0, 2, 11, Int.max])
func anAbsurdWordCountIsClampedOnLoad(count: Int) throws {
    var options = PassphraseOptions()
    options.wordCount = count
    let loaded = PasswordGeneratorSettings.loaded(options)
    #expect(PassphraseOptions.wordCountRange.contains(loaded.wordCount))
}

@Test func usableLengthsAreKept() {
    for length in PasswordOptions.lengthRange {
        #expect(PasswordGeneratorSettings.loaded(PasswordOptions(length: length)).length == length)
    }
}
