import Foundation

/// Whether a tool is available for free or requires a purchase.
public enum ToolTier: String, Sendable, Codable {
    case free
    case paid
}

/// How much work a tool does when invoked from the share sheet.
///
/// - ``light``: The engine is fast enough to run inside the Share Extension
///   process before it is terminated by the system.
/// - ``heavy``: The engine's work must be handed off to the main app
///   because it takes too long or uses too much memory for an extension.
public enum ToolWeight: String, Sendable, Codable {
    case light
    case heavy
}

/// The top-level grouping for tools in the main list.
///
/// Declaration order is the display order in the UI.
public enum ToolCategory: String, Sendable, Codable, CaseIterable {
    case privacy
    case text
    case developer
    case media
    case documents
    case network
}

/// Declares what a tool can accept from the share sheet.
public struct ShareCapability: Sendable {
    /// The item kinds this tool can process via the share sheet.
    public let acceptedKinds: Set<SharedItemKind>

    /// The maximum number of items the tool accepts in one invocation.
    public let maxItems: Int

    /// Whether the tool runs inside the extension or is handed off.
    public let weight: ToolWeight

    public init(
        acceptedKinds: Set<SharedItemKind>,
        maxItems: Int,
        weight: ToolWeight
    ) {
        self.acceptedKinds = acceptedKinds
        self.maxItems = maxItems
        self.weight = weight
    }
}

/// A complete, immutable description of a tool's identity and capabilities.
///
/// ``ToolDescriptor`` carries everything the UI and the registry need to
/// display and filter tools. It does not contain any executable logic —
/// that lives in the ``ToolEngine`` conformance.
public struct ToolDescriptor: Sendable, Identifiable {
    public let id: ToolID
    public let title: LocalizedStringResource
    public let summary: LocalizedStringResource
    public let systemImage: String
    public let category: ToolCategory
    public let tier: ToolTier
    public let hasInAppScreen: Bool
    public let share: ShareCapability?
    public let hasAppIntent: Bool

    public init(
        id: ToolID,
        title: LocalizedStringResource,
        summary: LocalizedStringResource,
        systemImage: String,
        category: ToolCategory,
        tier: ToolTier,
        hasInAppScreen: Bool,
        share: ShareCapability?,
        hasAppIntent: Bool
    ) {
        self.id = id
        self.title = title
        self.summary = summary
        self.systemImage = systemImage
        self.category = category
        self.tier = tier
        self.hasInAppScreen = hasInAppScreen
        self.share = share
        self.hasAppIntent = hasAppIntent
    }
}
