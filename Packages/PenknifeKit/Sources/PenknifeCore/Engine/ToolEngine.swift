/// The uniform entry point for running a tool from the share sheet or a
/// job-handoff path.
///
/// Each tool implements this protocol once. The ``run(_:options:context:)``
/// method is the adapter for share-sheet and job-handoff flows; tools also
/// expose their own typed API for in-app use.
///
/// Conforming types must be ``Sendable`` and must not capture main-actor
/// state. Heavy engines should stream from and to files rather than holding
/// large payloads in memory.
public protocol ToolEngine: Sendable {
    /// The static descriptor that identifies the tool and declares its
    /// capabilities.
    static var descriptor: ToolDescriptor { get }

    /// Runs the tool on the given inputs.
    ///
    /// - Parameters:
    ///   - inputs: One or more items to process.
    ///   - options: A string-keyed options bag; typed tool APIs convert
    ///     their parameters into this format at the boundary.
    ///   - context: Runtime context including host environment and a
    ///     temporary work directory for output files.
    /// - Returns: The tool's output.
    func run(
        _ inputs: [ToolInput],
        options: ToolOptions,
        context: ToolContext
    ) async throws -> ToolOutput
}
