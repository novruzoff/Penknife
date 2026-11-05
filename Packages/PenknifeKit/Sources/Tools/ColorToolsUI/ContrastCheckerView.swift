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

    var body: some View {
        Form {
            Section {
                preview
            } header: {
                Text("Preview")
            }

            Section {
                LabeledContent("Contrast") {
                    Text(ratioText)
                        .font(.title2.monospacedDigit().bold())
                }
                .accessibilityElement(children: .combine)
                levelRow("AA, normal text", passes: result.passesAANormal, needs: "4.5:1")
                levelRow("AA, large text", passes: result.passesAALarge, needs: "3:1")
                levelRow("AAA, normal text", passes: result.passesAAANormal, needs: "7:1")
                levelRow("AAA, large text", passes: result.passesAAALarge, needs: "4.5:1")
                CopyButton(text: summary, accessibilityLabel: "Copy contrast result")
            } header: {
                Text("WCAG 2 Result")
            } footer: {
                Text("Large text is at least 18 pt, or 14 pt bold. Colors are measured in sRGB; transparent text is blended over the background.")
            }

            colorSection("Text", color: $text, entry: $textEntry)
            colorSection("Background", color: $background, entry: $backgroundEntry)

            Section {
                Button("Swap Colors", systemImage: "arrow.up.arrow.down") {
                    let previous = text
                    text = background
                    background = previous
                }
            }
        }
        .navigationTitle("Contrast Checker")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Color Not Recognized", isPresented: Binding { entryProblem != nil } set: { if !$0 { entryProblem = nil } }) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(entryProblem ?? "")
        }
    }

    /// Sample text drawn in the chosen colors. The colors are the content
    /// being checked, so they are applied only inside this box.
    private var preview: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Normal text looks like this.")
                .font(.body)
            Text("Large text looks like this.")
                .font(.title2.bold())
        }
        .foregroundStyle(text.swiftUIColor)
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        // Opaque, as the ratio treats it.
        .background(background.opaque.swiftUIColor, in: .rect(cornerRadius: 8))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Preview of the text color on the background color")
    }

    private var ratioText: String {
        result.ratio.formatted(.number.precision(.fractionLength(2))) + ":1"
    }

    private var summary: String {
        let text = ColorDescription(self.text).hex, background = ColorDescription(self.background).hex
        func mark(_ passes: Bool) -> String { passes ? String(localized: "pass") : String(localized: "fail") }
        return String(localized: """
        Text \(text) on \(background): \(ratioText)
        AA normal \(mark(result.passesAANormal)), AA large \(mark(result.passesAALarge))
        AAA normal \(mark(result.passesAAANormal)), AAA large \(mark(result.passesAAALarge))
        """)
    }

    private func levelRow(_ title: LocalizedStringKey, passes: Bool, needs: String) -> some View {
        LabeledContent {
            Label(passes ? "Pass" : "Fail", systemImage: passes ? "checkmark.circle.fill" : "xmark.circle")
                .foregroundStyle(passes ? .green : .red)
        } label: {
            VStack(alignment: .leading) {
                Text(title)
                Text("Needs \(needs)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func colorSection(_ title: LocalizedStringKey, color: Binding<ColorValue>, entry: Binding<String>) -> some View {
        Section {
            ColorPicker(selection: Binding {
                color.wrappedValue.cgColor
            } set: { newValue in
                if let value = ColorValue(cgColor: newValue) { color.wrappedValue = value }
            }, supportsOpacity: true) {
                LabeledContent(title, value: ColorDescription(color.wrappedValue).hex)
            }
            TextField("HEX, RGB or HSL", text: entry)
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
            Button("Use Picked Color") {
                color.wrappedValue = current
            }
        } header: {
            Text(title)
        }
    }
}
