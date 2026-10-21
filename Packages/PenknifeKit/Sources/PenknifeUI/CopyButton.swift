import SwiftUI

/// A "Copy" button that puts text or a link on the system pasteboard and
/// plays a success haptic. In sensitive mode the copied text stays on this
/// device and clears itself after a minute.
public struct CopyButton: View {
    private enum Content {
        case text(String)
        case sensitiveText(String)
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

    /// Creates a button that copies sensitive `text`, such as a password,
    /// with ``Pasteboard/copySensitive(_:expiresAfter:)``: it is not shared
    /// through Universal Clipboard and clears after 60 seconds.
    ///
    /// - Parameter accessibilityLabel: What VoiceOver reads, e.g. "Copy password".
    public init(sensitiveText text: String, accessibilityLabel: LocalizedStringKey = "Copy") {
        self.content = .sensitiveText(text)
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
            case .sensitiveText(let text): Pasteboard.copySensitive(text)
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
        CopyButton(sensitiveText: "correct-horse-battery", accessibilityLabel: "Copy password")
        CopyButton(url: URL(string: "https://example.com")!, accessibilityLabel: "Copy link")
    }
}
