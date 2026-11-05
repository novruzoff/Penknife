import Foundation
import PenknifeCore

/// Errors thrown by ``LinkCleanerEngine``.
public enum LinkCleanerError: Error, Equatable, LocalizedError {
    /// The engine needs exactly one input; this many were passed.
    case wrongInputCount(Int)

    /// The single input was not a URL.
    case unsupportedInput(SharedItemKind)

    public var errorDescription: String? {
        switch self {
        case .wrongInputCount(let count):
            "Link Cleaner needs exactly one link, but received \(count) items."
        case .unsupportedInput(let kind):
            "Link Cleaner only accepts links, but received \(kind.rawValue)."
        }
    }
}

/// The share-sheet and job-handoff entry point for the Link Cleaner tool.
///
/// In-app code should call ``LinkCleaner/clean(_:rules:)`` directly.
public struct LinkCleanerEngine: ToolEngine {
    public static let descriptor = ToolDescriptor(
        id: "linkCleaner",
        title: LocalizedStringResource("Link Cleaner", bundle: .module),
        summary: LocalizedStringResource("Remove tracking parameters from links.", bundle: .module),
        systemImage: "link",
        category: .privacy,
        tier: .free,
        hasInAppScreen: true,
        share: ShareCapability(acceptedKinds: [.url], maxItems: 1, weight: .light),
        hasAppIntent: false
    )

    public init() {}

    /// Cleans exactly one `.url` input and returns the cleaned URL.
    ///
    /// - Throws: ``LinkCleanerError`` for any other number or kind of input.
    public func run(
        _ inputs: [ToolInput],
        options: ToolOptions,
        context: ToolContext
    ) async throws -> ToolOutput {
        guard inputs.count == 1 else {
            throw LinkCleanerError.wrongInputCount(inputs.count)
        }
        guard case .url(let url) = inputs[0] else {
            throw LinkCleanerError.unsupportedInput(inputs[0].kind)
        }
        return .url(LinkCleaner.clean(url).cleaned)
    }
}
