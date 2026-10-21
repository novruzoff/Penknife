import Foundation

/// Errors thrown by ``PasswordGenerator`` and ``PasswordGeneratorEngine``.
public enum PasswordGeneratorError: Error, Sendable, Equatable, LocalizedError {
    /// No character set is selected.
    case noCharacterSetSelected

    /// The length is shorter than the number of character sets that must
    /// each appear at least once.
    case lengthBelowRequiredSets(length: Int, required: Int)

    /// The password length is outside ``PasswordOptions/lengthRange``.
    case lengthOutOfRange(Int)

    /// The word count is outside ``PassphraseOptions/wordCountRange``.
    case wordCountOutOfRange(Int)

    /// The bundled wordlist could not be found or read.
    case wordlistMissing

    /// The bundled wordlist does not have 7776 words; it has this many.
    case wordlistWrongSize(Int)

    /// The engine received inputs; it takes none.
    case unexpectedInputs(Int)

    /// An engine option has a value that cannot be used.
    case invalidOption(name: String, value: String)

    public var errorDescription: String? {
        switch self {
        case .noCharacterSetSelected:
            "Select at least one character set."
        case .lengthBelowRequiredSets(let length, let required):
            "A \(length)-character password cannot include all \(required) selected character sets."
        case .lengthOutOfRange(let length):
            "Password length must be between \(PasswordOptions.lengthRange.lowerBound) and \(PasswordOptions.lengthRange.upperBound), not \(length)."
        case .wordCountOutOfRange(let count):
            "Passphrases must have between \(PassphraseOptions.wordCountRange.lowerBound) and \(PassphraseOptions.wordCountRange.upperBound) words, not \(count)."
        case .wordlistMissing:
            "The passphrase wordlist is missing."
        case .wordlistWrongSize(let count):
            "The passphrase wordlist has \(count) words instead of 7776."
        case .unexpectedInputs(let count):
            "Password Generator takes no input, but received \(count) items."
        case .invalidOption(let name, let value):
            "\"\(value)\" is not a valid value for the \(name) option."
        }
    }
}

/// Generates random passwords and passphrases.
///
/// Every random choice goes through an unbiased standard-library API
/// (`randomElement(using:)`, `shuffle(using:)`, `Int.random(in:using:)`);
/// random values are never reduced with `%`.
public enum PasswordGenerator {
    /// Generates a password with the system's secure random generator.
    ///
    /// Production code must use this overload: it always uses
    /// `SystemRandomNumberGenerator`, which is cryptographically secure on
    /// Apple platforms.
    ///
    /// - Throws: ``PasswordGeneratorError``.
    public static func password(_ options: PasswordOptions) throws -> String {
        var rng = SystemRandomNumberGenerator()
        return try password(options, using: &rng)
    }

    /// Generates a passphrase with the system's secure random generator.
    ///
    /// Production code must use this overload: it always uses
    /// `SystemRandomNumberGenerator`, which is cryptographically secure on
    /// Apple platforms.
    ///
    /// - Throws: ``PasswordGeneratorError``.
    public static func passphrase(_ options: PassphraseOptions) throws -> String {
        var rng = SystemRandomNumberGenerator()
        return try passphrase(options, using: &rng)
    }

