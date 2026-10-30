import UIKit
import UniformTypeIdentifiers

/// Copies text, links and images to the system pasteboard.
@MainActor
public enum Pasteboard {
    /// Copies `text` as plain text.
    public static func copy(text: String) {
        UIPasteboard.general.string = text
    }

    /// How many seconds a sensitive copy stays on the clipboard before the
    /// system removes it. The single source for this value: it is the
    /// default of ``copySensitive(_:expiresAfter:)``, and text that tells
    /// the user when a copy clears is built from it.
    public nonisolated static let sensitiveCopyExpiry: TimeInterval = 60

    /// Copies sensitive `text`, such as a password, as plain text that
    /// stays on this device and clears itself.
    ///
    /// The item is marked local-only, so it is not shared with other
    /// devices through Universal Clipboard, and expires `expiresAfter`
    /// seconds from now, after which the system removes it.
    public static func copySensitive(_ text: String, expiresAfter: TimeInterval = sensitiveCopyExpiry) {
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: text]],
            options: sensitiveOptions(expiresAfter: expiresAfter)
        )
    }

    /// The options for a sensitive copy: local-only, expiring
    /// `expiresAfter` seconds after `now`. Kept apart from
    /// ``copySensitive(_:expiresAfter:)`` so tests can check them without
    /// touching the real clipboard.
    nonisolated static func sensitiveOptions(
        expiresAfter: TimeInterval = sensitiveCopyExpiry,
        now: Date = .now
    ) -> [UIPasteboard.OptionsKey: Any] {
        [
            .localOnly: true,
            .expirationDate: now.addingTimeInterval(expiresAfter),
        ]
    }

    /// Copies `url` as both a URL and plain text, so the link pastes into
    /// apps that accept only one of the two forms.
    public static func copy(url: URL) {
        UIPasteboard.general.setItems([[
            UTType.url.identifier: url,
            UTType.plainText.identifier: url.absoluteString,
        ]])
    }

    /// Copies `image` as an image, so it pastes into apps such as Messages
    /// and Notes.
    public static func copy(image: UIImage) {
        UIPasteboard.general.image = image
    }
}
