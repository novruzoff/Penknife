import PDFTools
import PenknifeCore
import PenknifeUI
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Settings shared by the app and share screens. Read from the App Group
/// store directly, since the share sheet has no app environment.
@MainActor
enum PDFToolsStore {
    static let store = try? SettingsStore.appGroup()

    static func value<V>(_ key: SettingKey<V>) -> V {
        store?.value(for: key) ?? key.defaultValue
    }

    static func set<V>(_ value: V, _ key: SettingKey<V>) {
        store?.set(value, for: key)
    }
}

// MARK: - Merge

/// Merge PDFs: put them in order, then make one PDF. Sections: the files
/// (with Add), then the result; the page count is in the Merge button.
struct MergePDFsScreen: View {
    @State var model: PDFWorkModel
    let isShareSheet: Bool

    var body: some View {
        Form {
            PDFItemsSection(model: model, title: LocalizedStringResource("PDFs in Order", bundle: .module)) {
                if !isShareSheet {
                    PDFAddButtons(model: model, contentTypes: [.pdf])
                }
            }
            PDFResultsSection(model: model, operation: .merge)
        }
        .navigationTitle(LocalizedStringResource("Merge PDFs", bundle: .module))
        .pdfResultActions(model: model, operation: .merge, isShareSheet: isShareSheet)
        .onChange(of: model.items.map(\.id)) { model.invalidateOutputs() }
        .primaryActionBar(isShareSheet: isShareSheet) {
            // The run button until a result exists, then Save (PDFPrimaryAction).
            PDFPrimaryAction(model: model, operation: .merge) {
                Button {
                    let sources = model.pdfItems.map(\.source)
                    model.run(.merge) { folder, progress in
                        let result = try PDFProcessor.merge(sources, into: folder, progress: progress)
                        return ([PDFWorkModel.Output(result)], [:])
                    }
                } label: {
                    Label {
                        if model.pdfItems.count >= 2 {
                            Text("Merge ^[\(model.totals.pages) Page](inflect: true)", bundle: .module)
                        } else {
                            Text("Merge PDFs", bundle: .module)
                        }
                    } icon: {
                        Image(systemName: "doc.on.doc")
                    }
                }
                .disabled(model.pdfItems.count < 2 || !model.allReady || model.isWorking)
            }
        }
    }
}

// MARK: - Compress

/// Compress PDFs: downsample their images, keeping text as text, or
/// flatten pages when asked.
struct CompressPDFScreen: View {
    @State var model: PDFWorkModel
    let isShareSheet: Bool

    // The choice and job state live in the model (see
    // ``PDFWorkModel/compression``), so a rebuilt screen keeps them.
    private var rasterize: Bool { model.compression.flattensPages }
    private var jobOutcome: PDFJobs.Outcome? { model.compression.jobOutcome }

    /// Whether these files are large enough to compress as a job. Locked
    /// PDFs never are: their password is never saved, so only this screen
    /// can open them.
    private var runsAsJob: Bool {
        let totals = model.totals
        return PDFProcessor.compressionRunsAsJob(byteSize: totals.bytes, pageCount: totals.pages)
            && model.items.allSatisfy { $0.password == nil }
    }

    /// Sections: the files (with Add), the option, then the result: a
    /// job's hand-off or the compressed copies. The PDF count is in the
    /// Compress button.
    var body: some View {
        Form {
            PDFItemsSection(model: model, title: LocalizedStringResource("PDFs", bundle: .module), allowsReorder: false) {
                if !isShareSheet {
                    PDFAddButtons(model: model, contentTypes: [.pdf])
                }
            }
            Section {
                Toggle(LocalizedStringResource("Flatten Pages to Images", bundle: .module), isOn: $model.compression.flattensPages)
            } footer: {
                // What the option does to the PDF, not help: flattening
                // makes text unselectable.
                if rasterize {
                    Text("Text can't be selected or searched.", bundle: .module)
                }
            }
            if jobOutcome != nil || model.compression.jobError != nil {
                Section(LocalizedStringResource("Result", bundle: .module)) {
                    if let jobOutcome {
                        jobStatus(jobOutcome)
                    }
                    if let jobError = model.compression.jobError {
                        Label(jobError, systemImage: "exclamationmark.triangle")
                    }
                }
            }
            PDFResultsSection(model: model, operation: .compress)
        }
        .navigationTitle(LocalizedStringResource("Compress PDF", bundle: .module))
        .pdfResultActions(model: model, operation: .compress, isShareSheet: isShareSheet)
        .primaryActionBar(isShareSheet: isShareSheet) {
            if runsAsJob {
                Button {
                    Task { await sendToJobs() }
                } label: {
                    Label {
                        Text("Compress in Jobs (^[\(model.pdfItems.count) PDF](inflect: true))", bundle: .module)
                    } icon: {
                        Image(systemName: "tray.and.arrow.down")
                    }
                }
                .disabled(!model.allReady || jobOutcome != nil)
            } else {
                // The run button until a result exists, then Save (PDFPrimaryAction).
                PDFPrimaryAction(model: model, operation: .compress) {
                    Button(action: compress) {
                        Label {
                            if model.pdfItems.isEmpty {
                                Text("Compress", bundle: .module)
                            } else {
                                Text("Compress ^[\(model.pdfItems.count) PDF](inflect: true)", bundle: .module)
                            }
                        } icon: {
                            Image(systemName: "arrow.down.right.and.arrow.up.left")
                        }
                    }
                    .disabled(!model.allReady || model.isWorking)
                }
            }
        }
        .onChange(of: rasterize) { model.invalidateOutputs() }
        .onChange(of: model.items.map(\.id)) {
            model.invalidateOutputs()
            model.compression.jobOutcome = nil
        }
    }

