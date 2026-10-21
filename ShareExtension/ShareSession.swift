//
//  ShareSession.swift
//  ShareExtension
//

import Foundation
import Observation
import UniformTypeIdentifiers
import PenknifeCore

/// Loads the items shared into the extension and works out which tools
/// can handle them.
@MainActor
@Observable
final class ShareSession {
    enum State {
        /// The shared items are still being read.
        case loading
        /// The items were loaded and at least one tool can handle them.
        case ready(inputs: [ToolInput], tools: [ToolDescriptor])
        /// No tool can handle the shared items yet.
        case unsupported
        /// Reading the shared items failed.
        case failed(message: String)
    }

    private(set) var state: State

    private let registry: ToolRegistry?

    /// Creates a session. Pass a `state` other than `.loading` to show a
    /// fixed state, e.g. in previews or when the registry cannot be built.
    init(registry: ToolRegistry? = nil, state: State = .loading) {
        self.registry = registry
        self.state = state
    }

    /// Reads the attachments of the context's input items, converts them
    /// to tool inputs, and updates ``state``.
    func load(from extensionContext: NSExtensionContext?) async {
        guard case .loading = state else { return }
        guard let registry else {
            state = .failed(message: String(localized: "Penknife's tools could not be loaded."))
            return
        }

        let providers = (extensionContext?.inputItems ?? [])
            .compactMap { $0 as? NSExtensionItem }
            .flatMap { $0.attachments ?? [] }

        do {
            guard let inputs = try await Self.inputs(from: providers) else {
                state = .unsupported
                return
            }
            let tools = registry.tools(
                forShared: Set(inputs.map(\.kind)),
                itemCount: inputs.count
            )
            state = tools.isEmpty ? .unsupported : .ready(inputs: inputs, tools: tools)
        } catch {
            state = .failed(message: error.localizedDescription)
        }
    }

    /// Converts the selected providers to tool inputs, or returns `nil`
    /// when the share holds nothing the extension can load yet.
    ///
    /// Web links win over text (see
    /// ``SharedItemClassifier/selection(forAttachmentKinds:)``), and text
    /// that is exactly one link becomes a link input.
    private static func inputs(from providers: [NSItemProvider]) async throws -> [ToolInput]? {
        let kinds = providers.map {
            SharedItemClassifier.kind(forTypeIdentifiers: $0.registeredTypeIdentifiers)
        }
        guard let selection = SharedItemClassifier.selection(forAttachmentKinds: kinds) else {
            return nil
        }

        var inputs: [ToolInput] = []
        for index in selection.indices {
            let provider = providers[index]
            switch selection.kind {
            case .url:
                guard let url = try await loadWebURL(from: provider) else { return nil }
                inputs.append(.url(url))
            case .text:
                guard let text = try await loadPlainText(from: provider) else { return nil }
                inputs.append(SharedItemClassifier.input(forSharedText: text))
            case .image, .pdf, .movie:
                return nil
            }
        }
        return inputs
    }

    /// Loads the provider's web URL representation as a `URL`.
    private static func loadWebURL(from provider: NSItemProvider) async throws -> URL? {
        let identifier = provider.registeredTypeIdentifiers.first { identifier in
            UTType(identifier).map(SharedItemClassifier.isWebURL) ?? false
        }
        guard let identifier else { return nil }
        let item = try await provider.loadItem(forTypeIdentifier: identifier)
        return item as? URL
    }

    /// Loads the provider's plain-text representation, which apps deliver
    /// as a `String`, an attributed string or UTF-8 `Data`.
    private static func loadPlainText(from provider: NSItemProvider) async throws -> String? {
        let identifier = provider.registeredTypeIdentifiers.first { identifier in
            UTType(identifier)?.conforms(to: .plainText) ?? false
        }
        guard let identifier else { return nil }
        let item = try await provider.loadItem(forTypeIdentifier: identifier)
        switch item {
        case let string as String:
            return string
        case let attributed as NSAttributedString:
            return attributed.string
        case let data as Data:
            return String(validating: data, as: UTF8.self)
        default:
            return nil
        }
    }
}
