import AppIntents
import Foundation
import PenknifeIntents

/// Paper for the Images to PDF intent.
public enum PDFPageSizeChoice: String, AppEnum {
    case fitImage, a4, usLetter

    public static var typeDisplayRepresentation: TypeDisplayRepresentation { "Page Size" }
    public static var caseDisplayRepresentations: [PDFPageSizeChoice: DisplayRepresentation] {
        [.fitImage: "Fit Image", .a4: "A4", .usLetter: "US Letter"]
    }

    var pageSize: ImagesToPDFOptions.PageSize {
        switch self {
        case .fitImage: .fitImage
        case .a4: .a4
        case .usLetter: .usLetter
        }
    }
}

/// Runs `work` so that cancelling the intent (iOS 26.4 and later) stops
/// it, which deletes its partial output.
func cancellable<Intent: AppIntent, T: Sendable>(_ intent: Intent, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
    let task = Task { try await work() }
    if #available(iOS 26.4, *), let intent = intent as? any CancellableIntent {
        return try await intent.withIntentCancellationHandler {
            try await task.value
        } onCancel: { _ in
            task.cancel()
        }
    }
    return try await withTaskCancellationHandler {
        try await task.value
    } onCancel: {
        task.cancel()
    }
}

/// Merges PDFs in the order given.
public struct MergePDFsIntent: AppIntent {
    public static let title: LocalizedStringResource = "Merge PDFs"
    public static let description = IntentDescription("Combines PDFs into one, in the order given. Password-protected PDFs need the PDF Tools screen.")
    public static let supportedModes: IntentModes = .background

    @Parameter(title: "PDFs", supportedContentTypes: [.pdf])
    public var pdfs: [IntentFile]

    public init() {}

    public init(pdfs: [IntentFile]) {
        self.pdfs = pdfs
    }

    public func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        let folder = try IntentFiles.makeFolder()
        let inputs = try IntentFiles.materialize(pdfs, in: folder)
        let result = try await cancellable(self) {
            try PDFProcessor.merge(inputs.map { PDFSource(url: $0) }, into: folder)
        }
        return .result(value: IntentFiles.file(result.url, type: .pdf))
    }
}

/// Makes a PDF with one image per page.
public struct ImagesToPDFIntent: AppIntent {
    public static let title: LocalizedStringResource = "Images to PDF"
    public static let description = IntentDescription("Makes a PDF with one image per page, turned upright.")
    public static let supportedModes: IntentModes = .background

    @Parameter(title: "Images", supportedContentTypes: [.image])
    public var images: [IntentFile]

    @Parameter(title: "Page Size", default: .a4)
    public var pageSize: PDFPageSizeChoice

    public init() {}

    public init(images: [IntentFile], pageSize: PDFPageSizeChoice) {
        self.images = images
        self.pageSize = pageSize
    }

    public func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        let folder = try IntentFiles.makeFolder()
        let inputs = try IntentFiles.materialize(images, in: folder)
        let options = ImagesToPDFOptions(pageSize: pageSize.pageSize, margin: .small)
        let result = try await cancellable(self) {
            try PDFProcessor.imagesToPDF(inputs, options: options, into: folder)
        }
        return .result(value: IntentFiles.file(result.url, type: .pdf))
    }
}

@available(iOS 26.4, *)
extension MergePDFsIntent: CancellableIntent {}

@available(iOS 26.4, *)
extension ImagesToPDFIntent: CancellableIntent {}

public struct PDFToolsIntentsPackage: AppIntentsPackage {}
