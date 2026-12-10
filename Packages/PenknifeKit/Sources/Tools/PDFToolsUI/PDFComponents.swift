import CoreTransferable
import PDFTools
import PenknifeCore
import PenknifeUI
import SwiftUI
import UniformTypeIdentifiers

/// The files a screen works on, with the rows that add more first: each
/// file's name, pages and size, problems, and a password prompt for locked
/// PDFs. Rows are deleted by swiping. Reorderable lists show a drag handle
/// at the end of each row and can be reordered by touching and holding a
/// row, then dragging (`onMove`); VoiceOver users get Move Up and Move Down
/// actions.
struct PDFItemsSection<AddRows: View>: View {
    @Bindable var model: PDFWorkModel
    let title: LocalizedStringResource
    var allowsReorder = true
    let addRows: AddRows

    @State private var unlocking: PDFWorkModel.Item?
    /// The file named in the password alert's title; kept while the alert
    /// closes, after `unlocking` is cleared.
    @State private var unlockingName = ""
    @State private var password = ""
    @State private var wrongPassword = false

    init(model: PDFWorkModel, title: LocalizedStringResource, allowsReorder: Bool = true, @ViewBuilder addRows: () -> AddRows) {
        self.model = model
        self.title = title
        self.allowsReorder = allowsReorder
        self.addRows = addRows()
    }

    private var isReorderable: Bool { allowsReorder && model.items.count > 1 }

    var body: some View {
        Section {
            addRows
            ForEach(model.items) { item in
                row(item)
            }
            .onDelete { model.remove(at: $0) }
            .onMove(perform: allowsReorder ? { model.move(from: $0, to: $1) } : nil)
        } header: {
            Text(title)
        }
        .alert(Text("Enter Password for \"\(unlockingName)\"", bundle: .module), isPresented: Binding { unlocking != nil } set: { if !$0 { unlocking = nil } }) {
            SecureField(LocalizedStringResource("Password", bundle: .module), text: $password)
            Button(LocalizedStringResource("Cancel", bundle: .module), role: .cancel) { password = "" }
            Button(LocalizedStringResource("Open", bundle: .module)) {
                guard let item = unlocking else { return }
                let attempt = password
                password = ""
                Task {
                    wrongPassword = !(await model.unlock(item, password: attempt))
                }
            }
        }
        .alert(LocalizedStringResource("Wrong Password", bundle: .module), isPresented: $wrongPassword) {
            Button(LocalizedStringResource("OK", bundle: .module), role: .cancel) {}
        } message: {
            Text("That password doesn't open the PDF.", bundle: .module)
        }
    }

