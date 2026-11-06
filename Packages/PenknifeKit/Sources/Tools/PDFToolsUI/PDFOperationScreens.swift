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

/// Merge PDFs: put them in order, then make one PDF.
struct MergePDFsScreen: View {
    @State var model: PDFWorkModel
    let isShareSheet: Bool

    var body: some View {
        Form {
            if !isShareSheet {
                Section {
                    PDFAddButtons(model: model, contentTypes: [.pdf])
                } footer: {
                    Text("Up to \(PDFToolsEngine.maxItems) PDFs. They stay on this iPhone.", bundle: .module)
                }
            }
            PDFItemsSection(model: model, title: LocalizedStringResource("PDFs in Order", bundle: .module), footer: LocalizedStringResource("Drag to change the order. The merged PDF has every page of each, in this order.", bundle: .module))
            Section {
                LabeledContent(LocalizedStringResource("Total", bundle: .module)) {
                    Text("^[\(model.totals.pages) page](inflect: true)", bundle: .module)
                }
                Button(LocalizedStringResource("Merge PDFs", bundle: .module), systemImage: "doc.on.doc") {
                    let sources = model.pdfItems.map(\.source)
                    model.run(.merge) { folder, progress in
                        let result = try PDFProcessor.merge(sources, into: folder, progress: progress)
                        return ([PDFWorkModel.Output(result)], [:])
                    }
                }
                .disabled(model.pdfItems.count < 2 || !model.allReady || model.isWorking)
            } footer: {
                if model.pdfItems.count < 2 { Text("Add at least two PDFs.", bundle: .module) }
            }
            PDFResultsSection(model: model, operation: .merge)
        }
        .navigationTitle(LocalizedStringResource("Merge PDFs", bundle: .module))
        .onChange(of: model.items.map(\.id)) { model.invalidateOutputs() }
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

    var body: some View {
        Form {
            if !isShareSheet {
                Section {
                    PDFAddButtons(model: model, contentTypes: [.pdf])
                }
            }
            PDFItemsSection(model: model, title: LocalizedStringResource("PDFs", bundle: .module), allowsReorder: false)
            Section {
                Toggle(LocalizedStringResource("Flatten Pages to Images", bundle: .module), isOn: $model.compression.flattensPages)
            } footer: {
                Text(rasterize
                    ? "Each page becomes a 150 dpi image. Files of scans get smaller, but text can no longer be selected, searched or read aloud."
                    : "Images in the PDF are saved as JPEG at a resolution for screens. Text, drawings and links stay as they are; the bookmarks list is not kept.")
            }
            Section {
                if runsAsJob {
                    Button(LocalizedStringResource("Compress in Jobs", bundle: .module), systemImage: "tray.and.arrow.down") {
                        Task { await sendToJobs() }
                    }
                    .disabled(!model.allReady || jobOutcome != nil)
                } else {
                    Button(LocalizedStringResource("Compress", bundle: .module), systemImage: "arrow.down.right.and.arrow.up.left") {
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
                    .disabled(!model.allReady || model.isWorking)
                }
                if let jobOutcome {
                    Label(jobMessage(jobOutcome), systemImage: "checkmark.circle")
                }
                if let jobError = model.compression.jobError {
                    Label(jobError, systemImage: "exclamationmark.triangle")
                }
            } footer: {
                if runsAsJob {
                    Text("These PDFs are large (\(PDFProcessor.jobThresholdBytes / 1_000_000) MB or \(PDFProcessor.jobThresholdPages) pages and up), so they are compressed as a job. The result appears in the Jobs tab.", bundle: .module)
                }
            }
            PDFResultsSection(model: model, operation: .compress)
        }
        .navigationTitle(LocalizedStringResource("Compress PDF", bundle: .module))
        .onChange(of: rasterize) { model.invalidateOutputs() }
        .onChange(of: model.items.map(\.id)) {
            model.invalidateOutputs()
            model.compression.jobOutcome = nil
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

    private func jobMessage(_ outcome: PDFJobs.Outcome) -> String {
        switch outcome {
        case .queued:
            String(localized: "Compressing in the Jobs tab.", bundle: .module)
        case .handedOff(.notificationPosted):
            String(localized: "Ready to finish in Penknife. Tap the notification, or open Penknife; the result will be in the Jobs tab.", bundle: .module)
        case .handedOff(.openAppToFinish):
            String(localized: "Open Penknife to finish. The job waits in the Jobs tab.", bundle: .module)
        }
    }
}

// MARK: - PDF to images

/// PDF to Images: every page as a PNG or JPEG at a chosen resolution.
struct PDFToImagesScreen: View {
    @State var model: PDFWorkModel
    let isShareSheet: Bool

    @State private var options = PDFToolsStore.value(PDFToolsSettings.toImagesKey)

    var body: some View {
        Form {
            if !isShareSheet {
                Section {
                    PDFAddButtons(model: model, contentTypes: [.pdf])
                }
            }
            PDFItemsSection(model: model, title: LocalizedStringResource("PDFs", bundle: .module), allowsReorder: false)
            Section {
                Picker(LocalizedStringResource("Format", bundle: .module), selection: $options.format) {
                    Text("PNG", bundle: .module).tag(PDFToImagesOptions.Format.png)
                    Text("JPEG", bundle: .module).tag(PDFToImagesOptions.Format.jpeg)
                }
                Picker(LocalizedStringResource("Resolution", bundle: .module), selection: $options.dpi) {
                    ForEach(PDFToImagesOptions.resolutions, id: \.self) { dpi in
                        Text("\(dpi) dpi", bundle: .module).tag(dpi)
                    }
                }
            } footer: {
                Text("PNG keeps text sharp; JPEG files are smaller. 150 dpi suits screens, 300 dpi printing. Very large pages are limited to 16 megapixels.", bundle: .module)
            }
            Section {
                Button(LocalizedStringResource("Convert to Images", bundle: .module), systemImage: "photo.on.rectangle") {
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
                .disabled(!model.allReady || model.isWorking)
            }
            PDFResultsSection(model: model, operation: .toImages)
        }
        .navigationTitle(LocalizedStringResource("PDF to Images", bundle: .module))
        .onChange(of: options) {
            PDFToolsStore.set(options, PDFToolsSettings.toImagesKey)
            model.invalidateOutputs()
        }
        .onChange(of: model.items.map(\.id)) { model.invalidateOutputs() }
    }
}

// MARK: - Images to PDF

/// Images to PDF: one page per image, on paper or at the image's size.
struct ImagesToPDFScreen: View {
    @State var model: PDFWorkModel
    let isShareSheet: Bool

    @State private var options = PDFToolsStore.value(PDFToolsSettings.imagesToPDFKey)
    @State private var pickerItems: [PhotosPickerItem] = []

    var body: some View {
        Form {
            if !isShareSheet {
                Section {
                    PhotosPicker(selection: $pickerItems, maxSelectionCount: max(1, model.remainingCapacity), matching: .images, preferredItemEncoding: .current) {
                        Label(LocalizedStringResource("Choose Photos", bundle: .module), systemImage: "photo.on.rectangle")
                    }
                    .disabled(model.remainingCapacity == 0)
                    PDFAddButtons(model: model, contentTypes: [.image])
                } footer: {
                    Text("Up to \(PDFToolsEngine.maxItems) images, one per page.", bundle: .module)
                }
            }
            PDFItemsSection(model: model, title: LocalizedStringResource("Pages in Order", bundle: .module), footer: LocalizedStringResource("Drag to change the order.", bundle: .module))
            Section {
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
            } footer: {
                Text(options.pageSize == .fitImage
                    ? "Each page is the size of its image. Photos are turned upright."
                    : "Landscape images get landscape pages. Photos are turned upright and fitted inside the margins.")
            }
            Section {
                Button(LocalizedStringResource("Create PDF", bundle: .module), systemImage: "doc.badge.plus") {
                    let images = model.imageItems.map(\.file)
                    let settings = options
                    model.run(.imagesToPDF) { folder, progress in
                        let result = try PDFProcessor.imagesToPDF(images, options: settings, into: folder, progress: progress)
                        return ([PDFWorkModel.Output(result)], [:])
                    }
                }
                .disabled(model.imageItems.isEmpty || model.isWorking)
            }
            PDFResultsSection(model: model, operation: .imagesToPDF)
        }
        .navigationTitle(LocalizedStringResource("Images to PDF", bundle: .module))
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
