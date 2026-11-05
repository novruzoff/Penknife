import Foundation

/// Where the engine is running.
public enum HostEnvironment: Sendable {
    case app
    case shareExtension
    case appIntent
}

/// Receives an engine's progress as a fraction from 0 to 1.
///
/// Long-running engines (video, large PDFs) call it as they go; the job
/// runner turns it into the Jobs tab's progress bar and the system's
/// background-task progress. Calls may come from any thread.
public struct ProgressReporter: Sendable {
    private let report: @Sendable (Double) -> Void

    public init(_ report: @escaping @Sendable (Double) -> Void) {
        self.report = report
    }

    /// Reports `fraction`, clamped to 0...1; non-finite values are ignored.
    public func callAsFunction(_ fraction: Double) {
        guard fraction.isFinite else { return }
        report(min(max(fraction, 0), 1))
    }
}

/// Runtime context passed to every ``ToolEngine/run(_:options:context:)`` call.
///
/// The work directory is a temporary folder owned by the caller. Engines
/// should write output files there. Engines that can run for a long time
/// report through ``progress`` and check `Task.isCancelled`; a cancelled
/// engine throws `CancellationError`, and the caller deletes whatever it
/// wrote.
public struct ToolContext: Sendable {
    public let host: HostEnvironment
    public let workDirectory: URL
    /// Where to report progress, or `nil` when nobody is watching.
    public let progress: ProgressReporter?

    public init(host: HostEnvironment, workDirectory: URL, progress: ProgressReporter? = nil) {
        self.host = host
        self.workDirectory = workDirectory
        self.progress = progress
    }

    /// Reports progress when someone is watching; otherwise does nothing.
    public func reportProgress(_ fraction: Double) {
        progress?(fraction)
    }
}
