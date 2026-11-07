import Foundation
import Testing
@testable import PenknifeCore

// Messages shares one link as two attachments, each with its own URL. The
// share must still count as one link, or no tool (at most one link) matches.

private func url(_ string: String) -> URL { URL(string: string)! }

@Test func twoIdenticalLinksBecomeOne() {
    let link = url("https://www.example.com/article?id=42")
    #expect(SharedItemClassifier.collapsedURLs([link, link]) == [link])
    // The same link written differently is still the same link.
    #expect(SharedItemClassifier.collapsedURLs([url("HTTPS://WWW.Example.com:443"), url("https://www.example.com/")]).count == 1)
}

@Test func twoDifferentWebLinksKeepTheFirst() {
    let first = url("https://www.example.com/one")
    let second = url("https://www.example.org/two")
    #expect(SharedItemClassifier.collapsedURLs([first, second]) == [first])
}

@Test func aWebLinkWinsOverAnAppLink() {
    let app = url("sms-thread://open?id=7")
    let web = url("https://www.example.com/article")
    #expect(SharedItemClassifier.collapsedURLs([app, web]) == [web])
    #expect(SharedItemClassifier.collapsedURLs([web, app]) == [web])
}

@Test func linksWithoutAWebLinkAreOnlyDeduplicated() {
    let one = url("myapp://item/1")
    let two = url("myapp://item/2")
    #expect(SharedItemClassifier.collapsedURLs([one, one, two]) == [one, two])
    #expect(SharedItemClassifier.collapsedURLs([]) == [])
}

@Test func normalizingKeepsPathQueryAndFragment() {
    #expect(SharedItemClassifier.normalized(url("HTTP://Example.COM:80")) == "http://example.com/")
    #expect(SharedItemClassifier.normalized(url("https://example.com/A?b=C#D")) == "https://example.com/A?b=C#D")
    #expect(SharedItemClassifier.normalized(url("https://example.com/a")) != SharedItemClassifier.normalized(url("https://example.com/b")))
}
