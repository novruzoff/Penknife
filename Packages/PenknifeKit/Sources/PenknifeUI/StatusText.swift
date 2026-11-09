import SwiftUI
import UIKit

/// A status line inside a row, such as "Saved to Photos" under a file's
/// name: text with its symbol inline, so it lines up with the row's other
/// lines and the symbol takes the text's font. A `Label` would add list-row
/// icon spacing. VoiceOver reads the text only.
///
/// The style says how it stands out, as in Apple's apps:
/// - ``Style/success``: a green `checkmark.circle.fill`, primary text.
/// - ``Style/warning``: a yellow `exclamationmark.triangle.fill` (multicolor),
///   primary text. Text is never yellow.
/// - ``Style/error``: a red symbol and red text.
/// - ``Style/note``: the caller's symbol and colors, for a plain notice.
public struct StatusText: View {
    public enum Style: Equatable, Sendable {
        case success
        case warning
        /// Red symbol and text; the symbol defaults to a triangle.
        case error(systemImage: String = "exclamationmark.triangle")
        /// A neutral notice with its own symbol, colored by the caller.
        case note(systemImage: String)
    }

    /// The red for error text: 4.5:1 or more on a row's background in light
    /// (#C42B1C on white, 5.7:1) and dark (#FF6961 on #1C1C1E, 6.0:1)
    /// appearance. The system red is under it on white (3.6:1).
    public static let errorColor = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0xFF / 255, green: 0x69 / 255, blue: 0x61 / 255, alpha: 1)
        : UIColor(red: 0xC4 / 255, green: 0x2B / 255, blue: 0x1C / 255, alpha: 1) })

    private let text: Text
    private let style: Style

    /// - Parameters:
    ///   - text: The line, e.g. a message from the model.
    ///   - style: How it stands out.
    public init(_ text: String, style: Style) {
        self.text = Text(verbatim: text)
        self.style = style
    }

    /// A line from the caller's own string catalog.
    public init(_ resource: LocalizedStringResource, style: Style) {
        self.text = Text(resource)
        self.style = style
    }

    public var body: some View {
        Text("\(symbol) \(styledText)", bundle: .module)
            .accessibilityLabel(text)
    }

    /// The symbol, as text so it takes the line's font and stays inline.
    private var symbol: Text {
        switch style {
        case .success:
            Text(Image(systemName: "checkmark.circle.fill")).foregroundStyle(.green)
        case .warning:
            Text(Image(systemName: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor))
        case .error(let systemImage):
            Text(Image(systemName: systemImage)).foregroundStyle(Self.errorColor)
        case .note(let systemImage):
            Text(Image(systemName: systemImage))
        }
    }

    private var styledText: Text {
        switch style {
        case .success, .warning: text.foregroundStyle(.primary)
        case .error: text.foregroundStyle(Self.errorColor)
        case .note: text
        }
    }
}

#if DEBUG
#Preview {
    List {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: "IMG_0001.HEIC")
            StatusText("Removed: location, camera details, date taken", style: .success)
                .font(.subheadline)
            StatusText("Not kept: depth", style: .warning)
                .font(.footnote)
            StatusText("The photo could not be read.", style: .error())
                .font(.subheadline)
        }
    }
}
#endif
