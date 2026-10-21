import Testing
import UniformTypeIdentifiers
@testable import PenknifeCore

struct ClassifierCase: CustomTestStringConvertible, Sendable {
    let identifiers: [String]
    let expected: SharedItemKind?
    let testDescription: String

    static let singleKinds: [ClassifierCase] = [
        ClassifierCase(identifiers: [UTType.mpeg4Movie.identifier], expected: .movie, testDescription: "movie"),
        ClassifierCase(identifiers: [UTType.quickTimeMovie.identifier], expected: .movie, testDescription: "quicktime movie"),
        ClassifierCase(identifiers: [UTType.pdf.identifier], expected: .pdf, testDescription: "pdf"),
        ClassifierCase(identifiers: [UTType.png.identifier], expected: .image, testDescription: "png image"),
        ClassifierCase(identifiers: [UTType.jpeg.identifier], expected: .image, testDescription: "jpeg image"),
        ClassifierCase(identifiers: [UTType.url.identifier], expected: .url, testDescription: "web url"),
        ClassifierCase(identifiers: [UTType.plainText.identifier], expected: .text, testDescription: "plain text"),
        ClassifierCase(identifiers: [UTType.utf8PlainText.identifier], expected: .text, testDescription: "utf8 plain text"),
    ]

    static let fileURLs: [ClassifierCase] = [
        ClassifierCase(identifiers: [UTType.fileURL.identifier], expected: nil, testDescription: "file url alone"),
        ClassifierCase(
            identifiers: [UTType.fileURL.identifier, UTType.plainText.identifier],
            expected: .text,
            testDescription: "file url with text"
        ),
        ClassifierCase(
            identifiers: [UTType.fileURL.identifier, UTType.pdf.identifier],
            expected: .pdf,
            testDescription: "file url with pdf"
        ),
    ]

    static let precedence: [ClassifierCase] = [
        ClassifierCase(
            identifiers: [UTType.plainText.identifier, UTType.url.identifier],
            expected: .url,
            testDescription: "url over text"
        ),
        ClassifierCase(
            identifiers: [UTType.url.identifier, UTType.png.identifier],
            expected: .image,
            testDescription: "image over url"
        ),
        ClassifierCase(
            identifiers: [UTType.png.identifier, UTType.pdf.identifier],
            expected: .pdf,
            testDescription: "pdf over image"
        ),
        ClassifierCase(
            identifiers: [UTType.pdf.identifier, UTType.mpeg4Movie.identifier],
            expected: .movie,
            testDescription: "movie over pdf"
        ),
        ClassifierCase(
            identifiers: [
                UTType.plainText.identifier, UTType.url.identifier, UTType.jpeg.identifier,
                UTType.pdf.identifier, UTType.mpeg4Movie.identifier,
            ],
            expected: .movie,
            testDescription: "movie over everything"
        ),
    ]

    static let unknown: [ClassifierCase] = [
        ClassifierCase(identifiers: [], expected: nil, testDescription: "no identifiers"),
        ClassifierCase(identifiers: ["com.example.unknown-type"], expected: nil, testDescription: "unknown identifier"),
        ClassifierCase(identifiers: [UTType.json.identifier], expected: nil, testDescription: "json"),
        ClassifierCase(identifiers: [UTType.zip.identifier], expected: nil, testDescription: "zip archive"),
        ClassifierCase(identifiers: [""], expected: nil, testDescription: "empty identifier"),
    ]
}

@Test(arguments: ClassifierCase.singleKinds)
func classifierRecognizesEachKind(_ testCase: ClassifierCase) {
    #expect(SharedItemClassifier.kind(forTypeIdentifiers: testCase.identifiers) == testCase.expected)
}

@Test(arguments: ClassifierCase.fileURLs)
func classifierDoesNotTreatFileURLsAsLinks(_ testCase: ClassifierCase) {
    #expect(SharedItemClassifier.kind(forTypeIdentifiers: testCase.identifiers) == testCase.expected)
}

@Test(arguments: ClassifierCase.precedence)
func classifierPrefersMostSpecificKind(_ testCase: ClassifierCase) {
    #expect(SharedItemClassifier.kind(forTypeIdentifiers: testCase.identifiers) == testCase.expected)
}

@Test(arguments: ClassifierCase.unknown)
func classifierReturnsNilForUnknownTypes(_ testCase: ClassifierCase) {
    #expect(SharedItemClassifier.kind(forTypeIdentifiers: testCase.identifiers) == nil)
}