    private func compress() {
        let sources = model.pdfItems.map(\.source)
        let flatten = rasterize
        model.run(.compress) { folder, progress in
            var outputs: [PDFWorkModel.Output] = []
            var failures: [String: String] = [:]
            for (position, source) in sources.enumerated() {
                try Task.checkCancellation()
                let part = EngineProgress { progress((Double(position) + $0) / Double(sources.count)) }
                do {
                    outputs.append(PDFWorkModel.Output(try PDFProcessor.compress(source, rasterize: flatten, into: folder, progress: part)))
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    // One PDF that fails does not stop the others.
                    failures[source.name] = error.localizedDescription
                }
            }
            return (outputs, failures)
        }
    }

    private func sendToJobs() async {
        do {
            model.compression.jobOutcome = try await PDFJobs.compress(model.pdfItems, rasterize: rasterize, fromShareSheet: isShareSheet)
            model.compression.jobError = nil
        } catch {
            model.compression.jobError = error.localizedDescription
        }
    }

    /// The status after Compress in Jobs: queued in the app, or handed off
    /// from the share sheet, worded as on the other share screens.
    @ViewBuilder
    private func jobStatus(_ outcome: PDFJobs.Outcome) -> some View {
        switch outcome {
        case .queued:
            Label(LocalizedStringResource("Compressing in the Jobs tab.", bundle: .module), systemImage: "checkmark.circle")
        case .handedOff(.notificationPosted):
            Label(LocalizedStringResource("Ready to finish in Penknife", bundle: .module), systemImage: "checkmark.circle")
        case .handedOff(.openAppToFinish):
            Label(LocalizedStringResource("Open Penknife to finish", bundle: .module), systemImage: "arrow.up.forward.app")
        }
    }
}

// MARK: - PDF to images

/// PDF to Images: every page as a PNG or JPEG at a chosen resolution.
struct PDFToImagesScreen: View {
    @State var model: PDFWorkModel
    let isShareSheet: Bool

    @State private var options = PDFToolsStore.value(PDFToolsSettings.toImagesKey)

    /// Sections: the files (with Add), the options, then the result. The
    /// page count is in the Convert button.
    var body: some View {
        Form {
            PDFItemsSection(model: model, title: LocalizedStringResource("PDFs", bundle: .module), allowsReorder: false) {
                if !isShareSheet {
                    PDFAddButtons(model: model, contentTypes: [.pdf])
                }
            }
            Section(LocalizedStringResource("Options", bundle: .module)) {
                Picker(LocalizedStringResource("Format", bundle: .module), selection: $options.format) {
                    Text("PNG", bundle: .module).tag(PDFToImagesOptions.Format.png)
                    Text("JPEG", bundle: .module).tag(PDFToImagesOptions.Format.jpeg)
                }
                Picker(LocalizedStringResource("Resolution", bundle: .module), selection: $options.dpi) {
                    ForEach(PDFToImagesOptions.resolutions, id: \.self) { dpi in
                        Text("\(dpi) dpi", bundle: .module).tag(dpi)
                    }
                }
            }
            PDFResultsSection(model: model, operation: .toImages)
        }
        .navigationTitle(LocalizedStringResource("PDF to Images", bundle: .module))
        .pdfResultActions(model: model, operation: .toImages, isShareSheet: isShareSheet)
        .primaryActionBar(isShareSheet: isShareSheet) {
            // The run button until a result exists, then Save (PDFPrimaryAction).
            PDFPrimaryAction(model: model, operation: .toImages) {
                Button(action: convert) {
                    Label {
                        if model.totals.pages > 0 {
                            Text("Convert ^[\(model.totals.pages) Page](inflect: true)", bundle: .module)
                        } else {
                            Text("Convert to Images", bundle: .module)
                        }
                    } icon: {
                        Image(systemName: "photo.on.rectangle")
                    }
                }
                .disabled(!model.allReady || model.isWorking)
            }
        }
        .onChange(of: options) {
            PDFToolsStore.set(options, PDFToolsSettings.toImagesKey)
            model.invalidateOutputs()
        }
        .onChange(of: model.items.map(\.id)) { model.invalidateOutputs() }
    }

