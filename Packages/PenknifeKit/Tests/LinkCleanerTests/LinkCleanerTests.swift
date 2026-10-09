import Foundation
import Testing
import PenknifeCore
import PenknifeTools
@testable import LinkCleaner

/// Cleans a URL string with the default rules and returns the cleaned string.
private func cleaned(_ string: String) throws -> String {
    let url = try #require(URL(string: string))
    return LinkCleaner.clean(url).cleaned.absoluteString
}

// MARK: - Prefixes

@Test func utmParametersRemovedOthersKeptInOrder() throws {
    let url = try #require(URL(string:
        "https://example.com/a?z=1&utm_source=news&b=2&utm_medium=email&a=3&utm_campaign=fall"
    ))
    let result = LinkCleaner.clean(url)
    #expect(result.cleaned.absoluteString == "https://example.com/a?z=1&b=2&a=3")
    #expect(result.removedParameters == ["utm_source", "utm_medium", "utm_campaign"])
    #expect(result.didChange)
}

// MARK: - Everywhere

@Test(arguments: [
    "fbclid", "gclid", "dclid", "gbraid", "wbraid", "msclkid", "yclid",
    "twclid", "ttclid", "li_fat_id", "mc_cid", "mc_eid", "igshid", "igsh",
    "_hsenc", "_hsmi", "mkt_tok", "srsltid",
])
func everywhereParameterRemoved(name: String) throws {
    let url = try #require(URL(string: "https://example.com/p?id=7&\(name)=abc123"))
    let result = LinkCleaner.clean(url)
    #expect(result.cleaned.absoluteString == "https://example.com/p?id=7")
    #expect(result.removedParameters == [name])
}

// MARK: - Host-scoped

@Test(arguments: [
    ("https://youtube.com/watch?v=abc&si=XYZ", "https://youtube.com/watch?v=abc"),
    ("https://www.youtube.com/watch?v=abc&si=XYZ", "https://www.youtube.com/watch?v=abc"),
    ("https://m.youtube.com/watch?v=abc&si=XYZ", "https://m.youtube.com/watch?v=abc"),
    ("https://youtu.be/abc?si=XYZ", "https://youtu.be/abc"),
    ("https://open.spotify.com/track/1?si=XYZ", "https://open.spotify.com/track/1"),
    ("https://x.com/user/status/1?s=20&t=abc", "https://x.com/user/status/1"),
    ("https://twitter.com/user/status/1?ref_src=twsrc", "https://twitter.com/user/status/1"),
    ("https://mobile.twitter.com/user?s=09", "https://mobile.twitter.com/user"),
])
func hostScopedParameterRemoved(input: String, expected: String) throws {
    #expect(try cleaned(input) == expected)
}

@Test(arguments: [
    "https://example.com/watch?si=XYZ",
    "https://example.com/search?s=shoes&t=120",
    "https://notyoutube.com/watch?si=XYZ",
    "https://youtube.com.example.org/watch?si=XYZ",
])
func hostScopedParameterKeptOnOtherHosts(input: String) throws {
    #expect(try cleaned(input) == input)
}

// MARK: - Case-insensitivity

@Test(arguments: [
    ("https://example.com/?UTM_Source=a&id=1", "https://example.com/?id=1"),
    ("https://example.com/?FBCLID=a&id=1", "https://example.com/?id=1"),
    ("https://WWW.YouTube.com/watch?v=1&SI=a", "https://WWW.YouTube.com/watch?v=1"),
])
func namesAndHostsMatchCaseInsensitively(input: String, expected: String) throws {
    #expect(try cleaned(input) == expected)
}

// MARK: - Preservation

@Test func fragmentPreserved() throws {
    #expect(try cleaned("https://example.com/doc?utm_source=x&page=2#section-3")
        == "https://example.com/doc?page=2#section-3")
}

@Test func percentEncodingOfKeptValuesPreserved() throws {
    #expect(try cleaned("https://example.com/s?q=caf%C3%A9%20au%20lait&utm_source=x&path=a%2Fb&plus=a+b")
        == "https://example.com/s?q=caf%C3%A9%20au%20lait&path=a%2Fb&plus=a+b")
}

