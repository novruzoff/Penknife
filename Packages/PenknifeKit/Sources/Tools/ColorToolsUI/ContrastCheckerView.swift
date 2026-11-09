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
    /// The color picked on the main screen, offered as a quick choice;
    /// `nil` until one is picked there.
    let current: ColorValue?

    @State private var entryProblem: String?

    private var result: ContrastResult { ContrastResult(text: text, background: background) }

    /// Two sections: the colors, with Swap; then the result, with the
    /// preview.
    var body: some View {
        Form {
            Section(LocalizedStringResource("Colors", bundle: .module)) {
                ContrastColorRow(title: LocalizedStringResource("Text", bundle: .module), color: $text, onProblem: { entryProblem = $0 })
                if let current {
                    usePickedColor(current, for: $text)
                }
                ContrastColorRow(title: LocalizedStringResource("Background", bundle: .module), color: $background, onProblem: { entryProblem = $0 })
                if let current {
                    usePickedColor(current, for: $background)
                }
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

    /// Green and red that meet 4.5:1 on the row's background in light
    /// (#1A7F37 on white 5.1:1, #C42B1C 5.7:1) and dark (#30D158 on
    /// #1C1C1E 8.4:1, #FF6961 6.0:1) appearance. The system green and red
    /// are under it on white (2.2:1 and 3.6:1).
    static let passColor = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0x30 / 255, green: 0xD1 / 255, blue: 0x58 / 255, alpha: 1)
        : UIColor(red: 0x1A / 255, green: 0x7F / 255, blue: 0x37 / 255, alpha: 1) })
    static let failColor = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0xFF / 255, green: 0x69 / 255, blue: 0x61 / 255, alpha: 1)
        : UIColor(red: 0xC4 / 255, green: 0x2B / 255, blue: 0x1C / 255, alpha: 1) })

    private func levelRow(_ title: LocalizedStringResource, passes: Bool, needs: String) -> some View {
        LabeledContent {
            StatusText(passes ? LocalizedStringResource("Pass", bundle: .module) : LocalizedStringResource("Fail", bundle: .module), systemImage: passes ? "checkmark.circle.fill" : "xmark.circle")
                .foregroundStyle(passes ? Self.passColor : Self.failColor)
        } label: {
            VStack(alignment: .leading) {
                Text(title)
                // Primary, not secondary: secondary gray at this size is
                // under 4.5:1.
                Text("Needs \(needs)", bundle: .module)
                    .font(.subheadline)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func usePickedColor(_ picked: ColorValue, for color: Binding<ColorValue>) -> some View {
        Button(LocalizedStringResource("Use Picked Color", bundle: .module), systemImage: "eyedropper") {
            color.wrappedValue = picked
        }
    }
}

/// One color as one row: its name, its value editable in place (HEX, RGB
/// or HSL, read when editing ends), and the color well.
private struct ContrastColorRow: View {
    let title: LocalizedStringResource
    @Binding var color: ColorValue
    /// Shows why typed text isn't a color.
    let onProblem: (String) -> Void

    @State private var text = ""
    @FocusState private var isEditing: Bool

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
            TextField(title, text: $text)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.done)
                .focused($isEditing)
                .onSubmit(commit)
                .accessibilityLabel(Text(title))
            ColorPicker(selection: Binding {
                color.cgColor
            } set: { newValue in
                if let value = ColorValue(cgColor: newValue) { color = value }
            }, supportsOpacity: true) {
                Text(title)
            }
            .labelsHidden()
        }
        .onAppear { text = hex }
        .onChange(of: color) { if !isEditing { text = hex } }
        .onChange(of: isEditing) { _, editing in if !editing { commit() } }
    }

    private var hex: String { ColorDescription(color).hex }

    /// Uses the typed color; anything else is explained and the value
    /// goes back to the current color.
    private func commit() {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard typed != hex else { return }
        do {
            color = try ColorParser.parse(typed)
            text = hex
        } catch {
            text = hex
            onProblem(error.localizedDescription)
        }
    }
}
