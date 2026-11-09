import ColorTools
import PenknifeCore
import PenknifeUI
import SwiftUI

/// Color Picker in the share sheet: pick a color from the shared image,
/// copy its values, and save it to the palette shared with the app.
///
/// The photo is read where it is, never copied. Large photos are decoded at
/// a reduction that fits ``PixelSampler/shareSheetMaxPixels``, to stay
/// within the extension's memory.
@MainActor
public struct ColorPickerShareView: View {
    @State private var model = ColorPickerModel(maxPixels: PixelSampler.shareSheetMaxPixels)
    /// The palette shared with the app; the store isn't observable, so the
    /// screen keeps its own copy to show Add to Palette's state.
    @State private var palette: [SavedColor]
    private let file: URL?
    private let store: SettingsStore?
    private let onDone: () -> Void

    public init(inputs: [ToolInput], onDone: @escaping () -> Void) {
        if inputs.count == 1, case .imageFile(let url)? = inputs.first {
            file = url
        } else {
            file = nil
        }
        let store = try? SettingsStore.appGroup()
        self.store = store
        _palette = State(initialValue: store?.value(for: ColorPickerSettings.paletteKey) ?? [])
        self.onDone = onDone
    }

    public var body: some View {
        Form {
            if file == nil {
                ContentUnavailableView(
                    LocalizedStringResource("No Image", bundle: .module),
                    systemImage: "photo"
                )
            } else {
                Section {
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
                    }
                }

                ColorValuesSection(
                    description: model.description,
                    live: model.isDragging ? model.liveDescription : nil,
                    isInPalette: model.isInPalette(palette),
                    onAddToPalette: store.map { store in
                        {
                            let updated = Palette.adding(model.color, to: store.value(for: ColorPickerSettings.paletteKey))
                            store.set(updated, for: ColorPickerSettings.paletteKey)
                            palette = updated
                        }
                    }
                )
            }
        }
        // The photo or code inside keeps clear of a fold, measured on the
        // form itself so scrolling never changes it.
        .measuresFoldForContent()
        .navigationTitle(Text(ColorPickerEngine.descriptor.title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(overflowing: .last) {
            ToolbarItem(placement: .confirmationAction) {
                Button(LocalizedStringResource("Done", bundle: .module), action: onDone)
            }
        }
        .task {
            guard let file, model.sampler == nil, !model.isLoading else { return }
            if let store { model.averages = store.value(for: ColorPickerSettings.averageKey) }
            await model.loadFile(file)
        }
    }
}
