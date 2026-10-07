import Foundation

/// A single input item passed to a tool engine's ``ToolEngine/run(_:options:context:)``.
///
/// File-based cases (``imageFile(_:)``, ``pdfFile(_:)``, ``movieFile(_:)``)
/// always carry file URLs pointing to on-disk locations — never in-memory
/// `Data`. Engines that need raw bytes should read the file themselves so
/// large payloads are never held entirely in memory.
public enum ToolInput: Sendable {
    case url(URL)
    case text(String)
    case imageFile(URL)
    case pdfFile(URL)
    case movieFile(URL)

    /// The ``SharedItemKind`` that corresponds to this input.
    public var kind: SharedItemKind {
        switch self {
        case .url: .url
        case .text: .text
        case .imageFile: .image
        case .pdfFile: .pdf
        case .movieFile: .movie
        }
    }
}
