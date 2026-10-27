import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import PenknifeCore

/// The in-app Photo Privacy screen: choose up to 10 photos, see what each
/// one reveals, and share copies without that information.
///
/// Photos are copied into a scratch folder that is deleted when the screen
/// goes away. The originals in the photo library or Files are never
/// changed or deleted.
@MainActor
public struct PhotoPrivacyView: View {
    @State private var model: PhotoPrivacyModel
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var isShowingFileImporter = false

    public init() {
        _model = State(initialValue: PhotoPrivacyModel())
    }

    /// Creates the screen showing existing files; used by previews.
    init(sampleFiles: [URL]) {
        _model = State(initialValue: PhotoPrivacyModel(files: sampleFiles))
    }

    public var body: some View {
        Form {
            Section {
                StripModePicker(mode: $model.mode)
            } footer: {
                Text(modeFooter)
            }

            addSection

            if !model.items.isEmpty {
                Section("Photos") {
                    ForEach(model.items) { item in
                        PhotoPrivacyItemRow(item: item, isCleaning: model.isCleaning)
                    }
                    .onDelete { offsets in
                        for item in offsets.map({ model.items[$0] }) {
                            model.remove(item)
                        }
                    }
                }

                actionsSection
            }
        }
        .navigationTitle(Text(PhotoPrivacyEngine.descriptor.title))
        .toolbar {
            if !model.items.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Clear All", role: .destructive) {
                        model.tearDown()
                    }
                }
            }
        }
        .fileImporter(
            isPresented: $isShowingFileImporter,
            allowedContentTypes: [.image],
            allowsMultipleSelection: true
        ) { result in
            Task { await importFromFiles(result) }
        }
        .onChange(of: pickerItems) {
            Task { await importPickedPhotos() }
        }
        // Clean again whenever the photos or the mode change.
        .task(id: model.cleaningKey) {
            await model.clean()
        }
        // Delete every copy as soon as the screen goes away.
        .onDisappear {
            model.tearDown()
        }
    }

    private var modeFooter: LocalizedStringKey {
        switch model.mode {
        case .allMetadata:
            "Removes location, camera, lens, date, software and other details. Orientation and colors are kept."
        case .locationOnly:
            "Removes where the photo was taken. Camera and date details are kept."
        }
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
                Label("Choose Photos", systemImage: "photo.on.rectangle")
            }
            .disabled(model.remainingCapacity == 0 || model.isImporting)

            Button {
                isShowingFileImporter = true
            } label: {
                Label("Choose from Files", systemImage: "folder")
            }
            .disabled(model.remainingCapacity == 0 || model.isImporting)

            if model.isImporting {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
            if let message = model.generalMessage {
                Label(message, systemImage: "exclamationmark.triangle")
            }
        } footer: {
            Text("Up to \(PhotoPrivacyEngine.maxImages) images. Live Photos are cleaned as still photos. Everything happens on this device.")
        }
    }

    /// Loads the picked photos one at a time as files, never as images in
    /// memory, then hands them to the model.
    private func importPickedPhotos() async {
        let picked = pickerItems
        guard !picked.isEmpty else { return }
        pickerItems = []

        var files: [URL] = []
        for item in picked {
            if let file = try? await item.loadTransferable(type: PickedImageFile.self) {
                files.append(file.url)
            }
        }
        await model.importFiles(files, removeSourceFolder: true)
    }

    private func importFromFiles(_ result: Result<[URL], any Error>) async {
        guard case .success(let urls) = result else { return }
        await model.importFiles(urls, securityScoped: true)
    }

    // MARK: - Sharing

    private var actionsSection: some View {
        Section {
            ShareLink(items: model.cleanedFiles) {
                Label("Share Clean Copies", systemImage: "square.and.arrow.up")
            }
            .disabled(!model.allCleaned)
        } footer: {
            Text("Penknife shares new, cleaned copies. Your original photos are not changed or deleted.")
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
        PhotoPrivacyView(sampleFiles: PhotoPrivacyPreviewSamples.files())
    }
}
#endif
