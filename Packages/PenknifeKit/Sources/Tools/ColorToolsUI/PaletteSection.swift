import ColorTools
import SwiftUI

/// The saved palette: tap a color to use it, swipe to delete, and use
/// Edit to reorder.
struct PaletteSection: View {
    @Binding var palette: [SavedColor]
    let onSelect: (ColorValue) -> Void

    var body: some View {
        Section {
            if palette.isEmpty {
                Text("Saved colors appear here.", bundle: .module)
                    .foregroundStyle(.secondary)
            }
            ForEach(palette) { saved in
                let description = ColorDescription(saved.color)
                Button {
                    onSelect(saved.color)
                } label: {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(saved.color.swiftUIColor)
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
                            .frame(width: 32, height: 32)
                            .accessibilityHidden(true)
                        Text(description.hex)
                            .monospaced()
                        if saved.color.space == .displayP3 {
                            Text("P3", bundle: .module)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .foregroundStyle(.primary)
                .accessibilityLabel(LocalizedStringResource("Use \(description.hex)\(saved.color.space == .displayP3 ? ", Display P3" : "")", bundle: .module))
            }
            .onDelete { offsets in
                palette = Palette.removing(at: offsets, from: palette)
            }
            .onMove { offsets, destination in
                palette = Palette.moving(from: offsets, to: destination, in: palette)
            }
        } header: {
            HStack {
                Text("Palette", bundle: .module)
                Spacer()
                if !palette.isEmpty {
                    EditButton()
                }
            }
        } footer: {
            Text("Up to \(ColorPickerSettings.maxPaletteColors) colors, kept on this iPhone.", bundle: .module)
        }
    }
}
