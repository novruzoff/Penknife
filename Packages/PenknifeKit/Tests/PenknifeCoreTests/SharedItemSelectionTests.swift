import Foundation
import Testing
@testable import PenknifeCore

struct SelectionCase: CustomTestStringConvertible, Sendable {
    let kinds: [SharedItemKind?]
    let expected: SharedItemSelection?
    let testDescription: String

    static let all: [SelectionCase] = [
        SelectionCase(kinds: [.url], expected: SharedItemSelection(kind: .url, indices: [0]), testDescription: "url only"),
        SelectionCase(kinds: [.text], expected: SharedItemSelection(kind: .text, indices: [0]), testDescription: "text only"),
        SelectionCase(
            kinds: [.text, .url],
            expected: SharedItemSelection(kind: .url, indices: [1]),
            testDescription: "url plus text uses url"
        ),
        SelectionCase(
            kinds: [.url, .text, .url],
            expected: SharedItemSelection(kind: .url, indices: [0, 2]),
            testDescription: "several urls plus text"
        ),
        SelectionCase(
            kinds: [nil, .text],
            expected: SharedItemSelection(kind: .text, indices: [1]),
            testDescription: "unknown attachment ignored"
        ),
        SelectionCase(kinds: [.image], expected: SharedItemSelection(kind: .image, indices: [0]), testDescription: "image only"),
        SelectionCase(
            kinds: [.image, .image, .image],
            expected: SharedItemSelection(kind: .image, indices: [0, 1, 2]),
            testDescription: "several images"
        ),
        SelectionCase(
            kinds: [.text, .image],
            expected: SharedItemSelection(kind: .image, indices: [1]),
            testDescription: "image plus text uses images"
        ),
        SelectionCase(
            kinds: [.image, .url],
            expected: SharedItemSelection(kind: .url, indices: [1]),
            testDescription: "url plus image uses url"
        ),
        SelectionCase(
            kinds: [.image, .pdf, nil, .image],
            expected: SharedItemSelection(kind: .image, indices: [0, 3]),
            testDescription: "images plus pdf and unknown use images"
        ),
        SelectionCase(
            kinds: [.url, .pdf],
            expected: SharedItemSelection(kind: .url, indices: [0]),
            testDescription: "url plus pdf uses url"
        ),
        SelectionCase(
            kinds: [.text, .movie],
            expected: SharedItemSelection(kind: .text, indices: [0]),
            testDescription: "text plus movie uses text"
        ),
        SelectionCase(kinds: [.movie], expected: SharedItemSelection(kind: .movie, indices: [0]), testDescription: "movie only"),
        SelectionCase(kinds: [.pdf, .pdf], expected: SharedItemSelection(kind: .pdf, indices: [0, 1]), testDescription: "pdfs only"),
        SelectionCase(
            kinds: [.movie, .pdf, nil, .pdf],
            expected: SharedItemSelection(kind: .pdf, indices: [1, 3]),
            testDescription: "pdfs win over a movie"
        ),
        SelectionCase(
            kinds: [.pdf, .text],
            expected: SharedItemSelection(kind: .text, indices: [1]),
            testDescription: "text plus pdf uses text, as before"
        ),
        SelectionCase(kinds: [nil], expected: nil, testDescription: "only unknown"),
        SelectionCase(kinds: [], expected: nil, testDescription: "empty"),
    ]
}

@Test(arguments: SelectionCase.all)
func selectionPrefersURLsThenImagesThenTextThenPDFsThenMovies(_ testCase: SelectionCase) {
    #expect(SharedItemClassifier.selection(forAttachmentKinds: testCase.kinds) == testCase.expected)
}

@Test(arguments: [
    ("https://example.com/a?b=1", "https://example.com/a?b=1"),
    ("  http://example.com\n", "http://example.com"),
    ("HTTPS://EXAMPLE.COM/Path", "HTTPS://EXAMPLE.COM/Path"),
])
func sharedTextThatIsOneLinkBecomesURL(text: String, expected: String) {
    guard case .url(let url) = SharedItemClassifier.input(forSharedText: text) else {
        Issue.record("Expected a URL input")
        return
    }
    #expect(url.absoluteString == expected)
}

@Test(arguments: [
    "hello world",
    "see https://example.com",
    "https://a.example https://b.example",
    "ftp://example.com/file",
    "mailto:someone@example.com",
    "https://",
    "example.com",
    "",
])
func otherSharedTextStaysText(_ text: String) {
    guard case .text(let result) = SharedItemClassifier.input(forSharedText: text) else {
        Issue.record("Expected a text input")
        return
    }
    #expect(result == text)
}
