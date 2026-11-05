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

            valueRow(LocalizedStringResource("HEX", bundle: .module), description.hex)
            valueRow(LocalizedStringResource("RGB", bundle: .module), description.rgb)
            valueRow(LocalizedStringResource("HSL", bundle: .module), description.hsl)
            valueRow(LocalizedStringResource("HSB", bundle: .module), description.hsb)
            valueRow(LocalizedStringResource("OKLCH", bundle: .module), description.oklch)
            if description.color.space == .displayP3 || description.isOutsideSRGB {
                valueRow(LocalizedStringResource("Display P3", bundle: .module), description.displayP3)
            }
        } header: {
            Text("Values", bundle: .module)
        } footer: {
            if description.isOutsideSRGB {
                Text("This Display P3 color is outside sRGB. HEX, RGB, HSL and HSB show the nearest sRGB color, \(description.hex); OKLCH and Display P3 show the exact color.", bundle: .module)
            }
        }

        Section {
            if description.isOutsideSRGB {
                LabeledContent(LocalizedStringResource("Fits in sRGB", bundle: .module), value: String(localized: "No", bundle: .module))
                LabeledContent(LocalizedStringResource("Nearest sRGB", bundle: .module), value: description.hex)
            } else {
                LabeledContent(LocalizedStringResource("Fits in sRGB", bundle: .module), value: String(localized: "Yes", bundle: .module))
            }
            snippetRow(LocalizedStringResource("SwiftUI", bundle: .module), description.swiftUISnippet)
            snippetRow(LocalizedStringResource("UIKit", bundle: .module), description.uiColorSnippet)
        } header: {
            Text("Code", bundle: .module)
        }
    }

    private func valueRow(_ title: LocalizedStringResource, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                LabeledContent(title) {
                    Text(value)
                        .monospaced()
                        .textSelection(.enabled)
                }
                CopyButton(text: value, accessibilityLabel: LocalizedStringResource("Copy \(String(localized: title))", bundle: .module))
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
                CopyButton(text: value, accessibilityLabel: LocalizedStringResource("Copy \(String(localized: title))", bundle: .module))
                    .buttonStyle(.borderless)
            }
        }
    }

    private func snippetRow(_ title: LocalizedStringResource, _ code: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(code)
                .font(.footnote.monospaced())
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            CopyButton(text: code, accessibilityLabel: LocalizedStringResource("Copy \(String(localized: title)) code", bundle: .module))
                .buttonStyle(.borderless)
        }
    }
}
