//
//  AppDependencies.swift
//  Penknife
//

import SwiftUI
import PenknifeCore
import PenknifeTools
import LinkCleaner

/// The app's shared, long-lived dependencies, built once at launch and
/// handed to the view hierarchy through the SwiftUI environment.
struct AppDependencies {
    /// Every tool the app knows about, in display order.
    let registry: ToolRegistry

    /// Observable access to the settings shared with the Share Extension.
    let settings: ObservableSettings

    /// The heavy jobs handed off from the Share Extension.
    let jobs: JobsModel

    /// Builds the dependencies used by the running app.
    ///
    /// A missing App Group or a duplicate tool ID means the project is
    /// misconfigured, not that the user did something wrong, so both stop
    /// the app immediately with a message naming the cause.
    static func live() -> AppDependencies {
        // Every shipped tool is listed in ToolCatalog.
        let registry: ToolRegistry
        do {
            registry = try ToolRegistry(ToolCatalog.engines)
        } catch ToolRegistryError.duplicateID(let id) {
            fatalError("Two tool engines are registered with the same ID '\(id.rawValue)'.")
        } catch {
            fatalError("Failed to build the tool registry: \(error)")
        }

        // Settings live in the App Group suite so the Share Extension sees them.
        let store: SettingsStore
        do {
            store = try SettingsStore.appGroup()
        } catch {
            fatalError(
                "App Group '\(AppGroup.identifier)' is unavailable (\(error)). "
                    + "Check the App Groups entitlement on the Penknife target."
            )
        }

        return AppDependencies(
            registry: registry,
            settings: ObservableSettings(store: store),
            jobs: JobsModel.live(registry: registry)
        )
    }
}

extension ToolRegistry {
    /// A registry with no tools, used as the environment default.
    ///
    /// An empty engine list cannot contain duplicates, so the throwing
    /// initializer never fails here.
    nonisolated static let empty: ToolRegistry = {
        do {
            return try ToolRegistry([])
        } catch {
            fatalError("An empty tool registry failed to build: \(error)")
        }
    }()
}

extension EnvironmentValues {
    /// The tool registry views read to list, search and open tools.
    @Entry var toolRegistry: ToolRegistry = .empty
}

extension View {
    /// Injects the app's shared dependencies into this view hierarchy.
    func appDependencies(_ dependencies: AppDependencies) -> some View {
        self
            .environment(\.toolRegistry, dependencies.registry)
            .environment(dependencies.settings)
            .environment(dependencies.jobs)
    }
}

#if DEBUG

// MARK: - Preview support

extension AppDependencies {
    /// Dependencies for previews: an empty registry and settings backed by
    /// a dedicated suite, so previews never need the App Group and never
    /// write to the app's own defaults.
    static var preview: AppDependencies {
        guard let defaults = UserDefaults(suiteName: "penknife.previews") else {
            fatalError("The 'penknife.previews' defaults suite could not be created.")
        }
        return AppDependencies(
            registry: .empty,
            settings: ObservableSettings(store: SettingsStore(defaults: defaults)),
            jobs: JobsModel(store: nil, registry: .empty)
        )
    }

    /// Preview dependencies with a few sample tools plus the real Link
    /// Cleaner, so list layouts can be checked with several categories.
    static var previewWithSampleTools: AppDependencies {
        let registry: ToolRegistry
        do {
            registry = try ToolRegistry([
                LinkCleanerEngine(),
                PreviewStripMetadataEngine(),
                PreviewWordCountEngine(),
                PreviewJSONFormatterEngine(),
            ])
        } catch {
            fatalError("Sample preview tools failed to register: \(error)")
        }
        return AppDependencies(registry: registry, settings: preview.settings, jobs: preview.jobs)
    }
}

/// Sample engine shown only in previews; it does no work.
private nonisolated struct PreviewStripMetadataEngine: ToolEngine {
    static let descriptor = ToolDescriptor(
        id: "preview.stripMetadata",
        title: "Strip Metadata",
        summary: "Remove location and camera details from photos.",
        systemImage: "eye.slash",
        category: .privacy,
        tier: .free,
        hasInAppScreen: true,
        share: nil,
        hasAppIntent: false
    )

    func run(_ inputs: [ToolInput], options: ToolOptions, context: ToolContext) async throws -> ToolOutput {
        .text("")
    }
}

/// Sample engine shown only in previews; it does no work.
private nonisolated struct PreviewWordCountEngine: ToolEngine {
    static let descriptor = ToolDescriptor(
        id: "preview.wordCount",
        title: "Word Count",
        summary: "Count words, characters and lines.",
        systemImage: "textformat.123",
        category: .text,
        tier: .free,
        hasInAppScreen: true,
        share: nil,
        hasAppIntent: false
    )

    func run(_ inputs: [ToolInput], options: ToolOptions, context: ToolContext) async throws -> ToolOutput {
        .text("")
    }
}

/// Sample engine shown only in previews; it does no work.
private nonisolated struct PreviewJSONFormatterEngine: ToolEngine {
    static let descriptor = ToolDescriptor(
        id: "preview.jsonFormatter",
        title: "JSON Formatter",
        summary: "Pretty-print and validate JSON.",
        systemImage: "curlybraces",
        category: .developer,
        tier: .free,
        hasInAppScreen: true,
        share: nil,
        hasAppIntent: false
    )

    func run(_ inputs: [ToolInput], options: ToolOptions, context: ToolContext) async throws -> ToolOutput {
        .text("")
    }
}

#endif
