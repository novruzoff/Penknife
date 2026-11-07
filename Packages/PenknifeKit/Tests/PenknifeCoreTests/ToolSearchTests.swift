import Foundation
import Testing
@testable import PenknifeCore

// The Tools list's search: every word must appear in a tool's title,
// summary or category title, ignoring case and diacritics.

private func tool(_ id: String, _ title: String, _ summary: String, _ category: ToolCategory) -> ToolDescriptor {
    ToolDescriptor(
        id: ToolID(rawValue: id),
        title: LocalizedStringResource(stringLiteral: title),
        summary: LocalizedStringResource(stringLiteral: summary),
        systemImage: "wrench",
        category: category,
        tier: .free,
        hasInAppScreen: true,
        share: nil,
        hasAppIntent: false
    )
}

private let tools = [
    tool("linkCleaner", "Link Cleaner", "Remove tracking parameters from links.", .privacy),
    tool("photoPrivacy", "Photo Privacy", "Remove location and camera details from photos.", .privacy),
    tool("passwordGenerator", "Password Generator", "Generate strong passwords and passphrases.", .developer),
    tool("networkTools", "Network Tools", "Check connections, DNS and certificates.", .network),
]

private func titles(for query: String) -> [String] {
    ToolSearch.results(in: tools, matching: query, categoryTitle: { "\($0)" }).map { String(localized: $0.title) }
}

@Test func matchesByName() {
    #expect(titles(for: "Link Cleaner") == ["Link Cleaner"])
    #expect(titles(for: "generator") == ["Password Generator"])
}

@Test func matchesByWordsOfTheSummaryAndCategory() {
    #expect(titles(for: "camera") == ["Photo Privacy"])
    // Words may match in different places: "remove" in the summary,
    // "photo" in the title.
    #expect(titles(for: "remove photo") == ["Photo Privacy"])
    #expect(titles(for: "remove") == ["Link Cleaner", "Photo Privacy"])
    // The category's title.
    #expect(titles(for: "network") == ["Network Tools"])
    #expect(titles(for: "privacy") == ["Link Cleaner", "Photo Privacy"])
}

@Test func ignoresCaseAndDiacritics() {
    #expect(titles(for: "PASSWORD") == ["Password Generator"])
    #expect(titles(for: "Pässwörd") == ["Password Generator"])
    #expect(titles(for: "dns") == ["Network Tools"])
}

@Test func noMatchAndBlankQueries() {
    #expect(titles(for: "spreadsheet").isEmpty)
    // Every word must match.
    #expect(titles(for: "photo spreadsheet").isEmpty)
    // Blank or whitespace-only queries match every tool.
    #expect(titles(for: "").count == tools.count)
    #expect(titles(for: "  \n").count == tools.count)
    #expect(ToolSearch.words(in: "  remove   photo ") == ["remove", "photo"])
}
