import SwiftUI
import UIKit
import UniformTypeIdentifiers
import PenknifeCore

/// The in-app Link Cleaner screen: paste or type a link and get a clean
/// copy, updated live as the text changes.
@MainActor
public struct LinkCleanerView: View {
    /// The raw text in the link field.
    @State private var input: String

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
            // Input: a URL field plus the system paste button, which does
            // not trigger the paste permission prompt.
            Section {
                TextField("https://example.com/page", text: $input)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Link")

                PasteButton(payloadType: String.self) { strings in
                    if let first = strings.first {
                        input = first
                    }
                }
                .accessibilityLabel("Paste link")
            } header: {
                Text("Link")
            } footer: {
                if showsInvalidHint {
                    Text("Enter a full web link starting with http:// or https://.")
                }
            }

            if let result {
                // Output: the cleaned link with copy and share actions.
                Section("Clean Link") {
                    Text(result.cleaned.absoluteString)
                        .textSelection(.enabled)

                    Button {
                        // Offer both the URL and plain-text forms so the
                        // link pastes into apps that accept only one.
                        UIPasteboard.general.setItems([[
                            UTType.url.identifier: result.cleaned,
                            UTType.plainText.identifier: result.cleaned.absoluteString,
                        ]])
                    } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                    }
                    .accessibilityLabel("Copy clean link")

                    ShareLink(item: result.cleaned) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share clean link")
                }

                // What was stripped, so the user can see the change.
                Section("Removed") {
                    if result.removedParameters.isEmpty {
                        Text("Already clean")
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
