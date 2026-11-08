import Foundation
import Testing
import UniformTypeIdentifiers
@testable import PenknifeCore

// A shared link is loaded as a URL object, then as its public.url item in
// any of the forms apps use, then from its plain text. Failures are
// described without the shared content.

private let link = URL(string: "https://www.example.com/article?id=42")!

/// A provider that offers `data` for each type identifier, in order.
private func provider(_ representations: [(String, Data)]) -> NSItemProvider {
    let provider = NSItemProvider()
    for (identifier, data) in representations {
        provider.registerDataRepresentation(forTypeIdentifier: identifier, visibility: .all) { completion in
            completion(data, nil)
            return nil
        }
    }
    return provider
}

private func utf8(_ string: String) -> Data { Data(string.utf8) }

@Test func aURLObjectIsLoaded() async {
    let outcome = await SharedLinkLoader.load(from: NSItemProvider(object: link as NSURL))
    #expect(outcome.url == link)
}

@Test func theMessagesShapeIsLoaded() async {
    // One attachment: link metadata, the URL as data, and the URL as text.
    let messages = provider([
        ("com.apple.linkpresentation.metadata", Data([0x62, 0x70, 0x6C, 0x69, 0x73, 0x74])),
        ("public.url", link.dataRepresentation),
        ("public.utf8-plain-text", utf8(link.absoluteString)),
    ])
    let outcome = await SharedLinkLoader.load(from: messages)
    #expect(outcome.url == link)
}

@Test func publicURLItemsAreAcceptedInEveryForm() async {
    // As a URL.
    #expect(await SharedLinkLoader.load(from: NSItemProvider(item: link as NSURL, typeIdentifier: UTType.url.identifier)).url == link)
    // As a string.
    #expect(await SharedLinkLoader.load(from: NSItemProvider(item: link.absoluteString as NSString, typeIdentifier: UTType.url.identifier)).url == link)
    // As the URL's bytes.
    #expect(await SharedLinkLoader.load(from: provider([("public.url", link.dataRepresentation)])).url == link)
    // As a UTF-8 string with a trailing line break.
    #expect(await SharedLinkLoader.load(from: provider([("public.url", utf8(link.absoluteString + "\n"))])).url == link)
}

@Test func theItemConversionsAcceptEachForm() {
    #expect(SharedLinkLoader.url(fromURLItem: link) == link)
    #expect(SharedLinkLoader.url(fromURLItem: link.absoluteString) == link)
    #expect(SharedLinkLoader.url(fromURLItem: link.dataRepresentation) == link)
    #expect(SharedLinkLoader.url(fromURLItem: utf8("  \(link.absoluteString)\n")) == link)
    // Not a single link, a file, or not a URL form at all.
    #expect(SharedLinkLoader.url(fromURLItem: "read https://example.com") == nil)
    #expect(SharedLinkLoader.url(fromURLItem: URL(filePath: "/tmp/file.txt")) == nil)
    #expect(SharedLinkLoader.url(fromURLItem: 42) == nil)
    #expect(SharedLinkLoader.url(fromURLItem: nil) == nil)
}

@Test func theTextIsTheLastResort() async {
    // The URL item is unusable, so the link comes from the text.
    let shared = provider([
        ("public.url", utf8("not a link")),
        ("public.utf8-plain-text", utf8("Have a look: \(link.absoluteString) — worth it")),
    ])
    let outcome = await SharedLinkLoader.load(from: shared)
    #expect(outcome.url == link)
    #expect(!outcome.problems.isEmpty)
}

@Test func onlyWebLinksAreTakenFromText() {
    #expect(SharedLinkLoader.firstWebLink(in: "mail me@example.com or see http://example.org/a then https://example.net") == URL(string: "http://example.org/a"))
    #expect(SharedLinkLoader.firstWebLink(in: "no links here") == nil)
    #expect(SharedLinkLoader.text(fromItem: NSAttributedString(string: "hi")) == "hi")
    #expect(SharedLinkLoader.text(fromItem: utf8("hi")) == "hi")
}

@Test func failuresNameTypesButNeverTheContent() async {
    let secret = "private words"
    let shared = provider([
        ("public.url", utf8(secret)),
        ("public.utf8-plain-text", utf8(secret)),
    ])
    let outcome = await SharedLinkLoader.load(from: shared)
    #expect(outcome.url == nil)
    #expect(!outcome.problems.isEmpty)
    let logged = outcome.problems.joined(separator: " ")
    #expect(!logged.contains(secret))
    #expect(!logged.contains("private"))
    #expect(logged.contains("public.url"))
    #expect(logged.contains("public.utf8-plain-text"))
}
