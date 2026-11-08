import ColorTools
import PenknifeUI
import SwiftUI

/// The color as HEX, RGB, HSL, HSB, OKLCH and Display P3, each copyable,
/// whether it fits in sRGB, and SwiftUI and UIKit snippets.
///
/// Every row is always there and the footer never changes, so picking a
/// new color while dragging changes values, never the layout: rows that
/// came and went with each sample made the form jump.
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

            LabeledContent(
                LocalizedStringResource("Fits in sRGB", bundle: .module),
                value: description.isOutsideSRGB
                    ? String(localized: "No", bundle: .module)
                    : String(localized: "Yes", bundle: .module)
            )

            valueRow(LocalizedStringResource("HEX", bundle: .module), description.hex)
            valueRow(LocalizedStringResource("RGB", bundle: .module), description.rgb)
            valueRow(LocalizedStringResource("HSL", bundle: .module), description.hsl)
            valueRow(LocalizedStringResource("HSB", bundle: .module), description.hsb)
            valueRow(LocalizedStringResource("OKLCH", bundle: .module), description.oklch)
            valueRow(LocalizedStringResource("Display P3", bundle: .module), description.displayP3)
        } header: {
            Text("Values", bundle: .module)
        } footer: {
            Text("For a Display P3 color outside sRGB, HEX, RGB, HSL and HSB show the nearest sRGB color; OKLCH and Display P3 show the exact color.", bundle: .module)
        }

        Section {
            snippetRow(LocalizedStringResource("SwiftUI", bundle: .module), description.swiftUISnippet)
            snippetRow(LocalizedStringResource("UIKit", bundle: .module), description.uiColorSnippet)
        } header: {
            Text("Code", bundle: .module)
        }
    }

    private func valueRow(_ title: LocalizedStringResource, _ value: String) -> some View {
        CopyableRow(CopyButton(text: value, accessibilityLabel: LocalizedStringResource("Copy \(String(localized: title))", bundle: .module))) {
            LabeledContent(title) {
                Text(value)
                    .monospaced()
                    .textSelection(.enabled)
            }
        }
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
