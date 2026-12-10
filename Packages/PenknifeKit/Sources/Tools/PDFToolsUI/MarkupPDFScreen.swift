import PDFTools
import PenknifeUI
import QuickLook
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Screen

/// Markup: one PDF, opened in Quick Look's full Markup editor (sign, draw,
/// highlight, add text) on a copy. Signatures come from the system's own
/// list, which syncs with iCloud. Sections: the PDF (with Add while there
/// is none, and a footer on how to sign), then the result. The primary
/// action is Open Markup until a marked-up copy exists, then Save PDF
/// (``PDFPrimaryAction``); Share and Save to Files are the usual toolbar
/// icons. Nothing leaves the device: the copy, Quick Look's saves and the
/// marked-up PDF all stay in the model's output folder.
///
/// Listed in Debug builds only (``PDFToolsHome``) and never offered in
/// the share sheet.
struct MarkupPDFScreen: View {
    @State var model: PDFWorkModel
    let isShareSheet: Bool

    /// The Quick Look session being shown; nil when Quick Look is closed.
    @State private var session: PDFWorkModel.MarkupSession?

    /// Whether the add buttons are shown: until a PDF is chosen, as in
    /// Edit Pages. They show the model's message; once they are hidden the
    /// Result section shows it, so it has exactly one owner.
    private var showsAddButtons: Bool {
        !isShareSheet && model.items.isEmpty
    }

    var body: some View {
        Form {
            PDFItemsSection(model: model, title: LocalizedStringResource("PDF", bundle: .module), allowsReorder: false) {
                if showsAddButtons {
                    PDFAddButtons(model: model, contentTypes: [.pdf], allowsMultiple: false)
                }
            }
            // The footer under the PDF section. PDFItemsSection takes no
            // footer, so this section has no rows, only the footer, in the
            // plain Text footer style the other PDF screens use. The
            // signature tool is inside Markup's + menu, which is easy to miss.
            Section {
            } footer: {
                Text("To sign, tap + in Markup, then Add Signature.", bundle: .module)
            }
            if let output = model.outputs(for: .markup).first {
                // A marked-up copy exists: this screen's own Result section,
                // whose row reopens Markup. PDFResultsSection's rows have no
                // tap action and can't be given one from outside.
                markedUpSection(output)
            } else {
                // Nothing marked up yet: the shared section, for progress
                // and for why the PDF can't be marked up.
                PDFResultsSection(model: model, operation: .markup, ownsMessage: !showsAddButtons)
            }
        }
        .navigationTitle(LocalizedStringResource("Markup", bundle: .module))
        .pdfResultActions(model: model, operation: .markup, isShareSheet: isShareSheet)
        // Presents Quick Look while `session` is set; invisible otherwise.
        .background {
            QuickLookMarkupPresenter(model: model, session: $session)
        }
        .onChange(of: model.items.map(\.id)) { model.invalidateOutputs() }
        .primaryActionBar(isShareSheet: isShareSheet) {
            // Open Markup until a marked-up copy exists, then Save PDF.
            PDFPrimaryAction(model: model, operation: .markup) {
                Button {
                    Task { session = await model.beginMarkup() }
                } label: {
                    Label(LocalizedStringResource("Open Markup", bundle: .module), systemImage: "pencil.tip.crop.circle")
                }
                .disabled(model.pdfItems.count != 1 || !model.allReady || model.isWorking || session != nil)
            }
        }
    }

    /// The Result section once a marked-up copy exists. It matches what
    /// PDFResultsSection shows for an output without a PDFResult (name,
    /// size, the last Save to Files message), except that the file row is
    /// a button: tapping it reopens Markup on the marked-up copy, so
    /// earlier marks are kept. The primary action stays Save PDF.
    private func markedUpSection(_ output: PDFWorkModel.Output) -> some View {
        Section {
            Button {
                // Starts from the marked-up copy, not the original; the
                // output stays until a save from this session replaces it.
                session = model.reopenMarkup()
            } label: {
                FileRow(
                    name: output.url.lastPathComponent,
                    detail: Text(verbatim: Int64(output.byteSize).formatted(.byteCount(style: .file))),
                    systemImage: "doc.richtext"
                )
            }
            // Primary text, as in a navigation row, not tinted link text;
            // the row still highlights when tapped.
            .foregroundStyle(.primary)
            // VoiceOver reads the row as one button and says what it does.
            .accessibilityHint(Text("Opens in Markup", bundle: .module))
            .disabled(session != nil || model.isWorking)
            // A reopen that could not copy the file says why here: once the
            // PDF is in, the add buttons that show messages are hidden.
            if !showsAddButtons, let message = model.message {
                StatusText(message.text, style: message.statusStyle)
            }
            if let exportMessage = model.exportMessage {
                Label(exportMessage, systemImage: "folder")
            }
        } header: {
            Text("Result", bundle: .module)
        }
    }
}

