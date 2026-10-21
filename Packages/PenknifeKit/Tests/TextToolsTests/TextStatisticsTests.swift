import Testing
@testable import TextTools

@Test func statisticsOfEmptyStringAreZero() {
    #expect(TextStatistics.analyze("") == TextStatistics(
        characters: 0,
        charactersExcludingWhitespace: 0,
        words: 0,
        lines: 0,
        paragraphs: 0,
        readingTimeMinutes: 0
    ))
}

@Test func emojiAndCombiningCharactersCountAsOneCharacterEach() {
    // Family emoji (ZWJ sequence), a space, and "e" plus a combining acute.
    let stats = TextStatistics.analyze("\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467} e\u{301}")
    #expect(stats.characters == 3)
    #expect(stats.charactersExcludingWhitespace == 2)
}

struct WordCase: CustomTestStringConvertible, Sendable {
    let text: String
    let words: Int
    var testDescription: String { text.debugDescription }

    static let all: [WordCase] = [
        WordCase(text: "hello world", words: 2),
        WordCase(text: "Hello, world! It's 3.14 o'clock.", words: 5),
        WordCase(text: "  spaced   out  ", words: 2),
        WordCase(text: "I \u{1F44B} love \u{1F355} pizza", words: 3),
        WordCase(text: "...!?", words: 0),
        WordCase(text: "caf\u{E9} na\u{EF}ve", words: 2),
    ]
}

@Test(arguments: WordCase.all)
func wordsIgnorePunctuationAndEmoji(_ testCase: WordCase) {
    #expect(TextStatistics.analyze(testCase.text).words == testCase.words)
}

struct LineCase: CustomTestStringConvertible, Sendable {
    let text: String
    let lines: Int
    var testDescription: String { text.debugDescription }

    static let all: [LineCase] = [
        LineCase(text: "one", lines: 1),
        LineCase(text: "one\n", lines: 1),
        LineCase(text: "one\ntwo", lines: 2),
        LineCase(text: "one\ntwo\n", lines: 2),
        LineCase(text: "one\n\nthree", lines: 3),
        LineCase(text: "one\r\ntwo", lines: 2),
        LineCase(text: "\n", lines: 1),
    ]
}

@Test(arguments: LineCase.all)
func linesIgnoreTrailingNewline(_ testCase: LineCase) {
    #expect(TextStatistics.analyze(testCase.text).lines == testCase.lines)
}

@Test func paragraphsAreSeparatedByBlankLines() {
    let text = "one\ntwo\n\nthree\n\n\n  \nfour\n"
    #expect(TextStatistics.analyze(text).paragraphs == 3)
    #expect(TextStatistics.analyze("single line").paragraphs == 1)
    #expect(TextStatistics.analyze("\n\n").paragraphs == 0)
}

@Test(arguments: [(0, 0), (1, 1), (200, 1), (201, 2), (1000, 5)])
func readingTimeRoundsUpAtTwoHundredWordsPerMinute(words: Int, minutes: Int) {
    let text = Array(repeating: "word", count: words).joined(separator: " ")
    #expect(TextStatistics.analyze(text).readingTimeMinutes == minutes)
}
