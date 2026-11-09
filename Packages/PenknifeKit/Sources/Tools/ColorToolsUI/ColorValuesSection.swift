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
/// RGB, HSL, HSB, OKLCH and Display P3 are each a list row of their own,
/// with standard height and separators, as are the SwiftUI and UIKit
/// snippets.
///
/// While a press-and-drag moves the point, `live` follows the finger and
/// only the header row (swatch, HEX, color space) is redrawn; the value and
/// code rows read `description`, which changes when the drag ends, and are
/// `Equatable` views, so SwiftUI skips them until then. Each row is its own
/// equatable view: one equatable view holding several rows would be a
/// single list row.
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
            ColorValueRow(kind: .rgb, value: description.rgb).equatable()
            ColorValueRow(kind: .hsl, value: description.hsl).equatable()
            ColorValueRow(kind: .hsb, value: description.hsb).equatable()
            ColorValueRow(kind: .oklch, value: description.oklch).equatable()
            ColorValueRow(kind: .displayP3, value: description.displayP3).equatable()
        } header: {
            Text("Values", bundle: .module)
        }

        Section {
            ColorCodeRow(kind: .swiftUI, code: description.swiftUISnippet).equatable()
            ColorCodeRow(kind: .uiKit, code: description.uiColorSnippet).equatable()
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

/// One color value, such as RGB, with its copy icon: one list row. The
/// value sits after the label, or under it when the two don't fit on one
/// line, e.g. at large text sizes.
private struct ColorValueRow: View, Equatable {
    enum Kind {
        case rgb, hsl, hsb, oklch, displayP3

        var title: LocalizedStringResource {
            switch self {
            case .rgb: LocalizedStringResource("RGB", bundle: .module)
            case .hsl: LocalizedStringResource("HSL", bundle: .module)
            case .hsb: LocalizedStringResource("HSB", bundle: .module)
            case .oklch: LocalizedStringResource("OKLCH", bundle: .module)
            case .displayP3: LocalizedStringResource("Display P3", bundle: .module)
            }
        }
    }

    let kind: Kind
    let value: String

    var body: some View {
        let title = kind.title
        CopyableRow(CopyButton(text: value, accessibilityLabel: LocalizedStringResource("Copy \(String(localized: title))", bundle: .module))) {
            ViewThatFits(in: .horizontal) {
                LabeledContent(title) {
                    valueText
                        .lineLimit(1)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    valueText
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var valueText: some View {
        Text(value)
            .monospacedDigit()
            .textSelection(.enabled)
    }
}

/// One code snippet, SwiftUI or UIKit, with its copy icon: one list row.
private struct ColorCodeRow: View, Equatable {
    enum Kind {
        case swiftUI, uiKit

        var title: LocalizedStringResource {
            switch self {
            case .swiftUI: LocalizedStringResource("SwiftUI", bundle: .module)
            case .uiKit: LocalizedStringResource("UIKit", bundle: .module)
            }
        }
    }

    let kind: Kind
    let code: String

    var body: some View {
        let title = kind.title
        CopyableRow(CopyButton(text: code, accessibilityLabel: LocalizedStringResource("Copy \(String(localized: title)) code", bundle: .module))) {
            VStack(alignment: .leading, spacing: 4) {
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
