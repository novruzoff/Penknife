import Foundation
import PenknifeCore

/// A minimal fake engine for testing. Accepts URLs only, lightweight.
struct FakeURLEngine: ToolEngine {
    static let descriptor = ToolDescriptor(
        id: "fake.url",
        title: "Fake URL Tool",
        summary: "A test-only tool that accepts URLs.",
        systemImage: "link",
        category: .network,
        tier: .free,
        hasInAppScreen: false,
        share: ShareCapability(
            acceptedKinds: [.url],
            maxItems: 1,
            weight: .light
        ),
        hasAppIntent: false
    )

    func run(
        _ inputs: [ToolInput],
        options: ToolOptions,
        context: ToolContext
    ) async throws -> ToolOutput {
        .text("ok")
    }
}

/// A fake engine that accepts text and images, up to 5 items, heavy.
struct FakeMultiEngine: ToolEngine {
    static let descriptor = ToolDescriptor(
        id: "fake.multi",
        title: "Fake Multi Tool",
        summary: "A test-only tool that accepts text and images.",
        systemImage: "doc",
        category: .text,
        tier: .paid,
        hasInAppScreen: true,
        share: ShareCapability(
            acceptedKinds: [.text, .image],
            maxItems: 5,
            weight: .heavy
        ),
        hasAppIntent: false
    )

    func run(
        _ inputs: [ToolInput],
        options: ToolOptions,
        context: ToolContext
    ) async throws -> ToolOutput {
        .text("ok")
    }
}

/// A fake engine with no share capability (in-app only).
struct FakeInAppOnlyEngine: ToolEngine {
    static let descriptor = ToolDescriptor(
        id: "fake.inapp",
        title: "Fake In-App Tool",
        summary: "A test-only tool with no share capability.",
        systemImage: "gear",
        category: .developer,
        tier: .free,
        hasInAppScreen: true,
        share: nil,
        hasAppIntent: false
    )

    func run(
        _ inputs: [ToolInput],
        options: ToolOptions,
        context: ToolContext
    ) async throws -> ToolOutput {
        .text("ok")
    }
}

/// A second network-category engine to test registration-order stability.
struct FakeNetworkEngine2: ToolEngine {
    static let descriptor = ToolDescriptor(
        id: "fake.network2",
        title: "Fake Network Tool 2",
        summary: "Second network tool for ordering tests.",
        systemImage: "globe",
        category: .network,
        tier: .free,
        hasInAppScreen: false,
        share: ShareCapability(
            acceptedKinds: [.url, .text],
            maxItems: 10,
            weight: .light
        ),
        hasAppIntent: false
    )

    func run(
        _ inputs: [ToolInput],
        options: ToolOptions,
        context: ToolContext
    ) async throws -> ToolOutput {
        .text("ok")
    }
}
