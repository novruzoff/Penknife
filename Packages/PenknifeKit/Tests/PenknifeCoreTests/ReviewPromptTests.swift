import Foundation
import Testing
@testable import PenknifeCore

// When the app may ask for an App Store review.

/// (successful exports since the last request, version last asked in,
/// running version) and whether to ask.
private let cases: [(exports: Int, lastPrompted: String?, current: String, asks: Bool)] = [
    // Never asked: the 3rd export is the first time, not before.
    (0, nil, "1.1", false),
    (2, nil, "1.1", false),
    (3, nil, "1.1", true),
    (7, nil, "1.1", true),
    // Asked in this version already: never again in it.
    (3, "1.1", "1.1", false),
    (50, "1.1", "1.1", false),
    // A new version, but fewer than 3 exports since the last request.
    (2, "1.0", "1.1", false),
    // A new version and at least 3 more exports: ask again.
    (3, "1.0", "1.1", true),
    (10, "1.0", "1.2", true),
]

@Test(arguments: cases)
func theReviewRule(exports: Int, lastPrompted: String?, current: String, asks: Bool) {
    #expect(ReviewPrompt.shouldRequestReview(successfulExports: exports, lastPromptedVersion: lastPrompted, currentVersion: current) == asks)
}

@MainActor
@Test func theCountStartsAgainAfterARequestAndOnlyCountsWhenEnabled() throws {
    // A defaults suite of its own, so the test never touches the real
    // app's values.
    let suiteName = "test.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let prompt = ReviewPrompt(defaults: defaults, currentVersion: "1.1")

    // Off (the share extension, tests): nothing is counted or stored.
    prompt.recordSuccessfulExport()
    #expect(defaults.object(forKey: ReviewPrompt.exportCountKey) == nil)

    prompt.isEnabled = true
    prompt.recordSuccessfulExport()
    prompt.recordSuccessfulExport()
    #expect(!prompt.isDue)
    prompt.recordSuccessfulExport()
    #expect(prompt.isDue)

    // Asked: this version is remembered and the count starts again, so
    // more exports in the same version never make it due.
    prompt.didRequestReview()
    #expect(!prompt.isDue)
    #expect(defaults.integer(forKey: ReviewPrompt.exportCountKey) == 0)
    #expect(defaults.string(forKey: ReviewPrompt.lastPromptedVersionKey) == "1.1")
    for _ in 0..<5 { prompt.recordSuccessfulExport() }
    #expect(!prompt.isDue)
}
