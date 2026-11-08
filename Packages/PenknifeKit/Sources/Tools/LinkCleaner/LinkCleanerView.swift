import Observation
import SwiftUI
import PenknifeCore
import PenknifeUI

/// The in-app Link Cleaner screen: paste or type a link and get a clean
/// copy, updated live as the text changes.
@MainActor
public struct LinkCleanerView: View {
    /// A prefilled draft for previews; `nil` takes the session's draft.
    private let preview: LinkCleanerDraft?

    public init() {
        preview = nil
    }

    /// Creates the screen with prefilled text; used by previews.
    init(input: String) {
        preview = LinkCleanerDraft(input: input)
    }

    /// The draft comes from the scene's tool sessions, so folding or
    /// unfolding, which rebuilds the screen, keeps the typed link.
    public var body: some View {
        if let preview {
            LinkCleanerScreen(draft: preview)
        } else {
            ToolSessionReader(id: LinkCleanerEngine.descriptor.id, make: { LinkCleanerDraft() }) { draft in
                LinkCleanerScreen(draft: draft)
            }
        }
    }
}

/// The link typed into Link Cleaner, kept in the tool's session.
@MainActor
@Observable
final class LinkCleanerDraft {
    var input: String

    init(input: String = "") {
        self.input = input
    }
}

/// The Link Cleaner screen for one draft.
struct LinkCleanerScreen: View {
    /// The raw text in the link field.
    @Bindable var draft: LinkCleanerDraft

    /// Opens links in the default browser.
    @Environment(\.openURL) private var openURL

    /// The cleaning result when the input is an http(s) URL with a host,
    /// otherwise `nil`.
    private var result: LinkCleaningResult? {
        let trimmed = draft.input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host() != nil
        else { return nil }
        return LinkCleaner.clean(url)
    }

    /// Whether to show the hint explaining what input is expected.
    private var showsInvalidHint: Bool {
        result == nil && !draft.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var body: some View {
        Form {
            // Input: a multi-line URL field so long tracking links stay
            // fully visible, the system paste button (which does not
            // trigger the paste permission prompt) and a Clear button.
            Section {
                TextField(LocalizedStringResource("https://example.com/page", bundle: .module), text: $draft.input, axis: .vertical)
                    .lineLimit(1...6)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel(LocalizedStringResource("Link", bundle: .module))

                PasteButton(payloadType: String.self) { strings in
                    if let first = strings.first {
                        draft.input = first
                    }
                }
                .accessibilityLabel(LocalizedStringResource("Paste link", bundle: .module))

                Button(role: .destructive) {
                    draft.input = ""
                } label: {
                    Label(LocalizedStringResource("Clear", bundle: .module), systemImage: "xmark.circle")
                }
                .disabled(draft.input.isEmpty)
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
                    CopyableRow(CopyButton(url: result.cleaned, accessibilityLabel: LocalizedStringResource("Copy clean link", bundle: .module))) {
                        Text(result.cleaned.absoluteString)
                            .textSelection(.enabled)
                    }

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
