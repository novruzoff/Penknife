import Foundation
import Observation

/// One network check started by a tap: its result or error, and whether
/// it is running.
///
/// A new start or ``cancel()`` moves to a new generation, so a check that
/// finishes late never replaces a newer result.
@MainActor
@Observable
final class NetworkRun<Value: Sendable> {
    private(set) var value: Value?
    private(set) var error: String?
    private(set) var isRunning = false

    @ObservationIgnored private(set) var generation = 0
    @ObservationIgnored private var task: Task<Void, Never>?

    /// Runs `work` off the main actor and publishes what it returns.
    func start(_ work: @escaping @Sendable () async throws -> Value) {
        task?.cancel()
        generation += 1
        let run = generation
        value = nil
        error = nil
        isRunning = true
        task = Task {
            let result = await Self.perform(work)
            guard run == generation else { return }
            isRunning = false
            switch result {
            case .success(let value): self.value = value
            case .failure(let error): self.error = error.localizedDescription
            }
        }
    }

    /// Stops the check; nothing it finds afterwards is shown.
    func cancel() {
        task?.cancel()
        task = nil
        generation += 1
        isRunning = false
    }

    /// Forgets the last result and error and stops a running check, e.g.
    /// when the input changes: what is shown always belongs to the input
    /// shown.
    func clear() {
        cancel()
        value = nil
        error = nil
    }

    /// Stops a running check because the width changed and its screen is
    /// being created again, and says so; the input is kept by the caller.
    func interrupt() {
        guard isRunning else { return }
        cancel()
        error = String(localized: "Stopped because the screen size changed. Start the check again to see its result.", bundle: .module)
    }

    /// Waits for the current check; tests use it.
    func wait() async {
        await task?.value
    }

    @concurrent
    nonisolated static func perform(_ work: @Sendable () async throws -> Value) async -> Result<Value, any Error> {
        do {
            return .success(try await work())
        } catch {
            return .failure(error)
        }
    }
}
