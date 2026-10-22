import SwiftUI
import PenknifeCore
import PenknifeUI

/// The Link Cleaner screen shown in the share sheet: the cleaned version
/// of a shared link, ready to copy without leaving the host app.
@MainActor
public struct LinkCleanerShareView: View {
    private let result: LinkCleaningResult
    private let onDone: () -> Void

    /// Creates the screen for a shared link.
    ///
    /// - Parameters:
    ///   - url: The shared link to clean.
    ///   - onDone: Called when the user finishes, to dismiss the share sheet.
    public init(url: URL, onDone: @escaping () -> Void) {
        self.result = LinkCleaner.clean(url)
        self.onDone = onDone
    }

    public var body: some View {
        Form {
            Section("Clean Link") {
                Text(result.cleaned.absoluteString)
                    .textSelection(.enabled)

                CopyButton(url: result.cleaned, accessibilityLabel: "Copy clean link")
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
        .navigationTitle(Text(LinkCleanerEngine.descriptor.title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done", action: onDone)
            }

            // The primary action stays pinned at the bottom, outside the
            // scrolling form, so it is always reachable.
            ToolbarItem(placement: .bottomBar) {
                Button {
                    Pasteboard.copy(url: result.cleaned)
                    onDone()
                } label: {
                    Label("Copy and Done", systemImage: "checkmark")
                }
                .buttonStyle(.glassProminent)
                .accessibilityLabel("Copy clean link and close")
            }
        }
    }
}

#Preview("Tracked Link") {
    NavigationStack {
        LinkCleanerShareView(
            url: URL(string: "https://www.example.com/article?id=42&utm_source=newsletter&fbclid=IwAR0abc#comments")!,
            onDone: {}
        )
    }
}

#Preview("Already Clean") {
    NavigationStack {
        LinkCleanerShareView(url: URL(string: "https://www.example.com/article?id=42")!, onDone: {})
    }
}
