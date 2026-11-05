import Foundation
import PenknifeCore
import UniformTypeIdentifiers

/// The share-sheet, job and intent entry point for PDF Tools.
///
/// In-app code uses ``PDFProcessor`` directly. Large compressions run
/// here, from the Jobs tab (see ``PDFProcessor/compressionRunsAsJob(byteSize:pageCount:)``).
public struct PDFToolsEngine: ToolEngine {
    public static let descriptor = ToolDescriptor(
        id: "pdfTools",
        title: LocalizedStringResource("PDF Tools", bundle: .module),
        summary: LocalizedStringResource("Merge, edit, compress and convert PDFs.", bundle: .module),
        systemImage: "doc.richtext",
        category: .documents,
        tier: .free,
        hasInAppScreen: true,
        share: ShareCapability(acceptedKinds: [.pdf, .image], maxItems: maxItems, weight: .light),
        hasAppIntent: false
    )

    /// The most files one run accepts.
    public static let maxItems = 20

    /// What ``run(_:options:context:)`` does, under ``OptionKey/operation``.
    public enum Operation: String, Sendable, CaseIterable {
        case merge
        case imagesToPDF
        case toImages
        case compress
    }

    public enum OptionKey {
        public static let operation = "operation"
        /// "true" to flatten pages when compressing.
        public static let rasterize = "rasterize"
        /// ``ImagesToPDFOptions`` or ``PDFToImagesOptions`` as JSON.
        public static let settings = "settings"
    }

    public init() {}

    /// Runs one operation. Without an operation, images become a PDF and
    /// anything else is refused. Passwords are never passed here, so
    /// password-protected PDFs are only handled on the screens.
    ///
    /// Compress handles each PDF on its own: one that fails does not stop
    /// the others, and only when all fail is the first error thrown.
    @concurrent
    public func run(_ inputs: [ToolInput], options: ToolOptions, context: ToolContext) async throws -> ToolOutput {
        guard (1...Self.maxItems).contains(inputs.count) else { throw PDFToolsError.wrongInputs }
        let operation = try Self.operation(options, inputs: inputs)
        let directory = context.workDirectory

        switch operation {
        case .imagesToPDF:
            let images = try inputs.map { input -> URL in
                guard case .imageFile(let url) = input else { throw PDFToolsError.wrongInputs }
                return url
            }
            let settings = Self.decode(ImagesToPDFOptions.self, from: options) ?? ImagesToPDFOptions()
            let result = try PDFProcessor.imagesToPDF(images, options: settings, into: directory, progress: context.progress)
            return .file(result.url, contentType: .pdf)

        case .merge:
            let result = try PDFProcessor.merge(try Self.pdfSources(inputs), into: directory, progress: context.progress)
            return .file(result.url, contentType: .pdf)

        case .toImages:
            let settings = Self.decode(PDFToImagesOptions.self, from: options) ?? PDFToImagesOptions()
            let sources = try Self.pdfSources(inputs)
            var files: [URL] = []
            for (position, source) in sources.enumerated() {
                let part = EngineProgress { fraction in
                    context.reportProgress((Double(position) + fraction) / Double(sources.count))
                }
                files += try PDFProcessor.toImages(source, options: settings, into: directory, progress: part)
            }
            return .files(files)

        case .compress:
            let sources = try Self.pdfSources(inputs)
            let rasterize = options[OptionKey.rasterize] == "true"
            var results: [Result<URL, any Error>] = []
            for (position, source) in sources.enumerated() {
                try Task.checkCancellation()
                let part = EngineProgress { fraction in
                    context.reportProgress((Double(position) + fraction) / Double(sources.count))
                }
                results.append(Result {
                    try PDFProcessor.compress(source, rasterize: rasterize, into: directory, progress: part).url
                })
            }
            if let cancelled = results.first(where: { if case .failure(is CancellationError) = $0 { true } else { false } }),
               case .failure(let error) = cancelled {
                throw error
            }
            let files = results.compactMap { try? $0.get() }
            guard !files.isEmpty else {
                if case .failure(let error)? = results.first { throw error }
                throw PDFToolsError.wrongInputs
            }
            return files.count == 1 ? .file(files[0], contentType: .pdf) : .files(files)
        }
    }

    static func operation(_ options: ToolOptions, inputs: [ToolInput]) throws -> Operation {
        if let raw = options[OptionKey.operation] {
            guard let operation = Operation(rawValue: raw) else { throw PDFToolsError.unsupportedOperation(raw) }
            return operation
        }
        if inputs.allSatisfy({ if case .imageFile = $0 { true } else { false } }) { return .imagesToPDF }
        throw PDFToolsError.unsupportedOperation("")
    }

    static func pdfSources(_ inputs: [ToolInput]) throws -> [PDFSource] {
        try inputs.map { input in
            guard case .pdfFile(let url) = input else { throw PDFToolsError.wrongInputs }
            return PDFSource(url: url)
        }
    }

    static func decode<T: Decodable>(_ type: T.Type, from options: ToolOptions) -> T? {
        options[OptionKey.settings]
            .flatMap { $0.data(using: .utf8) }
            .flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    /// Options for a job or intent that runs `operation`.
    public static func options(_ operation: Operation, rasterize: Bool = false) -> ToolOptions {
        var options = ToolOptions([OptionKey.operation: operation.rawValue])
        if rasterize { options[OptionKey.rasterize] = "true" }
        return options
    }

    /// Options for `operation` with its settings, e.g. page size.
    public static func options(_ operation: Operation, settings: some Encodable) -> ToolOptions {
        var options = self.options(operation)
        if let data = try? JSONEncoder().encode(settings) {
            options[OptionKey.settings] = String(data: data, encoding: .utf8)
        }
        return options
    }
}

/// PDF Tools' stored settings.
public enum PDFToolsSettings {
    public static let imagesToPDFKey = SettingKey<ImagesToPDFOptions>("penknife.pdfTools.imagesToPDF", default: ImagesToPDFOptions())
    public static let toImagesKey = SettingKey<PDFToImagesOptions>("penknife.pdfTools.toImages", default: PDFToImagesOptions())
}
