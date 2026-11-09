import SwiftUI

extension View {
    /// The field's own clear button: `xmark.circle.fill` at the trailing
    /// end inside the field, shown only while it holds text, as a
    /// `UITextField` clear button does. SwiftUI's `TextField` has none of
    /// its own.
    ///
    /// - Parameters:
    ///   - text: The field's text; tapping the button empties it.
    ///   - accessibilityLabel: What VoiceOver reads, e.g. "Clear link".
    ///     The default is "Clear".
    ///   - alignment: `.center` for a one-line field, `.top` for a
    ///     `TextEditor`, so the button sits in its top trailing corner.
    public func clearButton(
        text: Binding<String>,
        accessibilityLabel: LocalizedStringResource? = nil,
        alignment: VerticalAlignment = .center
    ) -> some View {
        modifier(ClearButtonModifier(
            text: text,
            accessibilityLabel: accessibilityLabel ?? LocalizedStringResource("Clear", bundle: .module),
            alignment: alignment
        ))
    }
}

private struct ClearButtonModifier: ViewModifier {
    @Binding var text: String
    let accessibilityLabel: LocalizedStringResource
    let alignment: VerticalAlignment

    func body(content: Content) -> some View {
        HStack(alignment: alignment, spacing: 4) {
            content
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    // Gray, as a UITextField's clear button, not the tint.
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color(uiColor: .tertiaryLabel))
                        .frame(width: 32, height: 32)
                        .contentShape(.rect)
                }
                // Only the icon reacts, not the whole row.
                .buttonStyle(.borderless)
                .accessibilityLabel(Text(accessibilityLabel))
            }
        }
    }
}
