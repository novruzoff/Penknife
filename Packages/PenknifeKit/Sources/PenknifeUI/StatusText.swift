import SwiftUI

/// A status line inside a row, such as "Saved to Photos" under a file's
/// name: text with its symbol inline, so it lines up with the row's other
/// lines. A `Label` would add list-row icon spacing. VoiceOver reads the
/// text only.
public struct StatusText: View {
    private let text: Text
    private let systemImage: String

    /// - Parameters:
    ///   - text: The line, e.g. a message from the model.
    ///   - systemImage: Its SF Symbol, e.g. "checkmark.circle".
    public init(_ text: String, systemImage: String) {
        self.text = Text(verbatim: text)
        self.systemImage = systemImage
    }

    /// A line from the caller's own string catalog.
    public init(_ resource: LocalizedStringResource, systemImage: String) {
        self.text = Text(resource)
        self.systemImage = systemImage
    }

    public var body: some View {
        Text("\(Image(systemName: systemImage)) \(text)", bundle: .module)
            .accessibilityLabel(text)
    }
}