    /// Generates a password using `rng`.
    ///
    /// When ``PasswordOptions/requireEachSelectedSet`` is on, one character
    /// is drawn from each selected set, the rest from all selected sets
    /// together, and the result is shuffled so the guaranteed characters
    /// land in random positions.
    ///
    /// - Important: Pass a deterministic generator only in tests. Use
    ///   ``password(_:)`` in production.
    /// - Throws: ``PasswordGeneratorError/noCharacterSetSelected``,
    ///   ``PasswordGeneratorError/lengthBelowRequiredSets(length:required:)``
    ///   or ``PasswordGeneratorError/lengthOutOfRange(_:)``.
    public static func password(
        _ options: PasswordOptions,
        using rng: inout some RandomNumberGenerator
    ) throws -> String {
        let sets = options.selectedSets.map { $0.characters(excludingAmbiguous: options.excludeAmbiguous) }
        guard !sets.isEmpty else {
            throw PasswordGeneratorError.noCharacterSetSelected
        }
        if options.requireEachSelectedSet, options.length < sets.count {
            throw PasswordGeneratorError.lengthBelowRequiredSets(length: options.length, required: sets.count)
        }
        guard PasswordOptions.lengthRange.contains(options.length) else {
            throw PasswordGeneratorError.lengthOutOfRange(options.length)
        }

        let pool = sets.flatMap { $0 }
        var characters: [Character] = []
        characters.reserveCapacity(options.length)
        if options.requireEachSelectedSet {
            for set in sets {
                // Sets are never empty, so randomElement always succeeds.
                if let character = set.randomElement(using: &rng) {
                    characters.append(character)
                }
            }
        }
        while characters.count < options.length {
            if let character = pool.randomElement(using: &rng) {
                characters.append(character)
            }
        }
        characters.shuffle(using: &rng)
        return String(characters)
    }

    /// Generates a passphrase from the EFF large wordlist using `rng`.
    ///
    /// - Important: Pass a deterministic generator only in tests. Use
    ///   ``passphrase(_:)`` in production.
    /// - Throws: ``PasswordGeneratorError/wordCountOutOfRange(_:)``, or a
    ///   wordlist error if the bundled list is missing or has the wrong
    ///   size.
    public static func passphrase(
        _ options: PassphraseOptions,
        using rng: inout some RandomNumberGenerator
    ) throws -> String {
        guard PassphraseOptions.wordCountRange.contains(options.wordCount) else {
            throw PasswordGeneratorError.wordCountOutOfRange(options.wordCount)
        }
        let wordlist = try Wordlist.eff.get()

        var words: [String] = []
        for _ in 0..<options.wordCount {
            if let word = wordlist.randomElement(using: &rng) {
                words.append(options.capitalize ? word.prefix(1).uppercased() + word.dropFirst() : word)
            }
        }
        if options.includeNumber {
            let index = Int.random(in: words.indices, using: &rng)
            let digit = Int.random(in: 0...9, using: &rng)
            words[index] += String(digit)
        }
        return words.joined(separator: options.separator.text)
    }

    /// The approximate strength of passwords generated with `options`:
    /// `length * log2(pool size)`, where the pool is every character in
    /// the selected sets. Returns 0 when no set is selected.
    ///
    /// This is an approximation. Requiring each selected set rules out
    /// passwords that miss a set, which slightly reduces the true entropy.
    public static func entropyBits(for options: PasswordOptions) -> Double {
        let poolSize = options.selectedSets
            .map { $0.characters(excludingAmbiguous: options.excludeAmbiguous).count }
            .reduce(0, +)
        guard poolSize > 0, options.length > 0 else { return 0 }
        return Double(options.length) * log2(Double(poolSize))
    }

    /// The strength of passphrases generated with `options`:
    /// `wordCount * log2(7776)`, plus `log2(10)` for the digit and
    /// `log2(wordCount)` for the word it is appended to when
    /// ``PassphraseOptions/includeNumber`` is on.
    ///
    /// This is an approximation that assumes an attacker knows the
    /// wordlist and the options.
    public static func entropyBits(for options: PassphraseOptions) -> Double {
        guard options.wordCount > 0 else { return 0 }
        var bits = Double(options.wordCount) * log2(Double(Wordlist.expectedCount))
        if options.includeNumber {
            bits += log2(10) + log2(Double(options.wordCount))
        }
        return bits
    }
}

/// A coarse rating of a password's entropy.
public enum PasswordStrength: String, Sendable, CaseIterable {
    /// Below 40 bits.
    case weak
    /// 40 bits up to, but not including, 60.
    case fair
    /// 60 bits up to, but not including, 80.
    case strong
    /// 80 bits or more.
    case veryStrong

    /// Rates an entropy estimate in bits.
    public init(bits: Double) {
        switch bits {
        case ..<40: self = .weak
        case ..<60: self = .fair
        case ..<80: self = .strong
        default: self = .veryStrong
        }
    }
}
