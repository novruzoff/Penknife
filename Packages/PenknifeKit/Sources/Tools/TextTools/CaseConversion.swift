/// The letter cases and identifier styles ``CaseConversion`` can produce.
public enum TextCase: String, Sendable, Codable, CaseIterable {
    /// ALL LETTERS UPPERCASE, spacing preserved.
    case upper
    /// all letters lowercase, spacing preserved.
    case lower
    /// The First Letter Of Every Word Uppercase, spacing preserved.
    case title
    /// The first letter of every sentence uppercase, spacing preserved.
    case sentence
    /// `camelCase` identifier.
    case camel
    /// `PascalCase` identifier.
    case pascal
    /// `snake_case` identifier.
    case snake
    /// `kebab-case` identifier.
    case kebab
    /// `CONSTANT_CASE` identifier.
    case constant
}

/// Converts text between letter cases and identifier styles.
///
/// ``TextCase/upper``, ``TextCase/lower``, ``TextCase/title`` and
/// ``TextCase/sentence`` change letters only and keep every space and line
/// break. The identifier styles first split the text into words, then join
/// them; see ``words(in:)`` for the splitting rules.
public enum CaseConversion {
    /// Returns `text` converted to `textCase`.
    public static func convert(_ text: String, to textCase: TextCase) -> String {
        switch textCase {
        case .upper:
            text.uppercased()
        case .lower:
            text.lowercased()
        case .title:
            titleCased(text)
        case .sentence:
            sentenceCased(text)
        case .camel:
            words(in: text).enumerated()
                .map { $0.offset == 0 ? $0.element.lowercased() : capitalized($0.element) }
                .joined()
        case .pascal:
            words(in: text).map(capitalized).joined()
        case .snake:
            words(in: text).map { $0.lowercased() }.joined(separator: "_")
        case .kebab:
            words(in: text).map { $0.lowercased() }.joined(separator: "-")
        case .constant:
            words(in: text).map { $0.uppercased() }.joined(separator: "_")
        }
    }

    /// Splits `text` into words for the identifier styles.
    ///
    /// - Any character that is not a letter or a digit separates words,
    ///   including spaces, punctuation, `_` and `-`. Apostrophes are
    ///   dropped, so "don't" is one word.
    /// - A lowercase letter or digit followed by an uppercase letter starts
    ///   a new word: "userID" splits into "user" and "ID", "md5Hash" into
    ///   "md5" and "Hash".
    /// - In a run of uppercase letters followed by a lowercase letter, the
    ///   last uppercase letter starts a new word: "parseHTTPResponse"
    ///   splits into "parse", "HTTP" and "Response".
    /// - Digits stay attached to the word they follow or precede, so
    ///   "utf8" stays one word; digits separated by spaces form their own
    ///   word ("Version 2 release" is "Version", "2", "release").
    public static func words(in text: String) -> [String] {
        var words: [String] = []
        var current: [Character] = []

        func finishWord() {
            if !current.isEmpty { words.append(String(current)) }
            current = []
        }

        for character in text {
            if character == "'" || character == "\u{2019}" {
                continue
            }
            guard character.isLetter || character.isNumber else {
                finishWord()
                continue
            }
            if let previous = current.last {
                if character.isUppercase && !previous.isUppercase {
                    // Lower-to-upper hump: "userID" -> "user" | "ID".
                    finishWord()
                } else if character.isLowercase && previous.isUppercase
                    && current.count >= 2 && current[current.count - 2].isUppercase
                {
                    // End of an acronym: "HTTPResponse" -> "HTTP" | "Response".
                    current.removeLast()
                    finishWord()
                    current = [previous]
                }
            }
            current.append(character)
        }
        finishWord()
        return words
    }

    /// Uppercases the first character of `word` and lowercases the rest.
    private static func capitalized(_ word: String) -> String {
        guard let first = word.first else { return word }
        return first.uppercased() + word.dropFirst().lowercased()
    }

    /// Uppercases the first letter of every word and lowercases the rest,
    /// leaving all other characters in place.
    private static func titleCased(_ text: String) -> String {
        var result = ""
        var atWordStart = true
        for character in text {
            if character.isLetter || character.isNumber {
                result += atWordStart ? character.uppercased() : character.lowercased()
                atWordStart = false
            } else if character == "'" || character == "\u{2019}" {
                // Keep "don't" as one word.
                result.append(character)
            } else {
                result.append(character)
                atWordStart = true
            }
        }
        return result
    }

    /// Lowercases everything, then uppercases the first letter of the text
    /// and the first letter of each sentence. A sentence starts after `.`,
    /// `!` or `?` followed by whitespace, so "3.14" and "e.g." in the
    /// middle of a word do not start one.
    private static func sentenceCased(_ text: String) -> String {
        var result = ""
        var atSentenceStart = true
        var afterTerminator = false
        for character in text {
            if character.isLetter {
                result += atSentenceStart ? character.uppercased() : character.lowercased()
                atSentenceStart = false
                afterTerminator = false
            } else {
                result.append(character)
                if character == "." || character == "!" || character == "?" {
                    afterTerminator = true
                } else if character.isWhitespace {
                    if afterTerminator { atSentenceStart = true }
                } else if character.isNumber {
                    atSentenceStart = false
                    afterTerminator = false
                }
            }
        }
        return result
    }
}