// MARK: - Quick Look presentation

/// Presents `QLPreviewController` modally from UIKit while `session` is
/// set, so Quick Look shows its own Done and Markup buttons, as it does
/// for any modal preview. The hosting view controller is an empty,
/// non-interactive placeholder behind the form.
private struct QuickLookMarkupPresenter: UIViewControllerRepresentable {
    let model: PDFWorkModel
    @Binding var session: PDFWorkModel.MarkupSession?

    /// Keeps the current delegate alive: Quick Look holds its data source
    /// and delegate weakly.
    @MainActor
    final class Coordinator {
        var delegate: QuickLookMarkupDelegate?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> UIViewController {
        let host = UIViewController()
        host.view.backgroundColor = .clear
        host.view.isUserInteractionEnabled = false
        return host
    }

    func updateUIViewController(_ host: UIViewController, context: Context) {
        // Nothing to show, or this session is already on screen.
        guard let session, context.coordinator.delegate?.session.id != session.id else { return }
        let binding = $session
        let coordinator = context.coordinator
        let delegate = QuickLookMarkupDelegate(session: session, model: model) {
            // Quick Look closed: forget the session so Open Markup (or
            // Save PDF, once a copy was saved) is available again.
            coordinator.delegate = nil
            binding.wrappedValue = nil
        }
        coordinator.delegate = delegate
        let preview = QLPreviewController()
        preview.dataSource = delegate
        preview.delegate = delegate
        host.present(preview, animated: true)
    }
}

/// Quick Look's data source and delegate for one Markup session: shows
/// the working copy, asks for edited copies, and hands each saved copy to
/// the model.
///
/// Threading: the data source protocol is main-actor (`NS_SWIFT_UI_ACTOR`
/// in QLPreviewController.h), so those methods run on the main actor. The
/// delegate protocol has no actor annotation and its documentation does
/// not name a thread, so its methods are `nonisolated` and the conformance
/// is declared `nonisolated` (the package infers isolated conformances,
/// whose runtime check would trap if Quick Look called from another
/// thread). They read only `let` Sendable state, do their file work
/// synchronously, and hop to the main actor with `Task { @MainActor in }`
/// to touch the model.
@MainActor
final class QuickLookMarkupDelegate: NSObject, QLPreviewControllerDataSource, nonisolated QLPreviewControllerDelegate {
    let session: PDFWorkModel.MarkupSession
    let model: PDFWorkModel
    /// Called on the main actor once Quick Look has closed.
    private let onDismiss: @MainActor () -> Void

    init(session: PDFWorkModel.MarkupSession, model: PDFWorkModel, onDismiss: @escaping @MainActor () -> Void) {
        self.session = session
        self.model = model
        self.onDismiss = onDismiss
    }

    // MARK: Data source (main actor)

    /// One item: the working copy.
    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

    /// The working copy, never the user's original. An NSURL is a preview
    /// item; its file name, the original's, is Quick Look's title.
    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem {
        session.workingCopy as NSURL
    }

    // MARK: Delegate (any thread)

    /// Edits come back as a copy (``previewController(_:didSaveEditedCopyOf:at:)``),
    /// so Quick Look never overwrites the working copy in place and the
    /// output is always the model's own file.
    nonisolated func previewController(_ controller: QLPreviewController, editingModeFor previewItem: any QLPreviewItem) -> QLPreviewItemEditingMode {
        .createCopy
    }

    /// A save of the marked-up copy; may come several times in one
    /// session. `modifiedContentsURL` is a temporary file, so it is copied
    /// into the session's folder right here, before returning; publishing
    /// then hops to the main actor, where the model replaces its single
    /// Markup output. Saves are enqueued on the main actor in the order
    /// they arrive, so the last one wins.
    nonisolated func previewController(_ controller: QLPreviewController, didSaveEditedCopyOf previewItem: any QLPreviewItem, at modifiedContentsURL: URL) {
        let session = self.session
        let model = self.model
        let staged = Result { try PDFWorkModel.stageEditedCopy(at: modifiedContentsURL, for: session) }
        Task { @MainActor in
            model.publishMarkedUpCopy(staged, for: session)
        }
    }

    /// Quick Look has closed: hop to the main actor to clear the screen's
    /// session.
    nonisolated func previewControllerDidDismiss(_ controller: QLPreviewController) {
        Task { @MainActor in
            self.onDismiss()
        }
    }
}
