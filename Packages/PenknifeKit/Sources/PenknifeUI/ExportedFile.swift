import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// A finished file handed to Save to Files: the file itself, sent as it
/// is, with its own name.
///
/// SwiftUI's file exporter names each file from the item's suggested file
/// name and stops the app (`NSFileWrapper setPreferredFilename:`,
/// "preferredFilename cannot be empty") when there is none, so every item
/// carries a name that is never empty: the file's own, or a fallback such
/// as "Penknife Image 2.jpg".
public struct ExportedFile: Transferable, Sendable, Equatable {
    public let url: URL
    /// The name the file is saved under; never empty.
    public let name: String

    /// - Parameters:
    ///   - url: The file to export.
    ///   - fallbackName: Used when the file's own name is empty, e.g.
    ///     "Penknife Image 1"; the file's extension is added.
    public init(url: URL, fallbackName: String = "Penknife File") {
        self.url = url
        self.name = Self.name(for: url, fallbackName: fallbackName)
    }

    /// The file's own name, or `fallbackName` plus its extension when the
    /// name is empty or only an extension, such as ".jpg".
    static func name(for url: URL, fallbackName: String) -> String {
        let own = url.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        if !own.isEmpty, own != "/", !own.hasPrefix(".") {
            return own
        }
        let fallback = fallbackName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Penknife File" : fallbackName
        let ext = own.hasPrefix(".") ? String(own.dropFirst()) : url.pathExtension
        return ext.isEmpty ? fallback : "\(fallback).\(ext)"
    }

    /// The files to export, each named; `stem` names any file without a
    /// name of its own, numbered from 1, e.g. "Penknife Image 2.jpg".
    public static func files(_ urls: [URL], fallbackStem: String) -> [ExportedFile] {
        urls.enumerated().map { index, url in
            ExportedFile(url: url, fallbackName: "\(fallbackStem) \(index + 1)")
        }
    }

    public static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .data) { file in
            SentTransferredFile(file.url)
        }
        .suggestedFileName { $0.name }
    }
}

#if canImport(SwiftUI)
import SwiftUI

extension View {
    /// Save to Files for `files`, each with its name (``ExportedFile``).
    /// Never presented while there are no files, so a stale tap can't open
    /// an empty export.
    public func saveToFiles(
        _ files: [ExportedFile],
        isPresented: Binding<Bool>,
        onCompletion: @escaping (Result<[URL], any Error>) -> Void
    ) -> some View {
        fileExporter(
            isPresented: Binding { isPresented.wrappedValue && !files.isEmpty } set: { isPresented.wrappedValue = $0 },
            items: files,
            onCompletion: onCompletion
        )
    }
}
#endif
