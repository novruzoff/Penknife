import PenknifeCore
import SwiftUI

/// A labelled field for a whole number within bounds, e.g. a size in
/// pixels.
///
/// It is checked only when editing ends (Return, the keyboard's Done, or
/// moving to another field), never while typing. A problem is shown in the
/// row under the field until the text changes; the bound value changes
/// only to a valid number, so absurd input can never reach the work.
public struct NumberField: View {
    private let title: LocalizedStringResource
    @Binding private var value: Int
    private let range: ClosedRange<Int>
    private let unit: LocalizedStringResource?
    private let placeholder: LocalizedStringResource?
    private let showsEmpty: (Int) -> Bool
    private let emptyValue: Int?
    private let problemMessage: (NumberInput.Problem) -> String

    @State private var text: String
    @State private var problem: NumberInput.Problem?
    @FocusState private var isFocused: Bool

    /// - Parameters:
    ///   - title: The row's label, also VoiceOver's.
    ///   - value: The number; set only to a valid one.
    ///   - range: The accepted numbers.
    ///   - unit: Shown after the field, e.g. "px".
    ///   - placeholder: Shown while the field is empty.
    ///   - showsEmpty: Values shown as an empty field with the placeholder,
    ///     e.g. a target size that means "no compression".
    ///   - emptyValue: The value an emptied field stands for; `nil` makes
    ///     an empty field a problem.
    ///   - problemMessage: The message for a problem; by default "Enter a
    ///     whole number from 1 to 16,384."
    public init(
        _ title: LocalizedStringResource,
        value: Binding<Int>,
        in range: ClosedRange<Int>,
        unit: LocalizedStringResource? = nil,
        placeholder: LocalizedStringResource? = nil,
        showsEmpty: @escaping (Int) -> Bool = { _ in false },
        emptyValue: Int? = nil,
        problemMessage: ((NumberInput.Problem) -> String)? = nil
    ) {
        self.title = title
        self._value = value
        self.range = range
        self.unit = unit
        self.placeholder = placeholder
        self.showsEmpty = showsEmpty
        self.emptyValue = emptyValue
        self.problemMessage = problemMessage ?? { _ in
            String(localized: "Enter a whole number from \(range.lowerBound) to \(range.upperBound).", bundle: .module)
        }
        _text = State(initialValue: showsEmpty(value.wrappedValue) ? "" : String(value.wrappedValue))
    }

    public var body: some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField(placeholder ?? title, text: $text)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .focused($isFocused)
                    .submitLabel(.done)
                    .onSubmit(check)
                if let unit {
                    Text(unit)
                        .accessibilityHidden(true)
                }
            }
        }
        .onChange(of: isFocused) { _, focused in
            if !focused { check() }
        }
        .onChange(of: text) { problem = nil }
        // A value set elsewhere (e.g. loaded options) shows when the field
        // isn't being edited.
        .onChange(of: value) { _, newValue in
            guard !isFocused else { return }
            text = showsEmpty(newValue) ? "" : String(newValue)
        }
        .toolbar {
            if isFocused {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(LocalizedStringResource("Done", bundle: .module)) { isFocused = false }
                }
            }
        }

        if let problem {
            Label(problemMessage(problem), systemImage: "exclamationmark.triangle")
                .foregroundStyle(.red)
        }
    }

    /// Checks the text; a valid number becomes the value, anything else
    /// shows its problem. An emptied field takes ``emptyValue`` when it
    /// has one.
    private func check() {
        if text.trimmingCharacters(in: .whitespaces).isEmpty, let emptyValue {
            problem = nil
            value = emptyValue
            return
        }
        switch NumberInput.parse(text, in: range) {
        case .success(let number):
            problem = nil
            value = number
            text = showsEmpty(number) ? "" : String(number)
        case .failure(let found):
            problem = found
        }
    }
}
