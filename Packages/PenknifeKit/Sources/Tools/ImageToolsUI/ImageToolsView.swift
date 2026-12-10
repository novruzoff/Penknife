import ImageTools
import PenknifeCore
import PenknifeUI
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// The in-app Image Tools screen: choose up to 10 images, pick a format,
/// size and compression, and share or save the converted copies.
///
/// Options are saved under ``ImageToolsSettings/optionsKey``. Copies are
/// written to the model's scratch folder, which survives tab switches and
/// is deleted when the screen is closed. Originals are never changed.
///
/// The model comes from the scene's tool sessions
/// so folding or unfolding, which rebuilds the screen, keeps its photos,
/// options and results. Without a session store it owns its own model.
@MainActor
public struct ImageToolsView: View {
    public init() {}

    public var body: some View {
        ToolSessionReader(id: ImageToolsEngine.descriptor.id, make: { ImageToolsModel() }) { model in
            ImageToolsScreen(model: model)
        }
    }
}

/// The Image Tools screen; its model comes from the tool's session (see
/// ``ImageToolsView``), so it survives the screen being created again.
struct ImageToolsScreen: View {
    @Environment(ObservableSettings.self) private var settings
    @Environment(\.openURL) private var openURL
    @Bindable var model: ImageToolsModel
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var isShowingFileImporter = false
    @State private var isShowingExporter = false
    /// Whether the saved options were loaded into the model yet.
    @State private var hasLoadedOptions = false

    init(model: ImageToolsModel) {
        self.model = model
    }

    public var body: some View {
        Form {
            addSection

            ImageToolsOptionsSections(options: $model.options, targetSizeLimit: model.largestInputBytes, onQualityEditingChanged: model.qualityEditingChanged)

            if !model.items.isEmpty {
                Section {
                    ForEach(model.items) { item in
                        ImageToolsItemRow(
                            item: item,
                            isProcessing: model.isProcessing,
                            compression: model.options.compression,
                            saveOutcome: item.result.flatMap { model.saver.outcomes[$0.outputURL] }
                        )
                    }
                    .onDelete { offsets in
                        for item in offsets.map({ model.items[$0] }) {
                            model.remove(item)
                        }
                    }
                    if ImageToolsRowLines.showsTotal(itemCount: model.items.count), let totals = model.shownTotals {
                        ImageToolsTotalsRow(original: totals.original, output: totals.output, isUpdating: totals.isUpdating)
                    }
                } header: {
                    ImageToolsImagesHeader(isUpdating: model.isUpdating)
                }

                actionsSection
            }
        }
        .navigationTitle(Text(ImageToolsEngine.descriptor.title))
        // Save to Photos is the one primary action, pinned above the tab bar.
        .primaryActionBar(isShareSheet: false) {
            if !model.items.isEmpty {
                Button {
                    // The model saves and records whether every copy made it.
                    Task { await model.saveToPhotos() }
                } label: {
                    Label(LocalizedStringResource("Save to Photos", bundle: .module), systemImage: "square.and.arrow.down")
                }
                .disabled(!model.allProcessed || model.saver.isSaving)
            }
        }
        // Share and Save to Files. Clearing the screen is Start Over, the
        // last row of the actions section, so there is no More menu.
        .resultToolbar(isShareSheet: false) {
            if !model.items.isEmpty {
                ShareLink(items: model.outputFiles) {
                    Label(LocalizedStringResource("Share", bundle: .module), systemImage: "square.and.arrow.up")
                }
                .disabled(!model.allProcessed)
                Button {
                    isShowingExporter = true
                } label: {
                    Label(LocalizedStringResource("Save to Files", bundle: .module), systemImage: "folder.badge.plus")
                }
                .disabled(!model.allProcessed)
            }
        }
        .fileImporter(isPresented: $isShowingFileImporter, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            Task { await importFromFiles(result) }
        }
        .saveToFiles(
            ExportedFile.files(model.outputFiles, fallbackStem: String(localized: "Penknife Image", bundle: .module)),
            isPresented: $isShowingExporter,
            onCompletion: { result in
                // The model keeps the message and whether the copies were
                // saved, so both survive a width change.
                model.recordFilesExport(result)
            }
        )
        .onChange(of: pickerItems) {
            Task { await importPickedPhotos() }
        }
        // Load the saved options once, then save every change.
        .task {
            guard !hasLoadedOptions else { return }
            hasLoadedOptions = true
            model.options = settings[ImageToolsSettings.optionsKey].sanitized
            #if DEBUG
            // UI tests: start with generated photos (Debug builds only).
            if ImageToolsFixture.isRequested, model.items.isEmpty, let files = try? ImageToolsFixture.write() {
                await model.importFiles(files)
            }
            #endif
        }
        .onChange(of: model.options) {
            settings[ImageToolsSettings.optionsKey] = model.options
        }
        // Convert again whenever the images or options change; the model
        // keeps runs from overlapping and waits for a quality drag to settle.
        .task(id: model.runKey) {
            await model.process()
        }
        // New inputs replace the copies; the model forgets the earlier
        // save outcomes itself when it discards them (invalidateResults).
        // No cleanup in onDisappear: it also runs on tab switches. The model
        // deletes its scratch folder when it is released.
    }

