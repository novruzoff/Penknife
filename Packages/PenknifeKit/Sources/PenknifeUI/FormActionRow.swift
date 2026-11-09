import SwiftUI

/// A form row of secondary actions, such as Paste and Clear, or Share and
/// Save to Files: Liquid Glass buttons (`.buttonStyle(.glass)`) with a
/// label and symbol, side by side, so they read as actions rather than as
/// rows of information. When they don't fit side by side, e.g. at large
/// text sizes, they stack.
///
/// The screen's one primary action is not here: it is the full-width
/// prominent button of ``SwiftUICore/View/primaryActionBar(isShareSheet:action:)``.
/// Pickers (Choose Photos, Choose from Files) stay plain list rows, and
/// Copy stays an icon. A destructive action is a `Button(role: .destructive)`
/// with a `Label`, which the glass style tints red.
///
/// `PasteButton` is a system control that draws itself; it gets the same
/// capsule shape but keeps its own system appearance.
public struct FormActionRow<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { content }
            VStack(alignment: .leading, spacing: 12) { content }
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#if DEBUG
#Preview {
    Form {
        Section {
            Text(verbatim: "https://example.com/page?utm_source=news")
            FormActionRow {
                PasteButton(payloadType: String.self) { _ in }
                Button(role: .destructive) {} label: {
                    Label(String("Clear"), systemImage: "xmark.circle")
                }
            }
        }
        Section {
            FormActionRow {
                Button {} label: { Label(String("Share"), systemImage: "square.and.arrow.up") }
                Button {} label: { Label(String("Save to Files"), systemImage: "folder.badge.plus") }
            }
        }
    }
}
#endif
