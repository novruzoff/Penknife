import Foundation
import Testing
@testable import PasswordGenerator

// The last character set can no longer be turned off, but settings saved
// before that may have every set off. Loading them restores the default
// sets and keeps every other option, so a password is generated instead
// of an error.

@Test func noCharacterSetsGetTheDefaultSetsBack() throws {
    let saved = PasswordOptions(
        length: 33,
        includeUppercase: false,
        includeLowercase: false,
        includeDigits: false,
        includeSymbols: false,
        excludeAmbiguous: true,
        requireEachSelectedSet: false
    )
    #expect(saved.selectedSets.isEmpty)

    let loaded = PasswordGeneratorSettings.loaded(saved)
    #expect(loaded.selectedSets == PasswordOptions().selectedSets)
    #expect(loaded.length == 33)
    #expect(loaded.excludeAmbiguous)
    #expect(!loaded.requireEachSelectedSet)
    #expect(try PasswordGenerator.password(loaded).count == 33)
}

@Test(arguments: [
    PasswordOptions(),
    PasswordOptions(includeUppercase: false, includeLowercase: false, includeDigits: true, includeSymbols: false),
    PasswordOptions(length: 8, includeSymbols: false, excludeAmbiguous: true),
])
func usableOptionsAreLeftAlone(options: PasswordOptions) {
    #expect(PasswordGeneratorSettings.loaded(options) == options)
}
