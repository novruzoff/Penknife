import UIKit
import UniformTypeIdentifiers

/// Copies links to the system pasteboard for the Link Cleaner screens.
enum LinkPasteboard {
    /// Copies `url` as both a URL and plain text, so the link pastes into
    /// apps that accept only one of the two forms.
    @MainActor
    static func copy(_ url: URL) {
        UIPasteboard.general.setItems([[
            UTType.url.identifier: url,
            UTType.plainText.identifier: url.absoluteString,
        ]])
    }
}
