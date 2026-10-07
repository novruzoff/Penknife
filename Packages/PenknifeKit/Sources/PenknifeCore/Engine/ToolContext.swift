import Foundation

/// Where the engine is running.
public enum HostEnvironment: Sendable {
    case app
    case shareExtension
    case appIntent
}

/// Runtime context passed to every ``ToolEngine/run(_:options:context:)`` call.
///
/// The work directory is a temporary folder owned by the caller. Engines
/// should write output files there. Settings access and purchase status
/// will be added in later steps.
public struct ToolContext: Sendable {
    public let host: HostEnvironment
    public let workDirectory: URL

    public init(host: HostEnvironment, workDirectory: URL) {
        self.host = host
        self.workDirectory = workDirectory
    }
}
