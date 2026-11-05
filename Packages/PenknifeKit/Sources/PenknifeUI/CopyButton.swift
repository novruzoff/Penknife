import SwiftUI

/// A "Copy" button that puts text, a link or an image on the system pasteboard and
/// plays a success haptic. In sensitive mode the copied text stays on this
/// device and clears itself after a minute.
public struct CopyButton: View {
    private enum Content {
        case text(String)
        case sensitiveText(String)
        case url(URL)
        case image(UIImage)
    }

    private let content: Content
    /// What VoiceOver reads. A resource, not a key, so it carries the
    /// caller's bundle and resolves in the caller's own string catalog.
    private let accessibilityLabel: LocalizedStringResource
    @State private var copyCount = 0

    /// Creates a button that copies `text` as plain text.
    ///
    /// - Parameter accessibilityLabel: What VoiceOver reads, e.g. "Copy result".
    public init(text: String, accessibilityLabel: LocalizedStringResource? = nil) {
        self.content = .text(text)
        // The default is looked up in PenknifeUI's own catalog.
        self.accessibilityLabel = accessibilityLabel ?? LocalizedStringResource("Copy", bundle: .module)
    }

    /// Creates a button that copies sensitive `text`, such as a password,
    /// with ``Pasteboard/copySensitive(_:expiresAfter:)``: it is not shared
    /// through Universal Clipboard and clears after 60 seconds.
    ///
    /// - Parameter accessibilityLabel: What VoiceOver reads, e.g. "Copy password".
    public init(sensitiveText text: String, accessibilityLabel: LocalizedStringResource? = nil) {
        self.content = .sensitiveText(text)
        // The default is looked up in PenknifeUI's own catalog.
        self.accessibilityLabel = accessibilityLabel ?? LocalizedStringResource("Copy", bundle: .module)
    }

    /// Creates a button that copies `url` as a URL and as plain text.
    ///
    /// - Parameter accessibilityLabel: What VoiceOver reads, e.g. "Copy link".
    public init(url: URL, accessibilityLabel: LocalizedStringResource? = nil) {
        self.content = .url(url)
        // The default is looked up in PenknifeUI's own catalog.
        self.accessibilityLabel = accessibilityLabel ?? LocalizedStringResource("Copy", bundle: .module)
    }

    /// Creates a button that copies `image` with
    /// ``Pasteboard/copy(image:)``. Its title is "Copy Image".
    ///
    /// - Parameter accessibilityLabel: What VoiceOver reads, e.g. "Copy QR code image".
    public init(image: UIImage, accessibilityLabel: LocalizedStringResource? = nil) {
        self.content = .image(image)
        // The default is looked up in PenknifeUI's own catalog.
        self.accessibilityLabel = accessibilityLabel ?? LocalizedStringResource("Copy Image", bundle: .module)
    }

    /// The visible title; image copies say what they copy.
    private var title: LocalizedStringResource {
        if case .image = content {
            LocalizedStringResource("Copy Image", bundle: .module)
        } else {
            LocalizedStringResource("Copy", bundle: .module)
        }
    }

    public var body: some View {
        Button {
            switch content {
            case .text(let text): Pasteboard.copy(text: text)
            case .sensitiveText(let text): Pasteboard.copySensitive(text)
            case .url(let url): Pasteboard.copy(url: url)
            case .image(let image): Pasteboard.copy(image: image)
            }
            copyCount += 1
        } label: {
            Label(title, systemImage: "doc.on.doc")
        }
        .accessibilityLabel(Text(accessibilityLabel))
        .sensoryFeedback(.success, trigger: copyCount)
    }
}

#Preview {
    Form {
        CopyButton(text: "Hello, world!", accessibilityLabel: LocalizedStringResource("Copy greeting", bundle: .module))
        CopyButton(sensitiveText: "correct-horse-battery", accessibilityLabel: LocalizedStringResource("Copy password", bundle: .module))
        CopyButton(url: URL(string: "https://example.com")!, accessibilityLabel: LocalizedStringResource("Copy link", bundle: .module))
        CopyButton(image: UIImage(systemName: "qrcode")!, accessibilityLabel: LocalizedStringResource("Copy QR code image", bundle: .module))
    }
}
