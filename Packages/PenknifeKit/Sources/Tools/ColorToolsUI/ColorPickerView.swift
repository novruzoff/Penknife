import ColorTools
import PenknifeCore
import PenknifeUI
import PhotosUI
import SwiftUI

/// The in-app Color Picker: pick from a photo or enter a color, read it in
/// every format, check contrast and keep a palette.
@MainActor
public struct ColorPickerView: View {
    @Environment(ObservableSettings.self) private var settings
    @State private var model = ColorPickerModel()
    @State private var pickerItem: PhotosPickerItem?
    @State private var isShowingFileImporter = false
    @State private var entry = ""
    @State private var entryProblem: String?
    @State private var hasLoadedSettings = false

    public init() {}

    /// A binding to one stored setting.
    private func binding<V>(_ key: SettingKey<V>) -> Binding<V> {
        Binding(get: { settings[key] }, set: { settings[key] = $0 })
    }

    public var body: some View {
        Form {
            photoSection
            entrySection
            ColorValuesSection(description: model.description)

            Section {
                Button("Save to Palette", systemImage: "plus.circle") {
                    settings[ColorPickerSettings.paletteKey] = Palette.adding(model.color, to: settings[ColorPickerSettings.paletteKey])
                }
                NavigationLink {
                    ContrastCheckerView(
                        text: binding(ColorPickerSettings.contrastTextKey),
                        background: binding(ColorPickerSettings.contrastBackgroundKey),
                        current: model.color
                    )
                } label: {
                    Label("Contrast Checker", systemImage: "circle.lefthalf.filled")
                }
            }

            PaletteSection(palette: binding(ColorPickerSettings.paletteKey)) { color in
                model.setColor(color)
            }
        }
        .navigationTitle(Text(ColorPickerEngine.descriptor.title))
        .fileImporter(isPresented: $isShowingFileImporter, allowedContentTypes: [.image]) { result in
            guard case .success(let url) = result else { return }
            Task { await model.importFile(url, securityScoped: true) }
        }
        .onChange(of: pickerItem) {
            guard let item = pickerItem else { return }
            pickerItem = nil
            Task {
                if let file = try? await item.loadTransferable(type: PickedImageFile.self) {
                    await model.importFile(file.url, removeSourceFolder: true)
                }
            }
        }
        .task {
            guard !hasLoadedSettings else { return }
            hasLoadedSettings = true
            model.averages = settings[ColorPickerSettings.averageKey]
        }
        .onChange(of: model.averages) {
            settings[ColorPickerSettings.averageKey] = model.averages
        }
        // No cleanup in onDisappear, which also runs on tab switches; the
        // model deletes its photo copy when it is released.
    }

    // MARK: - Photo

    private var photoSection: some View {
        Section {
            PhotosPicker(selection: $pickerItem, matching: .images, preferredItemEncoding: .current) {
                Label("Choose Photo", systemImage: "photo")
            }
            Button {
                isShowingFileImporter = true
            } label: {
                Label("Choose from Files", systemImage: "folder")
            }

            if model.isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Loading photo")
            }
            if let message = model.message {
                Label(message, systemImage: "exclamationmark.triangle")
            }
            if let sampler = model.sampler {
                ColorSamplerArea(model: model, sampler: sampler)
                Button("Remove Photo", systemImage: "xmark.circle", role: .destructive) {
                    model.clearPhoto()
                }
            }
        } header: {
            Text("Pick from a Photo")
        } footer: {
            if model.sampler != nil {
                Text("Tap or drag on the photo. The photo stays on this iPhone.")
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
                Text("Color")
            }
            TextField("HEX, RGB or HSL", text: $entry)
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
            Text("Enter a Color")
        } footer: {
            Text("For example #FF8800, #F80, rgb(255, 136, 0) or hsl(32, 100%, 50%).")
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
            colorName: model.description.hex,
            onPick: { model.sample(at: $0) },
            onNudge: { model.nudge(dx: $0, dy: $1) }
        )
        Toggle("Average 3 × 3 Pixels", isOn: $model.averages)
        if sampler.scale < 1 {
            Label("This photo is large, so colors are read from a copy at \(String(sampler.width)) × \(String(sampler.height)) px, where each pixel blends several original ones.", systemImage: "info.circle")
                .font(.footnote)
        }
        if let original = sampler.convertedFrom {
            Label("This photo uses \(original), so its colors were converted to Display P3.", systemImage: "info.circle")
                .font(.footnote)
        }
    }
}