@Test func schemeHostAndPathPreserved() throws {
    let url = try #require(URL(string: "http://sub.example.com:8080/a/b%20c/?gclid=1&k=v"))
    let result = LinkCleaner.clean(url)
    #expect(result.cleaned.scheme == "http")
    #expect(result.cleaned.host() == "sub.example.com")
    #expect(result.cleaned.port == 8080)
    #expect(result.cleaned.absoluteString == "http://sub.example.com:8080/a/b%20c/?k=v")
}

@Test(arguments: [
    ("https://example.com/a?utm_source=x", "https://example.com/a"),
    ("https://example.com/a?utm_source=x&fbclid=y#top", "https://example.com/a#top"),
    ("https://example.com/?gclid=1", "https://example.com/"),
])
func allParametersRemovedLeavesNoQuestionMark(input: String, expected: String) throws {
    let result = try cleaned(input)
    #expect(result == expected)
    #expect(!result.contains("?"))
}

// MARK: - Unsupported schemes

@Test(arguments: [
    "mailto:someone@example.com?subject=Hi&utm_source=x",
    "file:///tmp/report.pdf?utm_source=x",
    "ftp://example.com/file?utm_source=x",
])
func nonWebURLsUnchanged(input: String) throws {
    let url = try #require(URL(string: input))
    let result = LinkCleaner.clean(url)
    #expect(result.cleaned == url)
    #expect(result.removedParameters.isEmpty)
    #expect(!result.didChange)
}

// MARK: - Idempotence

@Test(arguments: [
    "https://example.com/a?id=1&utm_source=x&fbclid=y#frag",
    "https://www.youtube.com/watch?v=abc&si=XYZ&t=42",
    "https://example.com/plain",
    "https://example.com/a?keep=1",
])
func cleaningIsIdempotent(input: String) throws {
    let url = try #require(URL(string: input))
    let once = LinkCleaner.clean(url)
    let twice = LinkCleaner.clean(once.cleaned)
    #expect(twice.cleaned == once.cleaned)
    #expect(!twice.didChange)
}

@Test func alreadyCleanURLReturnedUnchanged() throws {
    let url = try #require(URL(string: "https://example.com/a?b=1&c=2#d"))
    let result = LinkCleaner.clean(url)
    #expect(result == LinkCleaningResult(original: url, cleaned: url, removedParameters: []))
}

// MARK: - Repeated names

@Test func repeatedParameterNamesHandled() throws {
    let url = try #require(URL(string:
        "https://example.com/?tag=a&utm_source=x&tag=b&utm_source=y&fbclid=1&tag=c"
    ))
    let result = LinkCleaner.clean(url)
    #expect(result.cleaned.absoluteString == "https://example.com/?tag=a&tag=b&tag=c")
    #expect(result.removedParameters == ["utm_source", "fbclid"])
}

// MARK: - Engine

private let context = ToolContext(host: .app, workDirectory: FileManager.default.temporaryDirectory)

@Test func engineCleansSingleURL() async throws {
    let url = try #require(URL(string: "https://example.com/a?id=1&utm_source=x"))
    let output = try await LinkCleanerEngine().run([.url(url)], options: .empty, context: context)
    guard case .url(let result) = output else {
        Issue.record("Expected a .url output, got \(output)")
        return
    }
    #expect(result.absoluteString == "https://example.com/a?id=1")
}

@Test func engineThrowsOnZeroInputs() async {
    await #expect(throws: LinkCleanerError.wrongInputCount(0)) {
        try await LinkCleanerEngine().run([], options: .empty, context: context)
    }
}

@Test func engineThrowsOnTwoInputs() async throws {
    let url = try #require(URL(string: "https://example.com"))
    await #expect(throws: LinkCleanerError.wrongInputCount(2)) {
        try await LinkCleanerEngine().run([.url(url), .url(url)], options: .empty, context: context)
    }
}

@Test func engineThrowsOnTextInput() async {
    await #expect(throws: LinkCleanerError.unsupportedInput(.text)) {
        try await LinkCleanerEngine().run([.text("https://example.com")], options: .empty, context: context)
    }
}

// MARK: - Catalog

@Test func toolCatalogBuildsRegistryContainingLinkCleaner() throws {
    let registry = try ToolRegistry(ToolCatalog.engines)
    #expect(registry.descriptor(for: "linkCleaner") != nil)
    #expect(registry.descriptor(for: LinkCleanerEngine.descriptor.id)?.category == .privacy)
}
