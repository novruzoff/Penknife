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
        .alert(LocalizedStringResource("Enter Password", bundle: .module), isPresented: Binding { unlocking != nil } set: { if !$0 { unlocking = nil } }) {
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
        } message: {
            Text("\"\(unlocking?.name ?? "")\" is password-protected. The password is only used while this screen is open and is never saved.", bundle: .module)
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
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                        .foregroundStyle(.red)
                }
                if item.needsPassword {
                    Button(LocalizedStringResource("Enter Password", bundle: .module), systemImage: "lock") {
                        unlocking = item
                    }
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

/// What a run made: progress while it runs, then every file with its pages
/// and size, and Share and Save to Files.
struct PDFResultsSection: View {
    let model: PDFWorkModel
    let operation: PDFOperation

    @State private var isShowingExporter = false
    @State private var exportMessage: String?

    var body: some View {
        let outputs = model.outputs(for: operation)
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
                    outputRow(output)
                }
                ForEach(model.failures.keys.sorted(), id: \.self) { name in
                    Label(LocalizedStringResource("\(name): \(model.failures[name] ?? "")", bundle: .module), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }
                // List-row buttons: the screen's one prominent button is its
                // operation, pinned at the bottom.
                ShareLink(items: outputs.map(\.url)) {
                    Label(LocalizedStringResource("Share", bundle: .module), systemImage: "square.and.arrow.up")
                }
                Button {
                    isShowingExporter = true
                } label: {
                    Label(LocalizedStringResource("Save to Files", bundle: .module), systemImage: "folder.badge.plus")
                }
                if let exportMessage {
                    Label(exportMessage, systemImage: "folder")
                }
            } header: {
                Text("Result", bundle: .module)
            }
            .fileExporter(isPresented: $isShowingExporter, items: outputs.map { ExportedFile(url: $0.url) }) { result in
                switch result {
                case .success(let urls):
                    exportMessage = urls.count == 1 ? String(localized: "Saved 1 file.", bundle: .module) : String(localized: "Saved \(urls.count) files.", bundle: .module)
                case .failure(let error):
                    exportMessage = String(localized: "The files could not be saved: \(error.localizedDescription)", bundle: .module)
                }
            }
        }
    }

    private func outputRow(_ output: PDFWorkModel.Output) -> some View {
        FileRow(
            name: output.url.lastPathComponent,
            detail: detail(output),
            systemImage: output.result == nil ? "photo" : "doc.richtext"
        ) {
            if let result = output.result {
                if result.flags.contains(.notSmaller) {
                    note(LocalizedStringResource("This PDF was already compact: the new copy isn't smaller, so keep the original.", bundle: .module), systemImage: "info.circle")
                }
                if result.flags.contains(.rasterized) {
                    note(LocalizedStringResource("Pages were flattened to images: text can't be selected or searched.", bundle: .module), systemImage: "info.circle")
                }
                if result.flags.contains(.passwordRemoved) {
                    note(LocalizedStringResource("The new file is not password-protected.", bundle: .module), systemImage: "lock.open")
                }
                ForEach(result.skipped.keys.sorted(), id: \.self) { name in
                    note(LocalizedStringResource("Left out \(name): \(result.skipped[name] ?? "")", bundle: .module), systemImage: "exclamationmark.triangle")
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

    private func note(_ text: LocalizedStringResource, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .font(.footnote)
            .foregroundStyle(.secondary)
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
        if let message = model.message {
            Label(message, systemImage: "exclamationmark.triangle")
        }
    }
}

/// Hands a large compression to the Jobs tab.
enum PDFJobs {
    /// What happened to a compression sent to Jobs.
    enum Outcome: Equatable {
        /// Queued in the app; it starts right away.
        case queued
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
        _ = try await store.create(toolID: PDFToolsEngine.descriptor.id, options: options, inputs: inputs)
        JobQueueSignal.post()
        return .queued
    }
}
