import ColorTools
import PenknifeCore
import PenknifeUI
import SwiftUI

/// WCAG 2.x contrast between a text color and a background color, with a
/// live preview at normal and large text sizes.
///
/// The two colors are kept in settings so the checker reopens as it was.
struct ContrastCheckerView: View {
    @Binding var text: ColorValue
    @Binding var background: ColorValue
    /// The color on the main screen, offered as a quick choice.
    let current: ColorValue

    @State private var textEntry = ""
    @State private var backgroundEntry = ""
    @State private var entryProblem: String?

    private var result: ContrastResult { ContrastResult(text: text, background: background) }

    /// Two sections: the colors, with Swap; then the result, with the
    /// preview.
    var body: some View {
        Form {
            Section(LocalizedStringResource("Colors", bundle: .module)) {
                colorRows(LocalizedStringResource("Text", bundle: .module), color: $text, entry: $textEntry)
                colorRows(LocalizedStringResource("Background", bundle: .module), color: $background, entry: $backgroundEntry)
                Button(LocalizedStringResource("Swap Colors", bundle: .module), systemImage: "arrow.up.arrow.down") {
                    let previous = text
                    text = background
                    background = previous
                }
            }

            Section {
                preview
                CopyableRow(CopyButton(text: summary, accessibilityLabel: LocalizedStringResource("Copy contrast result", bundle: .module))) {
                    LabeledContent(LocalizedStringResource("Contrast", bundle: .module)) {
                        Text(ratioText)
                            .font(.title2.monospacedDigit().bold())
                    }
                    .accessibilityElement(children: .combine)
                }
                levelRow(LocalizedStringResource("AA, normal text", bundle: .module), passes: result.passesAANormal, needs: "4.5:1")
                levelRow(LocalizedStringResource("AA, large text", bundle: .module), passes: result.passesAALarge, needs: "3:1")
                levelRow(LocalizedStringResource("AAA, normal text", bundle: .module), passes: result.passesAAANormal, needs: "7:1")
                levelRow(LocalizedStringResource("AAA, large text", bundle: .module), passes: result.passesAAALarge, needs: "4.5:1")
            } header: {
                Text("WCAG 2 Result", bundle: .module)
            }
        }
        .navigationTitle(LocalizedStringResource("Contrast Checker", bundle: .module))
        .navigationBarTitleDisplayMode(.inline)
        .alert(LocalizedStringResource("Color Not Recognized", bundle: .module), isPresented: Binding { entryProblem != nil } set: { if !$0 { entryProblem = nil } }) {
            Button(LocalizedStringResource("OK", bundle: .module), role: .cancel) {}
        } message: {
            Text(entryProblem ?? "")
        }
    }

    /// Sample text drawn in the chosen colors. The colors are the content
    /// being checked, so they are applied only inside this box.
    private var preview: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Normal text looks like this.", bundle: .module)
                .font(.body)
            Text("Large text looks like this.", bundle: .module)
                .font(.title2.bold())
        }
        .foregroundStyle(text.swiftUIColor)
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        // Opaque, as the ratio treats it.
        .background(background.opaque.swiftUIColor, in: .rect(cornerRadius: 8))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(LocalizedStringResource("Preview of the text color on the background color", bundle: .module))
    }

    private var ratioText: String {
        result.ratio.formatted(.number.precision(.fractionLength(2))) + ":1"
    }

    private var summary: String {
        let text = ColorDescription(self.text).hex, background = ColorDescription(self.background).hex
        func mark(_ passes: Bool) -> String { passes ? String(localized: "pass", bundle: .module) : String(localized: "fail", bundle: .module) }
        return String(localized: """
        Text \(text) on \(background): \(ratioText)
        AA normal \(mark(result.passesAANormal)), AA large \(mark(result.passesAALarge))
        AAA normal \(mark(result.passesAAANormal)), AAA large \(mark(result.passesAAALarge))
        """, bundle: .module)
    }

    private func levelRow(_ title: LocalizedStringResource, passes: Bool, needs: String) -> some View {
        LabeledContent {
            StatusText(passes ? LocalizedStringResource("Pass", bundle: .module) : LocalizedStringResource("Fail", bundle: .module), systemImage: passes ? "checkmark.circle.fill" : "xmark.circle")
                .foregroundStyle(passes ? .green : .red)
        } label: {
            VStack(alignment: .leading) {
                Text(title)
                Text("Needs \(needs)", bundle: .module)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// One color's rows: its picker with the value, a field for typing one,
    /// and the main screen's color as a quick choice.
    @ViewBuilder
    private func colorRows(_ title: LocalizedStringResource, color: Binding<ColorValue>, entry: Binding<String>) -> some View {
        ColorPicker(selection: Binding {
                color.wrappedValue.cgColor
            } set: { newValue in
                if let value = ColorValue(cgColor: newValue) { color.wrappedValue = value }
            }, supportsOpacity: true) {
                LabeledContent(title) {
                    Text(ColorDescription(color.wrappedValue).hex)
                        .monospacedDigit()
                }
            }
            TextField(LocalizedStringResource("HEX, RGB or HSL", bundle: .module), text: entry)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit {
                    do {
                        color.wrappedValue = try ColorParser.parse(entry.wrappedValue)
                        entry.wrappedValue = ""
                    } catch {
                        entryProblem = error.localizedDescription
                    }
                }
            Button(LocalizedStringResource("Use Picked Color", bundle: .module), systemImage: "eyedropper") {
                color.wrappedValue = current
            }
    }
}
