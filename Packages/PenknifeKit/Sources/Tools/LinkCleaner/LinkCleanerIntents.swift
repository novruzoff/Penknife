import AppIntents
import Foundation

/// Removes tracking parameters from a link, as the Link Cleaner screen does.
public struct CleanLinkIntent: AppIntent {
    public static let title: LocalizedStringResource = "Clean Link"
    public static let description = IntentDescription("Removes tracking parameters, such as utm_source and fbclid, from a link.")
    public static let supportedModes: IntentModes = .background

    @Parameter(title: "Link")
    public var link: URL

    public init() {}

    public init(link: URL) {
        self.link = link
    }

    public func perform() async throws -> some IntentResult & ReturnsValue<URL> {
        .result(value: LinkCleaner.clean(link).cleaned)
    }
}

/// Link Cleaner's intents, listed by the app's package.
public struct LinkCleanerIntentsPackage: AppIntentsPackage {}
