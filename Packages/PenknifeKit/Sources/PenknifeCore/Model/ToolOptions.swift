/// String-keyed options bag for a tool run.
///
/// All keys and values are strings so the options can be serialized into
/// job-handoff files without loss. Typed tool APIs should convert to and
/// from ``ToolOptions`` at the boundary of their public interface.
public struct ToolOptions: Sendable, Codable, Equatable {
    private var storage: [String: String]

    /// An empty options bag.
    public static let empty = ToolOptions([:])

    public init(_ dictionary: [String: String] = [:]) {
        self.storage = dictionary
    }

    public subscript(key: String) -> String? {
        get { storage[key] }
        set { storage[key] = newValue }
    }
}
