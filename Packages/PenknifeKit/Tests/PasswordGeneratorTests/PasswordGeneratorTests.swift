import Foundation
import Testing
@testable import PasswordGenerator

private func password(_ options: PasswordOptions, seed: UInt64) throws -> String {
    var rng = SeededGenerator(seed: seed)
    return try PasswordGenerator.password(options, using: &rng)
}

private func passphrase(_ options: PassphraseOptions, seed: UInt64) throws -> String {
    var rng = SeededGenerator(seed: seed)
    return try PasswordGenerator.passphrase(options, using: &rng)
}

private let words = Set((try? Wordlist.eff.get()) ?? [])

// MARK: - Wordlist

@Test func wordlistHas7776UniqueLowercaseWords() throws {
    let list = try Wordlist.eff.get()
    #expect(list.count == 7776)
    #expect(Set(list).count == 7776)
    #expect(list.allSatisfy { !$0.isEmpty })
    #expect(list.allSatisfy { $0 == $0.lowercased() })
    #expect(list.first == "abacus")
    #expect(list.last == "zoom")
}

@Test func wordlistErrors() {
    #expect(Wordlist.load(from: nil) == .failure(.wordlistMissing))
    #expect(Wordlist.parse("one\ntwo\nthree\n") == .failure(.wordlistWrongSize(3)))
}

// MARK: - Passwords

@Test(arguments: [4, 5, 20, 64, 128])
func passwordLengthMatchesOptions(_ length: Int) throws {
    for seed in UInt64(0)..<20 {
        #expect(try password(PasswordOptions(length: length), seed: seed).count == length)
    }
}

struct SetSelection: CustomTestStringConvertible, Sendable {
    let sets: [PasswordCharacterSet]
    var testDescription: String { sets.map(\.rawValue).joined(separator: "+") }

    var options: PasswordOptions {
        PasswordOptions(
            length: 64,
            includeUppercase: sets.contains(.uppercase),
            includeLowercase: sets.contains(.lowercase),
            includeDigits: sets.contains(.digits),
            includeSymbols: sets.contains(.symbols)
        )
    }

    static let all: [SetSelection] = PasswordCharacterSet.allCases.map { SetSelection(sets: [$0]) } + [
        SetSelection(sets: [.uppercase, .digits]),
        SetSelection(sets: [.lowercase, .symbols]),
        SetSelection(sets: PasswordCharacterSet.allCases),
    ]
}

@Test(arguments: SetSelection.all)
func onlySelectedCharactersAppear(_ selection: SetSelection) throws {
    let allowed = Set(selection.sets.flatMap { $0.characters(excludingAmbiguous: false) })
    for seed in UInt64(0)..<50 {
        let value = try password(selection.options, seed: seed)
        #expect(value.allSatisfy(allowed.contains))
    }
}

@Test(arguments: SetSelection.all)
func everySelectedSetIsPresent(_ selection: SetSelection) throws {
    var options = selection.options
    options.length = max(4, selection.sets.count)
    for seed in UInt64(0)..<500 {
        let value = try password(options, seed: seed)
        for set in selection.sets {
            let characters = Set(set.characters(excludingAmbiguous: false))
            #expect(value.contains(where: characters.contains), "Missing \(set) in \(value)")
        }
    }
}

@Test func requiredCharactersAreNotAlwaysAtTheStart() throws {
    // With shuffling, the first character is not always uppercase.
    let options = PasswordOptions(length: 4)
    let uppercase = Set(PasswordCharacterSet.uppercase.characters(excludingAmbiguous: false))
    let firstIsUppercase = try (UInt64(0)..<200).map { try password(options, seed: $0).first.map(uppercase.contains) ?? false }
    #expect(firstIsUppercase.contains(false))
    #expect(firstIsUppercase.contains(true))
}

@Test func excludeAmbiguousRemovesAmbiguousCharacters() throws {
    for set in PasswordCharacterSet.allCases {
        #expect(set.characters(excludingAmbiguous: true).allSatisfy { !PasswordCharacterSet.ambiguousCharacters.contains($0) })
    }
    let options = PasswordOptions(length: 128, excludeAmbiguous: true)
    for seed in UInt64(0)..<50 {
        let value = try password(options, seed: seed)
        #expect(!value.contains(where: PasswordCharacterSet.ambiguousCharacters.contains))
    }
}

@Test(arguments: [
    (
        PasswordOptions(includeUppercase: false, includeLowercase: false, includeDigits: false, includeSymbols: false),
        PasswordGeneratorError.noCharacterSetSelected
    ),
    (PasswordOptions(length: 3), .lengthBelowRequiredSets(length: 3, required: 4)),
    (PasswordOptions(length: 3, requireEachSelectedSet: false), .lengthOutOfRange(3)),
    (PasswordOptions(length: 129), .lengthOutOfRange(129)),
])
func invalidPasswordOptionsThrow(options: PasswordOptions, expected: PasswordGeneratorError) {
    #expect(throws: expected) { try password(options, seed: 1) }
}

// MARK: - Passphrases