    // MARK: - Adding images

    private var addSection: some View {
        Section {
            PhotosPicker(
                selection: $pickerItems,
                maxSelectionCount: max(1, model.remainingCapacity),
                matching: .images,
                preferredItemEncoding: .current
            ) {
                Label(LocalizedStringResource("Choose Photos", bundle: .module), systemImage: "photo.on.rectangle")
            }
            .disabled(model.remainingCapacity == 0 || model.isImporting)

            Button {
                isShowingFileImporter = true
            } label: {
                Label(LocalizedStringResource("Choose from Files", bundle: .module), systemImage: "folder")
            }
            .disabled(model.remainingCapacity == 0 || model.isImporting)

            if model.isImporting {
                LoadingRow(LocalizedStringResource("Importing", bundle: .module))
            }
            // An import problem, styled by its severity: a red error when
            // nothing was added or made, a yellow warning (multicolor
            // triangle, primary text) when something worked with a caveat.
            if let message = model.generalMessage {
                StatusText(message.text, style: message.severity == .error ? .error() : .warning)
            }
        }
    }

    /// Loads the picked photos as files, one at a time, never as images in
    /// memory, then hands them to the model. Loading shows from the moment
    /// they are picked, as in Video Compressor, and a photo that doesn't
    /// arrive is reported rather than dropped.
    private func importPickedPhotos() async {
        let picked = pickerItems
        guard !picked.isEmpty else { return }
        pickerItems = []
        let token = model.beginTransfer()
        var files: [URL] = []
        var failed = 0
        for item in picked {
            do {
                if let file = try await item.loadTransferable(type: PickedImageFile.self) {
                    files.append(file.url)
                } else {
                    failed += 1
                }
            } catch {
                failed += 1
            }
        }
        guard model.isCurrentTransfer(token) else {
            for file in files { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
            return
        }
        if !files.isEmpty {
            await model.importFiles(files, removeSourceFolder: true)
        }
        model.transferFinished(token: token, failed: failed, total: picked.count)
    }

    private func importFromFiles(_ result: Result<[URL], any Error>) async {
        guard case .success(let urls) = result else { return }
        await model.importFiles(urls, securityScoped: true)
    }

    // MARK: - Actions

    private var actionsSection: some View {
        Section {
            if model.saver.isSaving {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(LocalizedStringResource("Saving to Photos", bundle: .module))
            }
            if let summary = model.saver.summary {
                Label(summary.message, systemImage: summary.failed == 0 ? "checkmark.circle" : "exclamationmark.triangle")
            }
            if let problem = model.saver.accessProblem {
                Label(problem.message, systemImage: "lock")
                Button(LocalizedStringResource("Open Settings", bundle: .module), systemImage: "gear") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
            }
            if let exportMessage = model.exportMessage {
                Label(exportMessage, systemImage: "folder")
            }
            // The section's last row, once there are copies and nothing is
            // being imported, converted or saved. It asks first when the
            // copies were not saved to Photos or Files. App only: the share
            // screen is a separate view and has no Start Over.
            if !model.outputFiles.isEmpty, !model.isImporting, !model.isProcessing, !model.saver.isSaving {
                StartOverRow(needsConfirmation: model.startOverNeedsConfirmation) {
                    model.startOver()
                }
            }
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        ImageToolsView()
    }
    .environment(ObservableSettings(store: SettingsStore(defaults: UserDefaults(suiteName: "penknife.previews.imageTools")!)))
}
#endif
