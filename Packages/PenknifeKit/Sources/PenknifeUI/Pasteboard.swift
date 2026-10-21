import UIKit
import UniformTypeIdentifiers

/// Copies text and links to the system pasteboard.
@MainActor
public enum Pasteboard {
    /// Copies `text` as plain text.
    public static func copy(text: String) {
        UIPasteboard.general.string = text
    }

    /// Copies `url` as both a URL and plain text, so the link pastes into
    /// apps that accept only one of the two forms.
    public static func copy(url: URL) {
        UIPasteboard.general.setItems([[
            UTType.url.identifier: url,
            UTType.plainText.identifier: url.absoluteString,
        ]])
    }
}