@Test(arguments: [PassphraseSeparator.space, .period, .underscore], [3, 5, 10])
func passphraseUsesWordCountSeparatorAndListWords(separator: PassphraseSeparator, wordCount: Int) throws {
    let options = PassphraseOptions(wordCount: wordCount, separator: separator)
    for seed in UInt64(0)..<20 {
        let parts = try passphrase(options, seed: seed).components(separatedBy: separator.text)
        #expect(parts.count == wordCount)
        #expect(parts.allSatisfy(words.contains))
    }
}

@Test func hyphenSeparatorJoinsTheSameWords() throws {
    // Some EFF words contain hyphens, so compare against a space-separated
    // passphrase from the same seed instead of splitting on "-".
    for seed in UInt64(0)..<20 {
        let hyphenated = try passphrase(PassphraseOptions(separator: .hyphen), seed: seed)
        let spaced = try passphrase(PassphraseOptions(separator: .space), seed: seed)
        #expect(hyphenated == spaced.replacing(" ", with: "-"))
    }
}

@Test func capitalizeUppercasesTheFirstLetterOfEachWord() throws {
    let options = PassphraseOptions(separator: .space, capitalize: true)
    for seed in UInt64(0)..<20 {
        for word in try passphrase(options, seed: seed).components(separatedBy: " ") {
            #expect(word.first?.isUppercase == true)
            #expect(words.contains(word.lowercased()))
        }
    }
}

@Test func includeNumberAppendsExactlyOneDigitToOneWord() throws {
    let options = PassphraseOptions(separator: .space, includeNumber: true)
    var positions = Set<Int>()
    for seed in UInt64(0)..<100 {
        let parts = try passphrase(options, seed: seed).components(separatedBy: " ")
        #expect(parts.joined().count(where: \.isNumber) == 1)
        let index = try #require(parts.firstIndex { $0.last?.isNumber == true })
        positions.insert(index)
        #expect(parts.map { $0.filter { !$0.isNumber } }.allSatisfy(words.contains))
    }
    #expect(positions.count > 1)
}

@Test(arguments: [2, 11])
func invalidWordCountThrows(_ wordCount: Int) {
    #expect(throws: PasswordGeneratorError.wordCountOutOfRange(wordCount)) {
        try passphrase(PassphraseOptions(wordCount: wordCount), seed: 1)
    }
}

// MARK: - Determinism

@Test func sameSeedGivesSameResult() throws {
    #expect(try password(PasswordOptions(), seed: 42) == password(PasswordOptions(), seed: 42))
    #expect(try passphrase(PassphraseOptions(), seed: 42) == passphrase(PassphraseOptions(), seed: 42))
}

@Test func differentSeedsGiveDifferentResults() throws {
    let passwords = try Set((UInt64(0)..<50).map { try password(PasswordOptions(), seed: $0) })
    let passphrases = try Set((UInt64(0)..<50).map { try passphrase(PassphraseOptions(), seed: $0) })
    #expect(passwords.count == 50)
    #expect(passphrases.count == 50)
}

@Test func systemGeneratorOverloadsProduceValidResults() throws {
    #expect(try PasswordGenerator.password(PasswordOptions()).count == 20)
    #expect(try PasswordGenerator.passphrase(PassphraseOptions(separator: .space)).split(separator: " ").count == 5)
}

// MARK: - Entropy and strength

@Test(arguments: [
    (PasswordOptions(), 20 * log2(89.0)),
    (PasswordOptions(excludeAmbiguous: true), 20 * log2(84.0)),
    (PasswordOptions(length: 10, includeUppercase: false, includeLowercase: false, includeSymbols: false), 10 * log2(10.0)),
    (PasswordOptions(length: 16, includeDigits: false, includeSymbols: false), 16 * log2(52.0)),
    (PasswordOptions(includeUppercase: false, includeLowercase: false, includeDigits: false, includeSymbols: false), 0.0),
])
func passwordEntropy(options: PasswordOptions, expected: Double) {
    #expect(abs(PasswordGenerator.entropyBits(for: options) - expected) < 1e-9)
}

/// The cases for `passphraseEntropy`. An inline tuple literal in
/// `@Test(arguments:)` left the compiler to infer the element type from
/// the arithmetic, which timed out type-checking the x86_64 simulator
/// slice; the explicit `[(PassphraseOptions, Double)]` type removes that
/// inference. A namespace because the tests here are free functions.
private enum PassphraseEntropyCases {
    static let all: [(PassphraseOptions, Double)] = [
        (PassphraseOptions(), 5 * log2(7776.0)),
        (PassphraseOptions(wordCount: 3), 3 * log2(7776.0)),
        (PassphraseOptions(includeNumber: true), 5 * log2(7776.0) + log2(10.0) + log2(5.0)),
    ]
}

@Test(arguments: PassphraseEntropyCases.all)
func passphraseEntropy(options: PassphraseOptions, expected: Double) {
    #expect(abs(PasswordGenerator.entropyBits(for: options) - expected) < 1e-9)
}

@Test(arguments: [
    (0.0, PasswordStrength.weak),
    (39.99, .weak),
    (40.0, .fair),
    (59.99, .fair),
    (60.0, .strong),
    (79.99, .strong),
    (80.0, .veryStrong),
    (500.0, .veryStrong),
])
func strengthThresholds(bits: Double, expected: PasswordStrength) {
    #expect(PasswordStrength(bits: bits) == expected)
}
