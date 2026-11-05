import PDFTools
import PenknifeCore
import PenknifeUI
import SwiftUI

/// The in-app PDF Tools screen: a list of what it can do, each opening its
/// own screen with its own files.
///
/// The open operation's files and results live in the tool's session (see
/// ``PDFToolsSession``), so folding or unfolding, which rebuilds the
/// screens, keeps them.
@MainActor
public struct PDFToolsView: View {
    public init() {}

    public var body: some View {
        ToolSessionReader(id: PDFToolsEngine.descriptor.id, make: { PDFToolsSession() }) { session in
            PDFToolsHome(session: session)
        }
    }
}

/// The open operation's model, kept above the screens.
///
/// Only one operation's model is kept: opening another releases the
/// previous one, and with it its scratch files, as leaving its screen did
/// before. Returning to the same operation finds its files still there.
@MainActor
final class PDFToolsSession {
    private var current: (operation: PDFOperation, model: PDFWorkModel)?

    /// The model for `operation`, made when that operation is opened.
    func model(for operation: PDFOperation) -> PDFWorkModel {
        if let current, current.operation == operation { return current.model }
        let model = PDFWorkModel(capacity: operation == .editPages ? 1 : PDFToolsEngine.maxItems)
        current = (operation, model)
        return model
    }

    /// The operation whose model is kept; tests use it.
    var keptOperation: PDFOperation? { current?.operation }
}

/// The list of operations.
struct PDFToolsHome: View {
    let session: PDFToolsSession

    var body: some View {
        Form {
            Section {
                ForEach(PDFOperation.allCases) { operation in
                    NavigationLink {
                        // Built lazily: the model is only fetched when the
                        // operation's screen is shown.
                        PDFSessionDestination(session: session, operation: operation)
                    } label: {
                        PDFOperationLabel(operation: operation)
                    }
                }
            } footer: {
                Text("PDFs stay on this iPhone. Originals are never changed; every result is a new file.", bundle: .module)
            }
        }
        .navigationTitle(Text(PDFToolsEngine.descriptor.title))
    }
}

/// An operation's screen with its model from the session.
private struct PDFSessionDestination: View {
    let session: PDFToolsSession
    let operation: PDFOperation

    var body: some View {
        PDFOperationDestination(operation: operation, model: session.model(for: operation), isShareSheet: false)
    }
}

/// The screen for one operation.
struct PDFOperationDestination: View {
    let operation: PDFOperation
    let model: PDFWorkModel
    let isShareSheet: Bool

    var body: some View {
        switch operation {
        case .merge: MergePDFsScreen(model: model, isShareSheet: isShareSheet)
        case .editPages: EditPagesScreen(model: model, isShareSheet: isShareSheet)
        case .imagesToPDF: ImagesToPDFScreen(model: model, isShareSheet: isShareSheet)
        case .toImages: PDFToImagesScreen(model: model, isShareSheet: isShareSheet)
        case .compress: CompressPDFScreen(model: model, isShareSheet: isShareSheet)
        }
    }
}

/// An operation's name, icon and summary.
struct PDFOperationLabel: View {
    let operation: PDFOperation

    var body: some View {
        Label {
            VStack(alignment: .leading) {
                Text(title)
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: icon)
        }
    }

    private var title: LocalizedStringResource {
        switch operation {
        case .merge: LocalizedStringResource("Merge PDFs", bundle: .module)
        case .editPages: LocalizedStringResource("Edit Pages", bundle: .module)
        case .imagesToPDF: LocalizedStringResource("Images to PDF", bundle: .module)
        case .toImages: LocalizedStringResource("PDF to Images", bundle: .module)
        case .compress: LocalizedStringResource("Compress PDF", bundle: .module)
        }
    }

    private var summary: LocalizedStringResource {
        switch operation {
        case .merge: LocalizedStringResource("Combine PDFs into one, in the order you choose.", bundle: .module)
        case .editPages: LocalizedStringResource("Extract, delete, reorder and turn pages.", bundle: .module)
        case .imagesToPDF: LocalizedStringResource("Make a PDF with one image per page.", bundle: .module)
        case .toImages: LocalizedStringResource("Save each page as a PNG or JPEG.", bundle: .module)
        case .compress: LocalizedStringResource("Make PDFs with large images smaller.", bundle: .module)
        }
    }

    private var icon: String {
        switch operation {
        case .merge: "doc.on.doc"
        case .editPages: "square.grid.2x2"
        case .imagesToPDF: "photo.on.rectangle"
        case .toImages: "photo"
        case .compress: "arrow.down.right.and.arrow.up.left"
        }
    }
}

/// PDF Tools in the share sheet: shared images become a PDF; shared PDFs
/// offer the operations that fit them. Files are read where they are and
/// results are written to the share's scratch folder.
@MainActor
public struct PDFToolsShareView: View {
    @State private var model: PDFWorkModel
    private let operations: [PDFOperation]
    private let onDone: () -> Void

    public init(inputs: [ToolInput], workParent: URL? = nil, onDone: @escaping () -> Void) {
        var pdfs: [URL] = [], images: [URL] = []
        for input in inputs {
            switch input {
            case .pdfFile(let url): pdfs.append(url)
            case .imageFile(let url): images.append(url)
            default: break
            }
        }
        let files = pdfs.isEmpty ? images : pdfs
        _model = State(initialValue: PDFWorkModel(files: files, workParent: workParent ?? WorkDirectory.temporaryParent()))
        if pdfs.isEmpty {
            operations = images.isEmpty ? [] : [.imagesToPDF]
        } else if pdfs.count == 1 {
            operations = [.editPages, .toImages, .compress]
        } else {
            operations = [.merge, .toImages, .compress]
        }
        self.onDone = onDone
    }

    public var body: some View {
        Group {
            if operations == [.imagesToPDF] {
                ImagesToPDFScreen(model: model, isShareSheet: true)
            } else if operations.isEmpty {
                ContentUnavailableView(LocalizedStringResource("Nothing to Use", bundle: .module), systemImage: "doc", description: Text("PDF Tools works with PDFs and images.", bundle: .module))
            } else {
                Form {
                    PDFItemsSection(model: model, title: LocalizedStringResource("Shared Files", bundle: .module), allowsReorder: false)
                    Section {
                        ForEach(operations) { operation in
                            NavigationLink {
                                PDFOperationDestination(operation: operation, model: model, isShareSheet: true)
                            } label: {
                                PDFOperationLabel(operation: operation)
                            }
                        }
                    }
                }
                .navigationTitle(Text(PDFToolsEngine.descriptor.title))
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(overflowing: .last) {
            ToolbarItem(placement: .confirmationAction) {
                Button(LocalizedStringResource("Done", bundle: .module), action: onDone)
            }
        }
        .task { await model.loadInfo() }
    }
}
