import Foundation

/// Counts of characters, words, lines and paragraphs in a piece of text.
public struct TextStatistics: Sendable, Equatable {
    /// The reading speed used for ``readingTimeMinutes``, in words per
    /// minute. 200 is a common, slightly conservative estimate for adults
    /// reading on screen.
    public static let wordsPerMinute = 200

    /// The number of characters as a person sees them (grapheme clusters).
    /// An emoji sequence or a letter with combining marks counts as one.
    public let characters: Int

    /// The number of characters that are not whitespace or line breaks.
    public let charactersExcludingWhitespace: Int

    /// The number of words found by Foundation's word enumeration.
    /// Punctuation and emoji are not words; contractions such as "it's"
    /// and numbers such as "3.14" count as one word each.
    public let words: Int

    /// The number of lines. An empty string has no lines, and a trailing
    /// line break does not start a new line.
    public let lines: Int

    /// The number of paragraphs: runs of lines containing non-whitespace
    /// text, separated by one or more blank lines.
    public let paragraphs: Int

    /// The estimated reading time in whole minutes at ``wordsPerMinute``,
    /// rounded up. Zero only when there are no words.
    public let readingTimeMinutes: Int

    /// Creates statistics from precomputed counts.
    public init(
        characters: Int,
        charactersExcludingWhitespace: Int,
        words: Int,
        lines: Int,
        paragraphs: Int,
        readingTimeMinutes: Int
    ) {
        self.characters = characters
        self.charactersExcludingWhitespace = charactersExcludingWhitespace
        self.words = words
        self.lines = lines
        self.paragraphs = paragraphs
        self.readingTimeMinutes = readingTimeMinutes
    }

    /// Computes statistics for `text`.
    public static func analyze(_ text: String) -> TextStatistics {
        var words = 0
        text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: [.byWords, .substringNotRequired]) { _, _, _, _ in
            words += 1
        }

        let newlineCount = text.count(where: \.isNewline)
        let lines: Int
        if text.isEmpty {
            lines = 0
        } else {
            lines = newlineCount + 1 - (text.last?.isNewline == true ? 1 : 0)
        }

        var paragraphs = 0
        var inParagraph = false
        for line in text.split(separator: /\R/, omittingEmptySubsequences: false) {
            let isBlank = line.allSatisfy(\.isWhitespace)
            if !isBlank && !inParagraph { paragraphs += 1 }
            inParagraph = !isBlank
        }

        let minutes = (words + wordsPerMinute - 1) / wordsPerMinute

        return TextStatistics(
            characters: text.count,
            charactersExcludingWhitespace: text.count(where: { !$0.isWhitespace }),
            words: words,
            lines: lines,
            paragraphs: paragraphs,
            readingTimeMinutes: minutes
        )
    }
}
