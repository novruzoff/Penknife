import Foundation
import Testing

// The share extension's activation rule (ShareExtension/Info.plist),
// evaluated the way the system does: against the shared extension items'
// attachments and their registered type identifiers. It must accept up to
// 4 web links (one link often arrives as several attachments, which the
// share session collapses), text, up to 10 images, up to 20 PDFs and 1
// movie, and never everything.

/// The predicate string from the extension's Info.plist in this repository.
private func activationRule() throws -> NSPredicate {
    // Tests/PenknifeCoreTests/<file> is five folders below the repository.
    let plist = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "ShareExtension/Info.plist")
    let data = try Data(contentsOf: plist)
    let root = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    let attributes = try #require((root["NSExtension"] as? [String: Any])?["NSExtensionAttributes"] as? [String: Any])
    let rule = try #require(attributes["NSExtensionActivationRule"] as? String, "The rule must be a predicate string")
    #expect(!rule.contains("TRUEPREDICATE"))
    return NSPredicate(format: rule)
}

/// One extension item whose attachments register these types.
private func share(_ attachments: [[String]]) -> [String: Any] {
    ["extensionItems": [["attachments": attachments.map { ["registeredTypeIdentifiers": $0] }]]]
}

private let webURL = ["public.url"]
private let safariPage = ["public.url", "public.plain-text"]
/// One link shared from Messages, as logged on a device.
private let messagesLink = ["com.apple.linkpresentation.metadata", "public.url", "public.utf8-plain-text"]
private let text = ["public.plain-text"]
private let richText = ["public.rtf"]
private let jpeg = ["public.jpeg"]
private let heic = ["public.heic"]
private let pdf = ["com.adobe.pdf"]
private let filePDF = ["com.adobe.pdf", "public.file-url"]
private let movie = ["com.apple.quicktime-movie"]
private let contact = ["public.vcard"]
private let fileURL = ["public.file-url"]

private func repeated(_ types: [String], _ count: Int) -> [[String]] {
    Array(repeating: types, count: count)
}

@Test(arguments: [
    ("one link", [webURL], true),
    ("a Safari page", [safariPage], true),
    ("a link from Messages", [messagesLink], true),
    ("two links in one item", [webURL, webURL], true),
    ("four links", repeated(webURL, 4), true),
    ("five links", repeated(webURL, 5), false),
    ("text only", [text], true),
    ("rich text only, which Penknife cannot read", [richText], false),
    ("rich text with a plain-text copy", [richText + text], true),
    ("several text attachments", repeated(text, 5), true),
    ("one photo", [jpeg], true),
    ("10 photos", repeated(heic, 10), true),
    ("11 photos", repeated(jpeg, 11), false),
    ("photos with a caption", repeated(jpeg, 3) + [text], true),
    ("one PDF", [pdf], true),
    ("a PDF from Files", [filePDF], true),
    ("20 PDFs", repeated(pdf, 20), true),
    ("21 PDFs", repeated(pdf, 21), false),
    ("one movie", [movie], true),
    ("two movies", [movie, movie], false),
    ("a contact card", [contact], false),
    ("only a file URL", [fileURL], false),
    ("nothing", [], false),
] as [(String, [[String]], Bool)])
func theActivationRuleAcceptsWhatPenknifeHandles(name: String, attachments: [[String]], accepted: Bool) throws {
    #expect(try activationRule().evaluate(with: share(attachments)) == accepted, "\(name)")
}

@Test func everyItemMustBeWithinTheLimits() throws {
    let twoItems: [String: Any] = ["extensionItems": [
        ["attachments": [["registeredTypeIdentifiers": jpeg]]],
        ["attachments": repeated(movie, 2).map { ["registeredTypeIdentifiers": $0] }],
    ]]
    #expect(try activationRule().evaluate(with: twoItems) == false)
}
