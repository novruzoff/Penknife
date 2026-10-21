import SwiftUI

/// A "Copy" button that puts text or a link on the system pasteboard and
/// plays a success haptic.
public struct CopyButton: View {
    private enum Content {
        case text(String)
        case url(URL)
    }

    private let content: Content
    private let accessibilityLabel: LocalizedStringKey
    @State private var copyCount = 0

    /// Creates a button that copies `text` as plain text.
    ///
    /// - Parameter accessibilityLabel: What VoiceOver reads, e.g. "Copy result".
    public init(text: String, accessibilityLabel: LocalizedStringKey = "Copy") {
        self.content = .text(text)
        self.accessibilityLabel = accessibilityLabel
    }

    /// Creates a button that copies `url` as a URL and as plain text.
    ///
    /// - Parameter accessibilityLabel: What VoiceOver reads, e.g. "Copy link".
    public init(url: URL, accessibilityLabel: LocalizedStringKey = "Copy") {
        self.content = .url(url)
        self.accessibilityLabel = accessibilityLabel
    }

    public var body: some View {
        Button {
            switch content {
            case .text(let text): Pasteboard.copy(text: text)
            case .url(let url): Pasteboard.copy(url: url)
            }
            copyCount += 1
        } label: {
            Label("Copy", systemImage: "doc.on.doc")
        }
        .accessibilityLabel(Text(accessibilityLabel))
        .sensoryFeedback(.success, trigger: copyCount)
    }
}

#Preview {
    Form {
        CopyButton(text: "Hello, world!", accessibilityLabel: "Copy greeting")
        CopyButton(url: URL(string: "https://example.com")!, accessibilityLabel: "Copy link")
    }
}
