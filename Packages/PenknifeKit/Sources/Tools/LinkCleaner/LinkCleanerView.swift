import SwiftUI
import PenknifeCore
import PenknifeUI

/// The in-app Link Cleaner screen: paste or type a link and get a clean
/// copy, updated live as the text changes.
@MainActor
public struct LinkCleanerView: View {
    /// The raw text in the link field.
    @State private var input: String

    /// Opens links in the default browser.
    @Environment(\.openURL) private var openURL

    public init() {
        self.init(input: "")
    }

    /// Creates the screen with prefilled text; used by previews.
    init(input: String) {
        _input = State(initialValue: input)
    }

    /// The cleaning result when the input is an http(s) URL with a host,
    /// otherwise `nil`.
    private var result: LinkCleaningResult? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host() != nil
        else { return nil }
        return LinkCleaner.clean(url)
    }

    /// Whether to show the hint explaining what input is expected.
    private var showsInvalidHint: Bool {
        result == nil && !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var body: some View {
        Form {
            // Input: a multi-line URL field so long tracking links stay
            // fully visible, the system paste button (which does not
            // trigger the paste permission prompt) and a Clear button.
            Section {
                TextField(LocalizedStringResource("https://example.com/page", bundle: .module), text: $input, axis: .vertical)
                    .lineLimit(1...6)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel(LocalizedStringResource("Link", bundle: .module))

                PasteButton(payloadType: String.self) { strings in
                    if let first = strings.first {
                        input = first
                    }
                }
                .accessibilityLabel(LocalizedStringResource("Paste link", bundle: .module))

                Button(role: .destructive) {
                    input = ""
                } label: {
                    Label(LocalizedStringResource("Clear", bundle: .module), systemImage: "xmark.circle")
                }
                .disabled(input.isEmpty)
                .accessibilityLabel(LocalizedStringResource("Clear link", bundle: .module))
            } header: {
                Text("Link", bundle: .module)
            } footer: {
                if showsInvalidHint {
                    Text("Enter a full web link starting with http:// or https://.", bundle: .module)
                }
            }

            if let result {
                // Output: the cleaned link with copy and share actions.
                Section(LocalizedStringResource("Clean Link", bundle: .module)) {
                    Text(result.cleaned.absoluteString)
                        .textSelection(.enabled)

                    CopyButton(url: result.cleaned, accessibilityLabel: LocalizedStringResource("Copy clean link", bundle: .module))

                    ShareLink(item: result.cleaned) {
                        Label(LocalizedStringResource("Share", bundle: .module), systemImage: "square.and.arrow.up")
                    }
                    .accessibilityLabel(LocalizedStringResource("Share clean link", bundle: .module))

                    Button {
                        openURL(result.cleaned)
                    } label: {
                        Label(LocalizedStringResource("Open Link", bundle: .module), systemImage: "safari")
                    }
                    .accessibilityLabel(LocalizedStringResource("Open clean link", bundle: .module))
                }

                // What was stripped, so the user can see the change.
                Section(LocalizedStringResource("Removed", bundle: .module)) {
                    if result.removedParameters.isEmpty {
                        Text("Already clean", bundle: .module)
                    } else {
                        ForEach(result.removedParameters, id: \.self) { name in
                            Text(verbatim: name)
                                .monospaced()
                        }
                    }
                }
            }
        }
        .navigationTitle(Text(LinkCleanerEngine.descriptor.title))
    }
}

#Preview {
    NavigationStack {
        LinkCleanerView(
            input: "https://www.example.com/article?id=42&utm_source=newsletter&utm_medium=email&fbclid=IwAR0abc&gclid=Cj0KCQ&page=2#comments"
        )
    }
}