    private func row(_ item: PDFWorkModel.Item) -> some View {
        HStack(spacing: 12) {
            FileRow(name: item.name, detail: detail(item), systemImage: item.isPDF ? "doc.richtext" : "photo") {
                if let problem = item.problem {
                    StatusText(problem, style: .error())
                        .font(.subheadline)
                }
                if item.needsPassword {
                    Button(LocalizedStringResource("Enter Password", bundle: .module), systemImage: "lock") {
                        unlockingName = item.name
                        unlocking = item
                    }
                    // An accessory inside the file's row, like Copy.
                    .buttonStyle(.borderless)
                }
            }
            if isReorderable {
                Image(systemName: "line.3.horizontal")
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityActions {
            if isReorderable, let index = model.items.firstIndex(where: { $0.id == item.id }) {
                if index > 0 {
                    Button(LocalizedStringResource("Move Up", bundle: .module)) {
                        model.move(from: [index], to: index - 1)
                    }
                }
                if index < model.items.count - 1 {
                    Button(LocalizedStringResource("Move Down", bundle: .module)) {
                        model.move(from: [index], to: index + 2)
                    }
                }
            }
        }
    }

    /// "3 pages · 1.2 MB" for a PDF, the size alone for an image.
    private func detail(_ item: PDFWorkModel.Item) -> Text {
        let size = Int64(item.byteSize).formatted(.byteCount(style: .file))
        if let pages = item.info?.pageCount {
            return Text("^[\(pages) page](inflect: true) · \(size)", bundle: .module)
        }
        return Text(verbatim: size)
    }
}

extension PDFItemsSection where AddRows == EmptyView {
    init(model: PDFWorkModel, title: LocalizedStringResource, allowsReorder: Bool = true) {
        self.init(model: model, title: title, allowsReorder: allowsReorder) { EmptyView() }
    }
}

/// What a run made: progress and Cancel while it runs, then every file
/// with its pages and size. Share and Save to Files are the screen's
/// toolbar icons (``SwiftUICore/View/pdfResultActions(model:operation:isShareSheet:)``).
struct PDFResultsSection: View {
    let model: PDFWorkModel
    let operation: PDFOperation
    /// Whether this section shows ``PDFWorkModel/message``, such as a run
    /// that failed. True exactly where the screen hides ``PDFAddButtons``,
    /// which shows it otherwise, so the message has one owner and never
    /// appears twice: the share sheet, and Edit Pages once its PDF is in.
    let ownsMessage: Bool
    /// What tapping an output row does. Nil (the default, used by every
    /// screen but Markup): rows are plain, not tappable, as they always
    /// were. Set: each row is a button that calls this with its output;
    /// Markup uses it to reopen the marked-up copy.
    var onSelectOutput: ((PDFWorkModel.Output) -> Void)? = nil
    /// VoiceOver's hint for a tappable row, saying what a tap does, e.g.
    /// "Opens in Markup". Only used when ``onSelectOutput`` is set.
    var outputHint: Text? = nil
    /// Whether the rows that act on the outputs are disabled, e.g. while
    /// Quick Look is already open: tappable output rows (when
    /// ``onSelectOutput`` is set) and the Start Over row (when
    /// ``startOver`` is set). Has no effect otherwise.
    var outputsDisabled = false
    /// Whether ``PDFWorkModel/message`` is also shown inside the Result
    /// section next to the outputs, when this section owns the message.
    /// Off by default: on most screens a message and outputs never exist
    /// together, so the message shows only in its own section, when there
    /// are no outputs. Markup turns it on, because reopening its marked-up
    /// copy can fail while that copy stays listed.
    var showsMessageWithOutputs = false
    /// Clears the screen back to its empty state. Nil (the default, and
    /// what every share-sheet screen passes): no Start Over row, as before.
    /// Set: once there are outputs and nothing is running, the Result
    /// section ends with a ``StartOverRow`` that asks first when
    /// ``PDFWorkModel/startOverNeedsConfirmation`` says unsaved results
    /// would go.
    var startOver: (() -> Void)? = nil
    /// Whether the Start Over row asks first. Nil (the default): the
    /// model's rule, ``PDFWorkModel/startOverNeedsConfirmation``. Edit
    /// Pages passes false while it has unsaved edits, because its action
    /// then shows the screen's own Discard Changes dialog instead, so the
    /// user is never asked twice.
    var startOverNeedsConfirmation: Bool? = nil

    var body: some View {
        let outputs = model.outputs(for: operation)
        // A run that failed leaves a message and no outputs. Only set once
        // the user has run something (imports, the other source, are only
        // possible where PDFAddButtons owns the message), so nothing shows
        // before a submit.
        if ownsMessage, outputs.isEmpty, let message = model.message {
            Section {
                // In the style its severity calls for, as under the add
                // buttons, so the app and the share sheet look the same.
                StatusText(message.text, style: message.statusStyle)
            } header: {
                Text("Result", bundle: .module)
            }
        }
        if model.isWorking {
            Section {
                ProgressView(value: model.progress) {
                    Text("Working…", bundle: .module)
                }
                .accessibilityValue(Text(model.progress, format: .percent.precision(.fractionLength(0))))
                Button(LocalizedStringResource("Cancel", bundle: .module), role: .cancel) { model.cancel() }
            }
        }
        if !outputs.isEmpty {
            Section {
                ForEach(outputs) { output in
                    if let onSelectOutput {
                        // A tappable row: a button around the same row, so
                        // VoiceOver reads it as a button, with the hint.
                        Button {
                            onSelectOutput(output)
                        } label: {
                            outputRow(output)
                        }
                        // Primary text, as in a navigation row, not tinted
                        // link text; the row still highlights when tapped.
                        .foregroundStyle(.primary)
                        .accessibilityHint(outputHint ?? Text(verbatim: ""))
                        .disabled(outputsDisabled)
                    } else {
                        // Not tappable: the row as it always was.
                        outputRow(output)
                    }
                }
                ForEach(model.failures.keys.sorted(), id: \.self) { name in
                    Label(LocalizedStringResource("\(name): \(model.failures[name] ?? "")", bundle: .module), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }
                // A message beside the outputs, only where the screen asks
                // for it (``showsMessageWithOutputs``) and owns the message.
                if showsMessageWithOutputs, ownsMessage, let message = model.message {
                    StatusText(message.text, style: message.statusStyle)
                }
                if let exportMessage = model.exportMessage {
                    Label(exportMessage, systemImage: "folder")
                }
                // The section's last row, only where the screen offers it
                // (the app, never the share sheet) and never during a run,
                // whose progress section has Cancel instead.
                if let startOver, !model.isWorking {
                    StartOverRow(needsConfirmation: startOverNeedsConfirmation ?? model.startOverNeedsConfirmation, action: startOver)
                        .disabled(outputsDisabled)
                }
            } header: {
                Text("Result", bundle: .module)
            }
        }
    }

    private func outputRow(_ output: PDFWorkModel.Output) -> some View {
        FileRow(
            name: output.url.lastPathComponent,
            detail: detail(output),
            // A document icon for any PDF, including Markup's copy, which
            // has no PDFResult; a photo for PDF to Images' pictures.
            systemImage: output.result == nil && output.url.pathExtension.lowercased() != "pdf" ? "photo" : "doc.richtext"
        ) {
            if let result = output.result {
                if result.flags.contains(.passwordRemoved) {
                    note(LocalizedStringResource("The new file is not password-protected.", bundle: .module), style: .note(systemImage: "lock.open"))
                }
                // Compress with Flatten on: every page became an image, so
                // the copy has no text to select or search.
                if result.flags.contains(.rasterized) {
                    note(LocalizedStringResource("Pages were flattened into images. Text can't be selected or searched.", bundle: .module), style: .warning)
                }
                // Compress made a copy the same size or larger. The result
                // is still that copy; the original is not swapped in.
                if result.flags.contains(.notSmaller) {
                    note(LocalizedStringResource("Couldn't make this PDF any smaller.", bundle: .module), style: .warning)
                }
                ForEach(result.skipped.keys.sorted(), id: \.self) { name in
                    note(LocalizedStringResource("Left out \(name): \(result.skipped[name] ?? "")", bundle: .module), style: .warning)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// "12 pages · 1.4 MB → 820 kB" for a PDF, the size for an image.
    private func detail(_ output: PDFWorkModel.Output) -> Text {
        guard let result = output.result else {
            return Text(verbatim: Int64(output.byteSize).formatted(.byteCount(style: .file)))
        }
        let size = Int64(result.byteSize).formatted(.byteCount(style: .file))
        guard result.originalByteSize != result.byteSize else {
            return Text("^[\(result.pageCount) page](inflect: true) · \(size)", bundle: .module)
        }
        let original = Int64(result.originalByteSize).formatted(.byteCount(style: .file))
        return Text("^[\(result.pageCount) page](inflect: true) · \(original) → \(size)", bundle: .module)
    }

    /// A line under an output; a plain notice is secondary, a warning
    /// keeps its yellow symbol and primary text.
    private func note(_ text: LocalizedStringResource, style: StatusText.Style) -> some View {
        StatusText(text, style: style)
            .font(.footnote)
            .foregroundStyle(style == .warning ? .primary : .secondary)
    }
}

extension View {
    /// A PDF screen's Share and Save to Files: one of each, as toolbar
    /// icons, disabled until the operation has a result.
    ///
    /// Applied to the screen, not to a section: a modifier on a list
    /// section is applied to each of its rows, which gave one Share and
    /// one Save to Files per result row.
    func pdfResultActions(model: PDFWorkModel, operation: PDFOperation, isShareSheet: Bool) -> some View {
        modifier(PDFResultActions(model: model, operation: operation, isShareSheet: isShareSheet))
    }
}

private struct PDFResultActions: ViewModifier {
    /// Bindable so the sheet's presentation is the model's
    /// ``PDFWorkModel/isPresentingExporter``, shared with ``PDFPrimaryAction``.
    @Bindable var model: PDFWorkModel
    let operation: PDFOperation
    let isShareSheet: Bool

    func body(content: Content) -> some View {
        let urls = model.outputs(for: operation).map(\.url)
        // In the share sheet the result toolbar shares the bottom bar with
        // the primary action. While that action is the Save button, Save
        // to Files is left out so the two don't sit side by side; Share
        // stays. Every screen that passes `isShareSheet: true` uses
        // ``PDFPrimaryAction``; Edit Pages always passes false. In the app
        // the top toolbar keeps both icons.
        let omitsSaveToFiles = isShareSheet && model.showsSaveAction(for: operation)
        content
            .resultToolbar(isShareSheet: isShareSheet) {
                ShareLink(items: urls) {
                    Label(LocalizedStringResource("Share", bundle: .module), systemImage: "square.and.arrow.up")
                }
                .disabled(urls.isEmpty)
                if !omitsSaveToFiles {
                    Button {
                        model.isPresentingExporter = true
                    } label: {
                        Label(LocalizedStringResource("Save to Files", bundle: .module), systemImage: "folder.badge.plus")
                    }
                    .disabled(urls.isEmpty)
                }
            }
            // The screen's only Save to Files sheet; the bottom Save button
            // opens it through the same model flag.
            .saveToFiles(ExportedFile.files(urls, fallbackStem: String(localized: "Penknife PDF", bundle: .module)), isPresented: $model.isPresentingExporter) { result in
                switch result {
                case .success(let saved):
                    model.exportMessage = saved.count == 1 ? String(localized: "Saved 1 file.", bundle: .module) : String(localized: "Saved \(saved.count) files.", bundle: .module)
                    // Saved: Start Over need not ask about these outputs. A
                    // cancelled sheet never reaches here; an empty list is
                    // not counted, to be safe.
                    if !saved.isEmpty { model.markOutputsExported() }
                case .failure(let error):
                    model.exportMessage = String(localized: "The files could not be saved: \(error.localizedDescription)", bundle: .module)
                }
            }
    }
}

extension PDFWorkModel {
    /// Whether the screen for `operation` offers Save as its primary
    /// action: a finished result exists and nothing is running. Outputs
    /// are cleared whenever the files or options change, so a result here
    /// always matches what the screen shows.
    func showsSaveAction(for operation: PDFOperation) -> Bool {
        !outputs(for: operation).isEmpty && !isWorking
    }
}

/// A PDF screen's primary action: its run button until a result exists,
/// then Save, which opens the same Save to Files sheet as the toolbar
/// (``PDFWorkModel/isPresentingExporter``). Changing a file or an option
/// clears the result, which brings the run button back.
struct PDFPrimaryAction<RunButton: View>: View {
    let model: PDFWorkModel
    let operation: PDFOperation
    /// The screen's run button, shown as it is, with its own label,
    /// action and disabled state.
    let runButton: RunButton

    init(model: PDFWorkModel, operation: PDFOperation, @ViewBuilder runButton: () -> RunButton) {
        self.model = model
        self.operation = operation
        self.runButton = runButton()
    }

    var body: some View {
        if model.showsSaveAction(for: operation) {
            // A result exists: saving it is the next step, not running
            // the same job again.
            Button {
                model.isPresentingExporter = true
            } label: {
                Label {
                    saveTitle(count: model.outputs(for: operation).count)
                } icon: {
                    Image(systemName: "square.and.arrow.down")
                }
            }
        } else {
            // No result yet, or a run in progress: the run button unchanged.
            runButton
        }
    }

    /// "Save PDF", "Save 3 PDFs" or "Save 12 Images"; never "Save to
    /// Files", which the toolbar button and UI tests use.
    private func saveTitle(count: Int) -> Text {
        if operation == .toImages {
            // PDF to Images makes one image per page.
            return Text("Save ^[\(count) Image](inflect: true)", bundle: .module)
        }
        if count == 1 {
            // One PDF: no number, as in "Compress" before files are added.
            return Text("Save PDF", bundle: .module)
        }
        // Several PDFs, e.g. Compress with more than one file.
        return Text("Save ^[\(count) PDF](inflect: true)", bundle: .module)
    }
}

/// Adds PDFs from Files, or images from Photos and Files.
struct PDFAddButtons: View {
    let model: PDFWorkModel
    let contentTypes: [UTType]
    var allowsPhotos = false
    var allowsMultiple = true

    @State private var isShowingImporter = false

    var body: some View {
        Button {
            isShowingImporter = true
        } label: {
            Label(LocalizedStringResource("Choose from Files", bundle: .module), systemImage: "folder")
        }
        .disabled(model.remainingCapacity == 0)
        .fileImporter(isPresented: $isShowingImporter, allowedContentTypes: contentTypes, allowsMultipleSelection: allowsMultiple) { result in
            guard case .success(let urls) = result else { return }
            Task { await model.importFiles(urls, securityScoped: true) }
        }
        // An import or run message, styled by its severity: a red error
        // when nothing was added or made, a yellow warning for a caveat.
        if let message = model.message {
            StatusText(message.text, style: message.statusStyle)
        }
    }
}

extension PDFMessage {
    /// The status line style for this message: errors red, warnings with
    /// the yellow multicolor triangle and primary text.
    var statusStyle: StatusText.Style {
        // Nothing usable happened.
        if isError { return .error() }
        // Something worked, with a caveat.
        return .warning
    }
}

/// Hands a large compression to the Jobs tab.
enum PDFJobs {
    /// What happened to a compression sent to Jobs.
    enum Outcome: Equatable {
        /// Queued in the app; it starts right away. `jobID` is the job the
        /// store created, so the screen can offer Show Job for it.
        case queued(jobID: UUID)
        /// Handed off from the share sheet.
        case handedOff(JobHandoff.Outcome)
    }

    /// Creates a compression job for `items`. In the app it is queued and
    /// started; in the share sheet it is handed off with a notification.
    static func compress(_ items: [PDFWorkModel.Item], rasterize: Bool, fromShareSheet: Bool) async throws -> Outcome {
        let inputs = items.map { JobInputSource(url: $0.file, kind: .pdf) }
        let options = PDFToolsEngine.options(.compress, rasterize: rasterize)
        let store = try FileJobStore.appGroup()
        if fromShareSheet {
            let outcome = try await JobHandoff.handOff(
                toolID: PDFToolsEngine.descriptor.id,
                toolTitle: String(localized: PDFToolsEngine.descriptor.title),
                options: options,
                inputs: inputs,
                store: store,
                notifier: SystemJobNotifier()
            )
            return .handedOff(outcome)
        }
        // Kept, not discarded: its ID is what Show Job opens.
        let job = try await store.create(toolID: PDFToolsEngine.descriptor.id, options: options, inputs: inputs)
        JobQueueSignal.post()
        return .queued(jobID: job.id)
    }
}
