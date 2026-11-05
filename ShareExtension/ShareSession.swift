//
//  ShareSession.swift
//  ShareExtension
//

import Foundation
import ImageIO
import Observation
import UIKit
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

    /// This share's scratch folder, holding copies of shared images.
    /// Created only when images are shared.
    private(set) var workDirectory: WorkDirectory?

    private let registry: ToolRegistry?

    /// How old a leftover work directory must be before it is purged.
    private static let staleWorkDirectoryAge: TimeInterval = 24 * 60 * 60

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

        // Remove scratch folders left by shares that ended without
        // cleaning up, for example when the extension was terminated.
        try? WorkDirectory.purge(
            in: WorkDirectory.temporaryParent(),
            olderThan: .now.addingTimeInterval(-Self.staleWorkDirectoryAge)
        )

        guard let registry else {
            state = .failed(message: String(localized: "Penknife's tools could not be loaded."))
            return
        }

        let providers = (extensionContext?.inputItems ?? [])
            .compactMap { $0 as? NSExtensionItem }
            .flatMap { $0.attachments ?? [] }

        do {
            guard let inputs = try await inputs(from: providers) else {
                state = .unsupported
                return
            }
            let tools = registry.tools(
                forShared: Set(inputs.map(\.kind)),
                itemCount: inputs.count
            )
            state = tools.isEmpty ? .unsupported : .ready(inputs: inputs, tools: tools)
        } catch {
            cleanUp()
            state = .failed(message: error.localizedDescription)
        }
    }

    /// Deletes this share's scratch folder and everything in it. Called
    /// when the share sheet closes with Done or Cancel.
    func cleanUp() {
        try? workDirectory?.remove()
        workDirectory = nil
    }

    /// Converts the selected providers to tool inputs, or returns `nil`
    /// when the share holds nothing the extension can load yet.
    ///
    /// Web links win over images, images over text, then PDFs, then movies
    /// (see ``SharedItemClassifier/selection(forAttachmentKinds:)``). Text
    /// that is exactly one link becomes a link input. Images, PDFs and
    /// movies are copied into this share's work directory one at a time,
    /// so only one is ever being read.
    private func inputs(from providers: [NSItemProvider]) async throws -> [ToolInput]? {
        let kinds = providers.map {
            SharedItemClassifier.kind(forTypeIdentifiers: $0.registeredTypeIdentifiers)
        }
        guard let selection = SharedItemClassifier.selection(forAttachmentKinds: kinds) else {
            return nil
        }

        var inputs: [ToolInput] = []
        for (position, index) in selection.indices.enumerated() {
            let provider = providers[index]
            switch selection.kind {
            case .url:
                guard let url = try await Self.loadWebURL(from: provider) else { return nil }
                inputs.append(.url(url))
            case .text:
                guard let text = try await Self.loadPlainText(from: provider) else { return nil }
                inputs.append(SharedItemClassifier.input(forSharedText: text))
            case .image:
                // Each image gets its own numbered folder, so two images
                // with the same name never collide.
                let folder = try makeWorkDirectory().url.appending(path: "\(position + 1)", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
                guard let file = try await Self.loadImageFile(from: provider, into: folder) else { return nil }
                inputs.append(.imageFile(file))
            case .pdf, .movie:
                // Like images: a numbered folder each, copied as files.
                let folder = try makeWorkDirectory().url.appending(path: "\(position + 1)", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
                guard let file = try await Self.loadDocumentFile(from: provider, kind: selection.kind, into: folder) else { return nil }
                inputs.append(selection.kind == .pdf ? .pdfFile(file) : .movieFile(file))
            }
        }
        return inputs
    }

    // MARK: - Handoff

    /// Hands heavy work to the app: copies `inputs` into a pending job in
    /// the App Group and posts the "Ready to finish in Penknife"
    /// notification, asking for permission only at the first handoff.
    ///
    /// Used for tools whose share weight is ``ToolWeight/heavy``. It does
    /// not change which items were selected or how they were classified.
    func handOff(_ tool: ToolDescriptor, inputs: [ToolInput], options: ToolOptions = .empty) async throws -> JobHandoff.Outcome {
        let sources = try inputs.enumerated().map { position, input in
            try jobSource(for: input, position: position)
        }
        return try await JobHandoff.handOff(
            toolID: tool.id,
            toolTitle: String(localized: tool.title),
            options: options,
            inputs: sources,
            store: try FileJobStore.appGroup(),
            notifier: SystemJobNotifier()
        )
    }

    /// The file a job copies for `input`. Files are used as they are;
    /// text and links are written to a text file first.
    private func jobSource(for input: ToolInput, position: Int) throws -> JobInputSource {
        switch input {
        case .imageFile(let url), .pdfFile(let url), .movieFile(let url):
            return JobInputSource(url: url, kind: input.kind)
        case .text(let text):
            return JobInputSource(url: try writeText(text, position: position), kind: .text)
        case .url(let url):
            return JobInputSource(url: try writeText(url.absoluteString, position: position), kind: .url)
        }
    }

    private func writeText(_ text: String, position: Int) throws -> URL {
        let file = try makeWorkDirectory().url.appending(path: "Shared-\(position + 1).txt")
        try text.write(to: file, atomically: true, encoding: .utf8)
        return file
    }

    /// Returns this share's work directory, creating it on first use.
    private func makeWorkDirectory() throws -> WorkDirectory {
        if let workDirectory { return workDirectory }
        let directory = try WorkDirectory.create(in: WorkDirectory.temporaryParent())
        workDirectory = directory
        return directory
    }

    // MARK: - Images

    /// Writes the provider's image into `folder` as a file and returns it.
    ///
    /// The original file is preferred, so nothing is re-encoded. Apps that
    /// share only image data or an image object get that written to a
    /// file instead.
    private static func loadImageFile(from provider: NSItemProvider, into folder: URL) async throws -> URL? {
        let imageTypes = provider.registeredTypeIdentifiers
            .compactMap { UTType($0) }
            .filter { $0.conforms(to: .image) }
        // Prefer a standard format when a RAW photo also offers one.
        let type = imageTypes.first { !$0.conforms(to: .rawImage) } ?? imageTypes.first

        if let type {
            if let file = try? await copyFileRepresentation(from: provider, type: type, into: folder) {
                return file
            }
            if let file = try? await writeDataRepresentation(from: provider, type: type, into: folder) {
                return file
            }
        }
        return try await writeImageObject(from: provider, into: folder)
    }

    // MARK: - PDFs and movies

    /// Copies the provider's PDF or movie into `folder` as a file. PDFs
    /// may also arrive as data; movies only as files, since they can be
    /// far too large to hold in memory.
    private static func loadDocumentFile(from provider: NSItemProvider, kind: SharedItemKind, into folder: URL) async throws -> URL? {
        let wanted: UTType = kind == .pdf ? .pdf : .movie
        guard let type = provider.registeredTypeIdentifiers.compactMap({ UTType($0) }).first(where: { $0.conforms(to: wanted) }) else {
            return nil
        }
        if let file = try? await copyFileRepresentation(from: provider, type: type, into: folder) {
            return file
        }
        guard kind == .pdf else { return nil }
        return try await writeDataRepresentation(from: provider, type: type, into: folder)
    }

    /// Copies the provider's file for `type` into `folder`.
    private static func copyFileRepresentation(from provider: NSItemProvider, type: UTType, into folder: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadFileRepresentation(for: type, openInPlace: false) { url, _, error in
                guard let url else {
                    continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                    return
                }
                // The system deletes this temporary file as soon as the
                // handler returns, so it is copied right here.
                let destination = folder.appending(path: url.lastPathComponent)
                do {
                    try FileManager.default.copyItem(at: url, to: destination)
                    continuation.resume(returning: destination)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Writes the provider's data for `type` to a file in `folder`.
    private static func writeDataRepresentation(from provider: NSItemProvider, type: UTType, into folder: URL) async throws -> URL {
        let data: Data = try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadDataRepresentation(for: type) { data, error in
                if let data {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                }
            }
        }
        let destination = folder
            .appending(path: fileBaseName(for: provider))
            .appendingPathExtension(type.preferredFilenameExtension ?? "img")
        try data.write(to: destination, options: .withoutOverwriting)
        return destination
    }

    /// Writes an image object shared by the provider to a PNG file in
    /// `folder`, keeping its orientation as metadata rather than rotating
    /// the pixels. Returns `nil` when the provider has no image object.
    private static func writeImageObject(from provider: NSItemProvider, into folder: URL) async throws -> URL? {
        guard provider.canLoadObject(ofClass: UIImage.self) else { return nil }
        let image: UIImage = try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadObject(ofClass: UIImage.self) { object, error in
                if let image = object as? UIImage {
                    continuation.resume(returning: image)
                } else {
                    continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                }
            }
        }
        guard let cgImage = image.cgImage else { return nil }

        let destination = folder.appending(path: fileBaseName(for: provider)).appendingPathExtension("png")
        guard let writer = CGImageDestinationCreateWithURL(destination as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let orientation = CGImagePropertyOrientation(image.imageOrientation).rawValue
        let properties: [CFString: Any] = [
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFOrientation: orientation],
        ]
        CGImageDestinationAddImage(writer, cgImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(writer) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return destination
    }

    /// The provider's suggested name without any extension, or "Image".
    private static func fileBaseName(for provider: NSItemProvider) -> String {
        let suggested = provider.suggestedName.map { URL(filePath: $0).deletingPathExtension().lastPathComponent } ?? ""
        let safe = suggested.replacingOccurrences(of: "/", with: "-")
        return safe.isEmpty ? String(localized: "Image") : safe
    }

    // MARK: - Links and text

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

extension CGImagePropertyOrientation {
    /// The EXIF orientation matching a `UIImage` orientation.
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
