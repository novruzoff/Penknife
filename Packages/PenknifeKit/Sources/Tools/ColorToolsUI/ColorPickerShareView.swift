import ColorTools
import PenknifeCore
import PenknifeUI
import SwiftUI

/// Color Picker in the share sheet: pick a color from the shared image,
/// copy its values, and save it to the palette shared with the app.
///
/// The photo is read where it is, never copied. Large photos are decoded at
/// a reduction that fits ``PixelSampler/shareExtensionMaxPixels``, to stay
/// within the extension's memory.
@MainActor
public struct ColorPickerShareView: View {
    @State private var model = ColorPickerModel(maxPixels: PixelSampler.shareExtensionMaxPixels)
    @State private var savedMessage: String?
    private let file: URL?
    private let store: SettingsStore?
    private let onDone: () -> Void

    public init(inputs: [ToolInput], onDone: @escaping () -> Void) {
        if inputs.count == 1, case .imageFile(let url)? = inputs.first {
            file = url
        } else {
            file = nil
        }
        store = try? SettingsStore.appGroup()
        self.onDone = onDone
    }

    public var body: some View {
        Form {
            if file == nil {
                ContentUnavailableView(
                    LocalizedStringResource("No Image", bundle: .module),
                    systemImage: "photo",
                    description: Text("Color Picker can use one shared image.", bundle: .module)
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
                } footer: {
                    Text("Tap the photo to pick a color, or touch and hold, then drag, to use the magnifier.", bundle: .module)
                }

                ColorValuesSection(description: model.description)

                if let store {
                    Section {
                        Button(LocalizedStringResource("Save to Palette", bundle: .module), systemImage: "plus.circle") {
                            store.set(Palette.adding(model.color, to: store.value(for: ColorPickerSettings.paletteKey)), for: ColorPickerSettings.paletteKey)
                            savedMessage = String(localized: "Saved. The palette is in Color Picker in the Penknife app.", bundle: .module)
                        }
                        if let savedMessage {
                            Label(savedMessage, systemImage: "checkmark.circle")
                        }
                    }
                }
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
