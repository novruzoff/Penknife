import Foundation
import Testing
@testable import PenknifeCore

struct InputKindCase: CustomTestStringConvertible, Sendable {
    let input: ToolInput
    let expected: SharedItemKind
    let testDescription: String

    static let all: [InputKindCase] = [
        InputKindCase(input: .url(URL(string: "https://example.com")!), expected: .url, testDescription: "url"),
        InputKindCase(input: .text("hello"), expected: .text, testDescription: "text"),
        InputKindCase(input: .imageFile(URL(filePath: "/tmp/a.png")), expected: .image, testDescription: "image"),
        InputKindCase(input: .pdfFile(URL(filePath: "/tmp/a.pdf")), expected: .pdf, testDescription: "pdf"),
        InputKindCase(input: .movieFile(URL(filePath: "/tmp/a.mov")), expected: .movie, testDescription: "movie"),
    ]
}

@Test(arguments: InputKindCase.all)
func toolInputKindMapsCorrectly(_ testCase: InputKindCase) {
    #expect(testCase.input.kind == testCase.expected)
}