    private func convert() {
        let sources = model.pdfItems.map(\.source)
        let settings = options
        model.run(.toImages) { folder, progress in
            var outputs: [PDFWorkModel.Output] = []
            var failures: [String: String] = [:]
            for (position, source) in sources.enumerated() {
                let part = EngineProgress { progress((Double(position) + $0) / Double(sources.count)) }
                do {
                    outputs += try PDFProcessor.toImages(source, options: settings, into: folder, progress: part).map(PDFWorkModel.Output.init(file:))
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    failures[source.name] = error.localizedDescription
                }
            }
            return (outputs, failures)
        }
    }
}

// MARK: - Images to PDF

/// Images to PDF: one page per image, on paper or at the image's size.
struct ImagesToPDFScreen: View {
    @State var model: PDFWorkModel
    let isShareSheet: Bool

    @State private var options = PDFToolsStore.value(PDFToolsSettings.imagesToPDFKey)
    @State private var pickerItems: [PhotosPickerItem] = []

    /// Sections: the images (with Add), the page options, then the result.
    /// The page count is in the Create PDF button.
    var body: some View {
        Form {
            PDFItemsSection(model: model, title: LocalizedStringResource("Pages in Order", bundle: .module)) {
                if !isShareSheet {
                    PhotosPicker(selection: $pickerItems, maxSelectionCount: max(1, model.remainingCapacity), matching: .images, preferredItemEncoding: .current) {
                        Label(LocalizedStringResource("Choose Photos", bundle: .module), systemImage: "photo.on.rectangle")
                    }
                    .disabled(model.remainingCapacity == 0)
                    PDFAddButtons(model: model, contentTypes: [.image])
                }
            }
            Section(LocalizedStringResource("Options", bundle: .module)) {
                Picker(LocalizedStringResource("Page Size", bundle: .module), selection: $options.pageSize) {
                    Text("Fit Image", bundle: .module).tag(ImagesToPDFOptions.PageSize.fitImage)
                    Text("A4", bundle: .module).tag(ImagesToPDFOptions.PageSize.a4)
                    Text("US Letter", bundle: .module).tag(ImagesToPDFOptions.PageSize.usLetter)
                }
                Picker(LocalizedStringResource("Margins", bundle: .module), selection: $options.margin) {
                    Text("None", bundle: .module).tag(ImagesToPDFOptions.Margin.none)
                    Text("Small", bundle: .module).tag(ImagesToPDFOptions.Margin.small)
                    Text("Medium", bundle: .module).tag(ImagesToPDFOptions.Margin.medium)
                    Text("Large", bundle: .module).tag(ImagesToPDFOptions.Margin.large)
                }
            }
            PDFResultsSection(model: model, operation: .imagesToPDF)
        }
        .navigationTitle(LocalizedStringResource("Images to PDF", bundle: .module))
        .pdfResultActions(model: model, operation: .imagesToPDF, isShareSheet: isShareSheet)
        .primaryActionBar(isShareSheet: isShareSheet) {
            // The run button until a result exists, then Save (PDFPrimaryAction).
            PDFPrimaryAction(model: model, operation: .imagesToPDF) {
                Button {
                    let images = model.imageItems.map(\.file)
                    let settings = options
                    model.run(.imagesToPDF) { folder, progress in
                        let result = try PDFProcessor.imagesToPDF(images, options: settings, into: folder, progress: progress)
                        return ([PDFWorkModel.Output(result)], [:])
                    }
                } label: {
                    Label {
                        if model.imageItems.isEmpty {
                            Text("Create PDF", bundle: .module)
                        } else {
                            Text("Create PDF (^[\(model.imageItems.count) Page](inflect: true))", bundle: .module)
                        }
                    } icon: {
                        Image(systemName: "doc.badge.plus")
                    }
                }
                .disabled(model.imageItems.isEmpty || model.isWorking)
            }
        }
        .onChange(of: options) {
            PDFToolsStore.set(options, PDFToolsSettings.imagesToPDFKey)
            model.invalidateOutputs()
        }
        .onChange(of: model.items.map(\.id)) { model.invalidateOutputs() }
        .onChange(of: pickerItems) {
            let picked = pickerItems
            guard !picked.isEmpty else { return }
            pickerItems = []
            Task {
                var files: [URL] = []
                for item in picked {
                    if let file = try? await item.loadTransferable(type: PickedImageFile.self) { files.append(file.url) }
                }
                await model.importFiles(files, removeSourceFolder: true)
            }
        }
    }
}
