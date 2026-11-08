import ColorTools
import PenknifeCore
import PenknifeUI
import PhotosUI
import SwiftUI

/// The in-app Color Picker: pick from a photo or enter a color, read it in
/// every format, check contrast and keep a palette.
///
/// The model comes from the scene's tool sessions
/// so folding or unfolding, which rebuilds the screen, keeps its photos,
/// options and results. Without a session store it owns its own model.
@MainActor
public struct ColorPickerView: View {
    public init() {}

    public var body: some View {
        ToolSessionReader(id: ColorPickerEngine.descriptor.id, make: { ColorPickerModel() }) { model in
            ColorPickerScreen(model: model)
        }
    }
}

/// The Color Picker screen; its model comes from the tool's session (see
/// ``ColorPickerView``), so it survives the screen being created again.
struct ColorPickerScreen: View {
    @Environment(ObservableSettings.self) private var settings
    @Bindable var model: ColorPickerModel
    @State private var pickerItem: PhotosPickerItem?
    @State private var isShowingFileImporter = false
    @State private var entry = ""
    @State private var entryProblem: String?
    @State private var hasLoadedSettings = false

    init(model: ColorPickerModel) {
        self.model = model
    }

    /// A binding to one stored setting.
    private func binding<V>(_ key: SettingKey<V>) -> Binding<V> {
        Binding(get: { settings[key] }, set: { settings[key] = $0 })
    }

    public var body: some View {
        Form {
            photoSection
            entrySection
            ColorValuesSection(description: model.description, live: model.isDragging ? model.liveDescription : nil) {
                settings[ColorPickerSettings.paletteKey] = Palette.adding(model.color, to: settings[ColorPickerSettings.paletteKey])
            }

            Section {
                NavigationLink {
                    ContrastCheckerView(
                        text: binding(ColorPickerSettings.contrastTextKey),
                        background: binding(ColorPickerSettings.contrastBackgroundKey),
                        current: model.color
                    )
                } label: {
                    Label(LocalizedStringResource("Contrast Checker", bundle: .module), systemImage: "circle.lefthalf.filled")
                }
            }

            PaletteSection(palette: binding(ColorPickerSettings.paletteKey)) { color in
                model.setColor(color)
            }
        }
        // The photo or code inside keeps clear of a fold, measured on the
        // form itself so scrolling never changes it.
        .measuresFoldForContent()
        .navigationTitle(Text(ColorPickerEngine.descriptor.title))
        .fileImporter(isPresented: $isShowingFileImporter, allowedContentTypes: [.image]) { result in
            guard case .success(let url) = result else { return }
            Task { await model.importFile(url, securityScoped: true) }
        }
        .onChange(of: pickerItem) {
            guard let item = pickerItem else { return }
            pickerItem = nil
            // Loading shows at once: an iCloud photo can take a while to
            // arrive. A failed transfer says so instead of doing nothing.
            let token = model.beginTransfer()
            Task {
                do {
                    guard let file = try await item.loadTransferable(type: PickedImageFile.self) else {
                        model.transferFailed(Self.transferFailure, token: token)
                        return
                    }
                    guard model.isCurrentTransfer(token) else {
                        try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent())
                        return
                    }
                    await model.importFile(file.url, removeSourceFolder: true)
                } catch {
                    model.transferFailed(Self.transferFailure, token: token)
                }
            }
        }
        .task {
            guard !hasLoadedSettings else { return }
            hasLoadedSettings = true
            model.averages = settings[ColorPickerSettings.averageKey]
            #if DEBUG
            // UI tests: start with a generated photo (Debug builds only).
            if ColorPickerFixture.isRequested, model.sampler == nil, let file = try? ColorPickerFixture.write() {
                await model.importFile(file, removeSourceFolder: true)
            }
            #endif
        }
        .onChange(of: model.averages) {
            settings[ColorPickerSettings.averageKey] = model.averages
        }
        // No cleanup in onDisappear, which also runs on tab switches; the
        // model deletes its photo copy when it is released.
    }

    // MARK: - Photo

    /// Shown when the photo picker can't hand over the chosen photo.
    private static var transferFailure: String {
        String(localized: "The photo couldn't be loaded. Try again, or choose it from Files.", bundle: .module)
    }

    private var photoSection: some View {
        Section {
            PhotosPicker(selection: $pickerItem, matching: .images, preferredItemEncoding: .current) {
                Label(LocalizedStringResource("Choose Photo", bundle: .module), systemImage: "photo")
            }
            Button {
                isShowingFileImporter = true
            } label: {
                Label(LocalizedStringResource("Choose from Files", bundle: .module), systemImage: "folder")
            }

            if model.isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(LocalizedStringResource("Loading photo", bundle: .module))
            }
            if let message = model.message {
                Label(message, systemImage: "exclamationmark.triangle")
            }
            if let sampler = model.sampler {
                ColorSamplerArea(model: model, sampler: sampler)
                Button(LocalizedStringResource("Remove Photo", bundle: .module), systemImage: "xmark.circle", role: .destructive) {
                    model.clearPhoto()
                }
            }
        } header: {
            Text("Pick from a Photo", bundle: .module)
        } footer: {
            if model.sampler != nil {
                Text("Tap the photo to pick a color, or touch and hold, then drag, to use the magnifier. The photo stays on this iPhone.", bundle: .module)
            }
        }
    }

    // MARK: - Manual entry

    private var entrySection: some View {
        Section {
            ColorPicker(selection: Binding {
                model.color.cgColor
            } set: { newValue in
                if let value = ColorValue(cgColor: newValue) { model.setColor(value) }
            }, supportsOpacity: true) {
                Text("Color", bundle: .module)
            }
            TextField(LocalizedStringResource("HEX, RGB or HSL", bundle: .module), text: $entry)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.done)
                .onSubmit {
                    entryProblem = model.enter(entry)
                    if entryProblem == nil { entry = "" }
                }
            if let entryProblem {
                Label(entryProblem, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
            }
        } header: {
            Text("Enter a Color", bundle: .module)
        } footer: {
            Text("For example #FF8800, #F80, rgb(255, 136, 0) or hsl(32, 100%, 50%).", bundle: .module)
        }
    }
}

/// The photo with its picking controls, shared by the app and share
/// screens.
struct ColorSamplerArea: View {
    @Bindable var model: ColorPickerModel
    let sampler: PixelSampler

    var body: some View {
        PixelSamplerView(
            sampler: sampler,
            samplePoint: model.samplePoint,
            colorName: model.liveDescription.hex,
            isDragging: model.isDragging,
            onPick: { model.sample(at: $0) },
            onDrag: { point in
                model.isDragging = true
                model.sample(at: point)
            },
            onDragEnd: { model.isDragging = false },
            onNudge: { model.nudge(dx: $0, dy: $1) }
        )
        Toggle(LocalizedStringResource("Average 3 × 3 Pixels", bundle: .module), isOn: $model.averages)
        if sampler.scale < 1 {
            Label(LocalizedStringResource("This photo is large, so colors are read from a copy at \(String(sampler.width)) × \(String(sampler.height)) px, where each pixel blends several original ones.", bundle: .module), systemImage: "info.circle")
                .font(.footnote)
        }
        if let original = sampler.convertedFrom {
            Label(LocalizedStringResource("This photo uses \(original), so its colors were converted to Display P3.", bundle: .module), systemImage: "info.circle")
                .font(.footnote)
        }
    }
}
