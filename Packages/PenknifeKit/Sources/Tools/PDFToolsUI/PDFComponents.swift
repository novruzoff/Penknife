import CoreTransferable
import PDFTools
import PenknifeCore
import PenknifeUI
import SwiftUI
import UniformTypeIdentifiers

/// The files a screen works on: name, pages and size, problems, and a
/// password prompt for locked PDFs. Rows can be reordered and deleted.
struct PDFItemsSection: View {
    @Bindable var model: PDFWorkModel
    let title: LocalizedStringResource
    var footer: LocalizedStringResource?
    var allowsReorder = true

    @State private var unlocking: PDFWorkModel.Item?
    @State private var password = ""
    @State private var wrongPassword = false

    var body: some View {
        Section {
            ForEach(model.items) { item in
                row(item)
            }
            .onDelete { model.remove(at: $0) }
            .onMove(perform: allowsReorder ? { model.move(from: $0, to: $1) } : nil)
        } header: {
            HStack {
                Text(title)
                Spacer()
                if allowsReorder, model.items.count > 1 {
                    EditButton()
                }
            }
        } footer: {
            if let footer { Text(footer) }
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
        VStack(alignment: .leading, spacing: 4) {
            Label {
                Text(item.name)
                    .lineLimit(2)
                    .truncationMode(.middle)
            } icon: {
                Image(systemName: item.isPDF ? "doc.richtext" : "photo")
            }
            HStack {
                if let info = item.info {
                    Text("^[\(info.pageCount) page](inflect: true)", bundle: .module)
                }
                Spacer()
                Text(Int64(item.byteSize), format: .byteCount(style: .file))
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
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
        .accessibilityElement(children: .combine)
    }
}

/// What a run made: every file with its size, before and after, notes, and
/// Share and Save to Files.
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
            } header: {
                Text("Result", bundle: .module)
            } footer: {
                if outputs.contains(where: { $0.result?.flags.contains(.passwordRemoved) == true }) {
                    Text("The new file is not password-protected.", bundle: .module)
                }
            }
            // Standard list-row buttons: prominent buttons belong in the
            // bottom toolbar, never inside a form.
            Section {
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
        VStack(alignment: .leading, spacing: 4) {
            Text(output.url.lastPathComponent)
                .lineLimit(2)
                .truncationMode(.middle)
            if let result = output.result {
                LabeledContent(LocalizedStringResource("Pages", bundle: .module)) {
                    Text(verbatim: result.originalPageCount == result.pageCount
                        ? "\(result.pageCount)"
                        : "\(result.originalPageCount) → \(result.pageCount)")
                }
                LabeledContent(LocalizedStringResource("Size", bundle: .module)) {
                    Text("\(Text(Int64(result.originalByteSize), format: .byteCount(style: .file))) → \(Text(Int64(result.byteSize), format: .byteCount(style: .file)))", bundle: .module)
                }
                if result.flags.contains(.notSmaller) {
                    Label(LocalizedStringResource("This PDF was already compact: the new copy isn't smaller, so keep the original.", bundle: .module), systemImage: "info.circle")
                        .font(.footnote)
                }
                if result.flags.contains(.rasterized) {
                    Label(LocalizedStringResource("Pages were flattened to images: text can't be selected or searched.", bundle: .module), systemImage: "info.circle")
                        .font(.footnote)
                }
                ForEach(result.skipped.keys.sorted(), id: \.self) { name in
                    Label(LocalizedStringResource("Left out \(name): \(result.skipped[name] ?? "")", bundle: .module), systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                }
            } else {
                LabeledContent(LocalizedStringResource("Size", bundle: .module)) {
                    Text(Int64(output.byteSize), format: .byteCount(style: .file))
                }
            }
        }
        .accessibilityElement(children: .combine)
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
