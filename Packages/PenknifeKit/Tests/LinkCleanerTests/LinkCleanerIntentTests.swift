@testable import PenknifeAppIntents
import AppIntents
import Foundation
import Testing
@testable import LinkCleaner

@Test func theCleanLinkIntentRemovesTracking() async throws {
    let intent = CleanLinkIntent(link: URL(string: "https://example.com/a?id=1&utm_source=mail&fbclid=x")!)
    let result = try await intent.perform()
    #expect(result.value == URL(string: "https://example.com/a?id=1"))
}
