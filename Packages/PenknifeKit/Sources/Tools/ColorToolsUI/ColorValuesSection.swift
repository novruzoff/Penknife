import ColorTools
import PenknifeUI
import SwiftUI

/// The color as HEX, RGB, HSL, HSB and OKLCH, each copyable, plus SwiftUI
/// and UIKit snippets and whether it fits in sRGB.
struct ColorValuesSection: View {
    let description: ColorDescription

    var body: some View {
        Section {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(description.color.swiftUIColor)
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
                    .frame(width: 56, height: 56)
                    .accessibilityHidden(true)
                VStack(alignment: .leading) {
                    Text(description.hex)
                        .font(.title2.monospaced())
                    Text(description.color.space == .displayP3 ? "Display P3" : "sRGB")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)

            valueRow("HEX", description.hex)
            valueRow("RGB", description.rgb)
            valueRow("HSL", description.hsl)
            valueRow("HSB", description.hsb)
            valueRow("OKLCH", description.oklch)
            if description.color.space == .displayP3 || description.isOutsideSRGB {
                valueRow("Display P3", description.displayP3)
            }
        } header: {
            Text("Values")
        } footer: {
            if description.isOutsideSRGB {
                Text("This Display P3 color is outside sRGB. HEX, RGB, HSL and HSB show the nearest sRGB color, \(description.hex); OKLCH and Display P3 show the exact color.")
            }
        }

        Section {
            if description.isOutsideSRGB {
                LabeledContent("Fits in sRGB", value: String(localized: "No"))
                LabeledContent("Nearest sRGB", value: description.hex)
            } else {
                LabeledContent("Fits in sRGB", value: String(localized: "Yes"))
            }
            snippetRow("SwiftUI", description.swiftUISnippet)
            snippetRow("UIKit", description.uiColorSnippet)
        } header: {
            Text("Code")
        }
    }

    private func valueRow(_ title: LocalizedStringKey, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                LabeledContent(title) {
                    Text(value)
                        .monospaced()
                        .textSelection(.enabled)
                }
                CopyButton(text: value, accessibilityLabel: "Copy \(Text(title))")
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
            }
            // At large text sizes the value goes under its name, never cut.
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                Text(value)
                    .monospaced()
                    .textSelection(.enabled)
                    .foregroundStyle(.secondary)
                CopyButton(text: value, accessibilityLabel: "Copy \(Text(title))")
                    .buttonStyle(.borderless)
            }
        }
    }

    private func snippetRow(_ title: LocalizedStringKey, _ code: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(code)
                .font(.footnote.monospaced())
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            CopyButton(text: code, accessibilityLabel: "Copy \(Text(title)) code")
                .buttonStyle(.borderless)
        }
    }
}
