/// Options for a random-character password.
public struct PasswordOptions: Codable, Sendable, Equatable {
    /// The supported password lengths.
    public static let lengthRange = 4...128

    /// The number of characters, within ``lengthRange``.
    public var length: Int

    /// Whether to use uppercase letters A-Z.
    public var includeUppercase: Bool

    /// Whether to use lowercase letters a-z.
    public var includeLowercase: Bool

    /// Whether to use digits 0-9.
    public var includeDigits: Bool

    /// Whether to use the symbols in ``PasswordCharacterSet/symbols``.
    public var includeSymbols: Bool

    /// Whether to leave out characters that are easy to confuse when read
    /// or typed: `I`, `l`, `1`, `O` and `0`.
    public var excludeAmbiguous: Bool

    /// Whether every selected character set must appear at least once.
    public var requireEachSelectedSet: Bool

    /// Creates password options. The defaults give a 20-character password
    /// using all four character sets.
    public init(
        length: Int = 20,
        includeUppercase: Bool = true,
        includeLowercase: Bool = true,
        includeDigits: Bool = true,
        includeSymbols: Bool = true,
        excludeAmbiguous: Bool = false,
        requireEachSelectedSet: Bool = true
    ) {
        self.length = length
        self.includeUppercase = includeUppercase
        self.includeLowercase = includeLowercase
        self.includeDigits = includeDigits
        self.includeSymbols = includeSymbols
        self.excludeAmbiguous = excludeAmbiguous
        self.requireEachSelectedSet = requireEachSelectedSet
    }

    /// The selected character sets, in a fixed order.
    public var selectedSets: [PasswordCharacterSet] {
        PasswordCharacterSet.allCases.filter { set in
            switch set {
            case .uppercase: includeUppercase
            case .lowercase: includeLowercase
            case .digits: includeDigits
            case .symbols: includeSymbols
            }
        }
    }
}

/// A group of characters a password can draw from.
public enum PasswordCharacterSet: String, Sendable, CaseIterable {
    case uppercase
    case lowercase
    case digits
    case symbols

    /// The characters `I`, `l`, `1`, `O` and `0`, removed when
    /// ``PasswordOptions/excludeAmbiguous`` is on.
    public static let ambiguousCharacters: Set<Character> = ["I", "l", "1", "O", "0"]

    /// The set's characters, optionally without ``ambiguousCharacters``.
    ///
    /// Symbols leave out quotes, backslash, backtick, space and `|`, which
    /// often break when pasted into shells, config files or forms.
    public func characters(excludingAmbiguous: Bool) -> [Character] {
        let all: String = switch self {
        case .uppercase: "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
        case .lowercase: "abcdefghijklmnopqrstuvwxyz"
        case .digits: "0123456789"
        case .symbols: "!#$%&()*+,-./:;<=>?@[]^_{}~"
        }
        guard excludingAmbiguous else { return Array(all) }
        return all.filter { !Self.ambiguousCharacters.contains($0) }
    }
}

/// The character placed between passphrase words.
public enum PassphraseSeparator: String, Codable, Sendable, CaseIterable {
    case hyphen
    case space
    case period
    case underscore

    /// The separator as it appears in the passphrase.
    public var text: String {
        switch self {
        case .hyphen: "-"
        case .space: " "
        case .period: "."
        case .underscore: "_"
        }
    }
}

/// Options for a passphrase made of words from the EFF large wordlist.
public struct PassphraseOptions: Codable, Sendable, Equatable {
    /// The supported word counts.
    public static let wordCountRange = 3...10

    /// The number of words, within ``wordCountRange``.
    public var wordCount: Int

    /// The character between words.
    public var separator: PassphraseSeparator

    /// Whether to uppercase the first letter of each word.
    public var capitalize: Bool

    /// Whether to append one random digit to one random word.
    public var includeNumber: Bool

    /// Creates passphrase options. The defaults give five lowercase words
    /// joined by hyphens.
    public init(
        wordCount: Int = 5,
        separator: PassphraseSeparator = .hyphen,
        capitalize: Bool = false,
        includeNumber: Bool = false
    ) {
        self.wordCount = wordCount
        self.separator = separator
        self.capitalize = capitalize
        self.includeNumber = includeNumber
    }
}
