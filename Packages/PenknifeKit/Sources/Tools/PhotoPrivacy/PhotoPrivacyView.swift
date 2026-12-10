import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import PenknifeCore
import PenknifeUI
import PhotoMetadata

/// The in-app Photo Privacy screen: choose up to 10 photos, see what each
/// one reveals, and share copies without that information.
///
/// Photos are copied into a scratch folder owned by the screen's model.
/// Switching tabs or going to the background keeps them; closing the
/// screen releases the model, which deletes the folder. The originals in
/// the photo library or Files are never changed or deleted.
@MainActor
public struct PhotoPrivacyView: View {
    public init() {}

    /// Takes the model from the scene's tool sessions, so folding or
    /// unfolding, which rebuilds the screen, keeps the photos and their
    /// cleaned copies. Without a session store it owns its own model.
    public var body: some View {
        ToolSessionReader(id: PhotoPrivacyEngine.descriptor.id, make: { PhotoPrivacyModel() }) { model in
            PhotoPrivacyScreen(model: model)
        }
    }
}

/// The Photo Privacy screen for one model.
struct PhotoPrivacyScreen: View {
    @Bindable var model: PhotoPrivacyModel
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var isShowingFileImporter = false
    @Environment(\.openURL) private var openURL

    init(model: PhotoPrivacyModel) {
        self.model = model
    }

    public var body: some View {
        Form {
            Section {
                StripModePicker(mode: $model.mode)
            } footer: {
                if let summary = model.mode.summary {
                    Text(summary)
                }
            }

            addSection

            if !model.items.isEmpty {
                Section {
                    ForEach(model.items) { item in
                        PhotoPrivacyItemRow(
                            item: item,
                            isCleaning: model.isCleaning,
                            saveOutcome: item.result.flatMap { model.saver.outcomes[$0.outputURL] }
                        )
                    }
                    .onDelete { offsets in
                        for item in offsets.map({ model.items[$0] }) {
                            model.remove(item)
                        }
                    }
                } header: {
                    Text("Photos", bundle: .module)
                } footer: {
                    Text("Only copies are cleaned; originals keep their metadata.", bundle: .module)
                }

                actionsSection
            }
        }
        .navigationTitle(Text(PhotoPrivacyEngine.descriptor.title))
        // Save to Photos is the one primary action, pinned above the tab
        // bar. It saves the cleaned copies, never the originals.
        .primaryActionBar(isShareSheet: false) {
            if !model.items.isEmpty {
                Button {
                    // The model saves and records whether every copy made it.
                    Task { await model.saveToPhotos() }
                } label: {
                    Label(LocalizedStringResource("Save to Photos", bundle: .module), systemImage: "square.and.arrow.down")
                }
                .disabled(!model.allCleaned || model.saver.isSaving)
            }
        }
        // Share only. Clearing the screen is Start Over, the last row of
        // the actions section.
        .resultToolbar(isShareSheet: false) {
            if !model.items.isEmpty {
                ShareLink(items: model.cleanedFiles) {
                    Label(LocalizedStringResource("Share Clean Copies", bundle: .module), systemImage: "square.and.arrow.up")
                }
                .disabled(!model.allCleaned)
            }
        }
        .fileImporter(
            isPresented: $isShowingFileImporter,
            allowedContentTypes: [.image],
            allowsMultipleSelection: true
        ) { result in
            Task { await importFromFiles(result) }
        }
        #if DEBUG
        // UI tests: start with a generated photo (Debug builds only).
        .task {
            if PhotoPrivacyFixture.isRequested, model.items.isEmpty, let file = try? PhotoPrivacyFixture.write() {
                await model.importFiles([file])
            }
        }
        #endif
        .onChange(of: pickerItems) {
            Task { await importPickedPhotos() }
        }
        // Clean again whenever the photos or the mode change.
        .task(id: model.cleaningKey) {
            await model.clean()
        }
        // New photos or a new mode replace the cleaned copies; the model
        // forgets the earlier save outcomes itself when it discards them
        // (invalidateResults).
        // No cleanup in onDisappear: it also runs when the user switches
        // tabs. The model deletes its scratch folder when it is released.
    }

    // MARK: - Adding photos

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

            // While photos arrive and are copied: the shared loading row,
            // named for VoiceOver, as in Image Tools.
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

    /// Loads the picked photos one at a time as files, never as images in
    /// memory, then hands them to the model. Loading shows from the moment
    /// they are picked, and a photo that doesn't arrive is reported rather
    /// than dropped, as in Image Tools.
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
                    // The picker had no file for this photo.
                    failed += 1
                }
            } catch {
                // The transfer failed, e.g. a photo in iCloud that didn't
                // download.
                failed += 1
            }
        }
        // A newer pick replaced this one: delete what arrived and stop.
        guard model.isCurrentTransfer(token) else {
            for file in files { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
            return
        }
        // Only call the import when something arrived, as Image Tools does.
        if !files.isEmpty {
            await model.importFiles(files, removeSourceFolder: true)
        }
        model.transferFinished(token: token, failed: failed, total: picked.count)
    }

    private func importFromFiles(_ result: Result<[URL], any Error>) async {
        guard case .success(let urls) = result else { return }
        await model.importFiles(urls, securityScoped: true)
    }

    // MARK: - Sharing and saving

    private var actionsSection: some View {
        Section {
            if model.saver.isSaving {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(LocalizedStringResource("Saving to Photos", bundle: .module))
            }

            // How many photos were saved and how many were not; each
            // photo's own row shows its outcome too.
            if let summary = model.saver.summary {
                Label(
                    summary.message,
                    systemImage: summary.failed == 0 ? "checkmark.circle" : "exclamationmark.triangle"
                )
            }

            // No access: explain why and offer the app's Settings page,
            // where the Photos permission can be changed.
            if let problem = model.saver.accessProblem {
                Label(problem.message, systemImage: "lock")
                Button(LocalizedStringResource("Open Settings", bundle: .module), systemImage: "gear") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
            }

            // The section's last row, once there are cleaned copies and
            // nothing is being imported, cleaned or saved. It asks first
            // when the copies were not all saved to Photos. App only: the
            // share screen is a separate view and has no Start Over.
            if !model.cleanedFiles.isEmpty, !model.isImporting, !model.isCleaning, !model.saver.isSaving {
                StartOverRow(needsConfirmation: model.startOverNeedsConfirmation) {
                    model.startOver()
                }
            }
        }
    }
}

#if DEBUG
#Preview("Empty") {
    NavigationStack {
        PhotoPrivacyView()
    }
}

#Preview("Sample Photos") {
    NavigationStack {
        PhotoPrivacyScreen(model: PhotoPrivacyModel(files: PhotoPrivacyPreviewSamples.files()))
    }
}
#endif
