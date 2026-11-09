import ColorTools
import PenknifeUI
import SwiftUI

/// The color: a header row with the swatch, its HEX value (copyable), its
/// color space and whether it fits in sRGB, and an Add to Palette button;
/// then RGB, HSL, HSB, OKLCH and Display P3, each copyable, and SwiftUI and
/// UIKit snippets.
///
/// Every row is always there and the footer never changes, so picking a
/// new color while dragging changes values, never the layout: rows that
/// came and went with each sample made the form jump. Values use the system
/// font with fixed-width digits, so numbers don't shift as they change.
///
/// While a press-and-drag moves the point, `live` follows the finger and
/// only the header row (swatch, HEX, color space) is redrawn; the value and
/// code rows read `description`, which changes when the drag ends, and are
/// `Equatable` views, so SwiftUI skips them until then.
struct ColorValuesSection: View {
    let description: ColorDescription
    /// The color under the finger during a drag; `nil` shows `description`.
    var live: ColorDescription?
    /// Whether the color is already in the palette; the button then shows
    /// it as added and is disabled.
    var isInPalette = false
    /// Adds the color to the palette; `nil` hides the button.
    var onAddToPalette: (() -> Void)?

    var body: some View {
        Section {
            ColorHeaderRow(description: live ?? description, isInPalette: isInPalette, onAddToPalette: onAddToPalette)
            ColorValueRows(description: description)
                .equatable()
        } header: {
            Text("Values", bundle: .module)
        }

        Section {
            ColorCodeRows(description: description)
                .equatable()
        } header: {
            Text("Code", bundle: .module)
        }
    }
}

/// The swatch, the HEX value with its copy icon, the color space under it,
/// and Add to Palette.
private struct ColorHeaderRow: View {
    let description: ColorDescription
    let isInPalette: Bool
    let onAddToPalette: (() -> Void)?
    /// Counts adds, to play a light haptic on each.
    @State private var adds = 0

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(description.color.swiftUIColor)
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
                    .frame(width: 56, height: 56)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(description.hex)
                        .font(.title2)
                        .monospacedDigit()
                        .textSelection(.enabled)
                    Text(spaceLine)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .frame(maxWidth: .infinity, alignment: .leading)

            CopyButton(text: description.hex, accessibilityLabel: LocalizedStringResource("Copy HEX", bundle: .module))
            if let onAddToPalette {
                Button {
                    onAddToPalette()
                    adds += 1
                } label: {
                    if isInPalette {
                        Label(LocalizedStringResource("Added to Palette", bundle: .module), systemImage: "checkmark.circle.fill")
                    } else {
                        Label(LocalizedStringResource("Add to Palette", bundle: .module), systemImage: "plus.circle")
                    }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .disabled(isInPalette)
                .sensoryFeedback(.impact(weight: .light), trigger: adds)
            }
        }
    }

    /// "sRGB", "Display P3, fits in sRGB" or "Display P3, outside sRGB".
    private var spaceLine: String {
        guard description.color.space == .displayP3 else { return "sRGB" }
        return description.isOutsideSRGB
            ? String(localized: "Display P3, outside sRGB", bundle: .module)
            : String(localized: "Display P3, fits in sRGB", bundle: .module)
    }
}

/// RGB, HSL, HSB, OKLCH and Display P3, each with its copy icon.
private struct ColorValueRows: View, Equatable {
    let description: ColorDescription

    var body: some View {
        valueRow(LocalizedStringResource("RGB", bundle: .module), description.rgb)
        valueRow(LocalizedStringResource("HSL", bundle: .module), description.hsl)
        valueRow(LocalizedStringResource("HSB", bundle: .module), description.hsb)
        valueRow(LocalizedStringResource("OKLCH", bundle: .module), description.oklch)
        valueRow(LocalizedStringResource("Display P3", bundle: .module), description.displayP3)
    }

    private func valueRow(_ title: LocalizedStringResource, _ value: String) -> some View {
        CopyableRow(CopyButton(text: value, accessibilityLabel: LocalizedStringResource("Copy \(String(localized: title))", bundle: .module))) {
            LabeledContent(title) {
                Text(value)
                    .monospacedDigit()
                    .textSelection(.enabled)
            }
        }
    }
}

/// The SwiftUI and UIKit snippets, each with its copy icon.
private struct ColorCodeRows: View, Equatable {
    let description: ColorDescription

    var body: some View {
        snippetRow(LocalizedStringResource("SwiftUI", bundle: .module), description.swiftUISnippet)
        snippetRow(LocalizedStringResource("UIKit", bundle: .module), description.uiColorSnippet)
    }

    private func snippetRow(_ title: LocalizedStringResource, _ code: String) -> some View {
        CopyableRow(CopyButton(text: code, accessibilityLabel: LocalizedStringResource("Copy \(String(localized: title)) code", bundle: .module))) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(code)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
