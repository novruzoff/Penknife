//
//  SupportAndJobTextTests.swift
//  PenknifeTests
//

import Foundation
import Testing
@testable import Penknife

// Settings' version line and support email say only the version and
// build, the iOS version and the model; a job's size change under 1% is
// "Same size".

@MainActor
@Test func theVersionReadsLikeTheAppStore() {
    #expect(SupportInfo.versionText(info: ["CFBundleShortVersionString": "1.0", "CFBundleVersion": "1"]) == "1.0 (1)")
    #expect(SupportInfo.versionText(info: [:]) == "? (?)")
}

@MainActor
@Test func theSupportEmailHoldsOnlyVersionsAndModel() {
    let body = SupportInfo.mailBody(version: "1.0 (1)", systemVersion: "26.1", model: "iPhone18,1")
    let lines = body.split(separator: "\n", omittingEmptySubsequences: true)
    #expect(lines == ["Penknife 1.0 (1)", "iOS 26.1", "iPhone18,1"])
}

@MainActor
@Test func theMailtoFallbackHasTheSameDraft() throws {
    let url = try #require(SupportInfo.mailtoURL(body: "Penknife 1.0 (1)"))
    let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
    #expect(components.scheme == "mailto")
    #expect(components.path == "support@novruzoff.dev")
    #expect(components.queryItems?.first { $0.name == "subject" }?.value == "Penknife Support")
    #expect(components.queryItems?.first { $0.name == "body" }?.value == "Penknife 1.0 (1)")
}

@MainActor
@Test func theLinksOpenNovruzoffDev() {
    #expect(SupportInfo.privacyPolicyURL.absoluteString == "https://novruzoff.dev/penknife/privacy")
    #expect(SupportInfo.websiteURL.absoluteString == "https://novruzoff.dev/penknife")
}

@MainActor
@Test(arguments: [
    (1_000_000, 1_000_000, "Same size"),
    (1_000_000, 995_000, "Same size"),
    (1_000_000, 1_009_000, "Same size"),
    (1_000_000, 580_000, "42% smaller"),
    (1_000_000, 1_120_000, "12% larger"),
    (0, 10, "Same size"),
])
func aJobsSizeChangeReadsPlainly(original: Int, result: Int, text: String) {
    #expect(JobDetailView.sizeChangeText(from: original, to: result) == text)
}
