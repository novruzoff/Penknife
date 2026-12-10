import Observation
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

/// The open operation and its model, kept above the screens.
///
/// Only one operation's model is kept: opening another releases the
/// previous one, and with it its scratch files, as leaving its screen did
/// before. Returning to the same operation finds its files still there.
/// The model also holds the operation's screen state (Compress's choice,
/// Edit Pages' unsaved edits), so a width change keeps it.
@MainActor
@Observable
final class PDFToolsSession {
    /// The operation whose screen is open; a rebuilt list opens it again.
    var openOperation: PDFOperation?
    // Read while a body is computed, so not observed.
    @ObservationIgnored private var current: (operation: PDFOperation, model: PDFWorkModel)?

    /// The model for `operation`, made when that operation is opened.
    func model(for operation: PDFOperation) -> PDFWorkModel {
        if let current, current.operation == operation { return current.model }
        // Edit Pages and Markup work on exactly one PDF.
        let model = PDFWorkModel(capacity: operation == .editPages || operation == .markup ? 1 : PDFToolsEngine.maxItems)
        current = (operation, model)
        return model
    }

    /// The operation whose model is kept; tests use it.
    var keptOperation: PDFOperation? { current?.operation }
}

/// The list of operations.
struct PDFToolsHome: View {
    @Bindable var session: PDFToolsSession
    @Environment(\.toolSessions) private var store
    @Environment(\.toolContainer) private var container

    /// The screen this stack shows. It starts empty and is set from the
    /// session once the list is on screen: a destination set while the
    /// stack is built or resized is not pushed and is cleared instead.
    @State private var shown: PDFOperation?

    /// The session's open screen; a container being torn down after a
    /// width change cannot close it (see `ToolSessionStore.guarding`).
    private var openScreen: Binding<PDFOperation?> {
        store?.containers.guarding($session.openOperation, in: container) ?? $session.openOperation
    }

    var body: some View {
        Form {
            Section {
                ForEach(PDFOperation.allCases.filter { $0 != .markup }) { operation in
                    // Sets the session's open operation, so a rebuilt stack
                    // can show the same screen again.
                    SessionNavigationRow { shown = operation } label: {
                        PDFOperationLabel(operation: operation)
                    }
                }
                #if DEBUG
                // Markup (Quick Look's Markup editor) stays gated to Debug
                // builds until it has been verified on a device.
                SessionNavigationRow { shown = .markup } label: {
                    PDFOperationLabel(operation: .markup)
                }
                #endif
            }
        }
        .navigationTitle(Text(PDFToolsEngine.descriptor.title))
        // Shows the screen that was open before the stack was rebuilt,
        // once the size transition and this list's own push are over.
        .task {
            guard shown == nil, let open = openScreen.wrappedValue else { return }
            try? await Task.sleep(for: NavigationContainerSwitch.restoreDelay)
            if shown == nil { shown = open }
        }
        .onChange(of: shown) { _, newValue in
            openScreen.wrappedValue = newValue
        }
        .navigationDestination(item: pushed) { operation in
            // The model is only fetched when the operation's screen is shown.
            PDFOperationDestination(operation: operation, model: session.model(for: operation), isShareSheet: false)
        }
        // Edit Pages is an editing task: a full-screen modal with Cancel
        // and Save, which covers the tab bar instead of hiding it.
        .fullScreenCover(item: covered) { operation in
            NavigationStack {
                PDFOperationDestination(operation: operation, model: session.model(for: operation), isShareSheet: Self.showsShareLayout)
            }
        }
    }

    /// Whether a UI test asked for the share sheet's Edit Pages layout,
    /// to measure its bottom bar (Debug builds only).
    private static var showsShareLayout: Bool {
        #if DEBUG
        EditPagesFixture.showsShareLayout
        #else
        false
        #endif
    }

    /// The operations pushed onto the stack: all but Edit Pages.
    private var pushed: Binding<PDFOperation?> {
        Binding { shown == .editPages ? nil : shown } set: { shown = $0 }
    }

    /// Edit Pages, presented over the tab bar.
    private var covered: Binding<PDFOperation?> {
        Binding { shown == .editPages ? .editPages : nil } set: { shown = $0 }
    }
}

/// The screen for one operation.
struct PDFOperationDestination: View {
    let operation: PDFOperation
    let model: PDFWorkModel
    let isShareSheet: Bool

    var body: some View {
        screen
            #if DEBUG
            // UI tests: the PDF operations start with a generated PDF
            // (Debug builds only).
            .task {
                if EditPagesFixture.isRequested, operation != .imagesToPDF, model.items.isEmpty, let file = try? EditPagesFixture.write() {
                    await model.importFiles([file], removeSourceFolder: true)
                }
            }
            #endif
    }

    @ViewBuilder
    private var screen: some View {
        switch operation {
        case .merge: MergePDFsScreen(model: model, isShareSheet: isShareSheet)
        case .editPages: EditPagesScreen(model: model, isShareSheet: isShareSheet)
        case .imagesToPDF: ImagesToPDFScreen(model: model, isShareSheet: isShareSheet)
        case .toImages: PDFToImagesScreen(model: model, isShareSheet: isShareSheet)
        case .compress: CompressPDFScreen(model: model, isShareSheet: isShareSheet)
        case .markup: MarkupPDFScreen(model: model, isShareSheet: isShareSheet)
        }
    }
}

/// An operation's name and icon.
struct PDFOperationLabel: View {
    let operation: PDFOperation

    var body: some View {
        Label {
            if let subtitle {
                // Title over a secondary subheadline, as the app's tool
                // list shows a tool's summary (ToolRow).
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(title)
            }
        } icon: {
            // Tinted, as in a navigation link.
            Image(systemName: icon)
                .foregroundStyle(.tint)
        }
    }

    private var title: LocalizedStringResource {
        switch operation {
        case .merge: LocalizedStringResource("Merge PDFs", bundle: .module)
        case .editPages: LocalizedStringResource("Edit Pages", bundle: .module)
        case .imagesToPDF: LocalizedStringResource("Images to PDF", bundle: .module)
        case .toImages: LocalizedStringResource("PDF to Images", bundle: .module)
        case .compress: LocalizedStringResource("Compress PDF", bundle: .module)
        case .markup: LocalizedStringResource("Markup", bundle: .module)
        }
    }

    /// A second line saying what the operation does, for operations whose
    /// name alone doesn't: Markup, whose name doesn't say it can sign.
    private var subtitle: LocalizedStringResource? {
        switch operation {
        case .markup: LocalizedStringResource("Sign, draw, highlight or add text", bundle: .module)
        case .merge, .editPages, .imagesToPDF, .toImages, .compress: nil
        }
    }

    private var icon: String {
        switch operation {
        case .merge: "doc.on.doc"
        case .editPages: "square.grid.2x2"
        case .imagesToPDF: "photo.on.rectangle"
        case .toImages: "photo"
        case .compress: "arrow.down.right.and.arrow.up.left"
        case .markup: "pencil.tip.crop.circle"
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
                ContentUnavailableView(LocalizedStringResource("Nothing to Use", bundle: .module), systemImage: "doc")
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
