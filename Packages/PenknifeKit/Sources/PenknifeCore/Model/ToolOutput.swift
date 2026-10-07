import Foundation
import UniformTypeIdentifiers

/// The result produced by a tool engine's ``ToolEngine/run(_:options:context:)``.
///
/// File outputs point to files inside the work directory provided by the
/// ``ToolContext``. The caller owns the lifetime of those files.
public enum ToolOutput: Sendable {
    case text(String)
    case url(URL)
    case file(URL, contentType: UTType)
    case files([URL])
}
