//
//  JobExecution.swift
//  Penknife
//

import BackgroundTasks
import Foundation
import PenknifeCore

/// Runs the job queue, preferably as a continued processing task so it
/// can finish after the user leaves the app.
///
/// `BGContinuedProcessingTaskRequest` (BackgroundTasks, iOS 26) is for
/// work the user started, which handed-off jobs are: the user chose to
/// finish them in Penknife. It must be submitted while the app is in the
/// foreground, shows the system's progress UI, and must report progress;
/// the identifier matches `$(PRODUCT_BUNDLE_IDENTIFIER).jobs.*` in
/// `BGTaskSchedulerPermittedIdentifiers` (Info.plist). When the system
/// refuses it (the Simulator never supports it, background work may be
/// off, or the system is busy), the queue runs while the app is active
/// instead, and anything not finished resumes at the next activation.
/// If the system ends the task early, the current job goes back to
/// pending rather than being marked cancelled.
@MainActor
final class JobExecution {
    private let runner: JobRunner
    /// Whether a run, in either form, is in progress.
    private var isActive = false
    /// The continued processing task while one runs.
    private var backgroundTask: BGContinuedProcessingTask?

    /// Units of the system progress per job; progress is per job, not
    /// per queue, since jobs are added while it runs.
    private static let progressUnits: Int64 = 1000

    init(runner: JobRunner) {
        self.runner = runner
    }

    /// Starts running pending jobs unless a run is already going.
    func start(title: String, subtitle: String) {
        guard !isActive else { return }
        isActive = true
        Task {
            if await !submitContinuedProcessingTask(title: title, subtitle: subtitle) {
                // Not available here: run while the app is active.
                await runner.runPending()
                isActive = false
            }
        }
    }

    /// Mirrors a job's progress in the system's progress UI.
    func reportProgress(_ job: Job) {
        guard let backgroundTask, job.state == .running else { return }
        backgroundTask.progress.totalUnitCount = Self.progressUnits
        backgroundTask.progress.completedUnitCount = Int64(job.progress * Double(Self.progressUnits))
    }

    /// Registers and submits a continued processing task that runs the
    /// queue. Returns whether the system accepted it.
    private func submitContinuedProcessingTask(title: String, subtitle: String) async -> Bool {
        guard let bundleID = Bundle.main.bundleIdentifier else { return false }
        // A new identifier each time: registering one twice ends the app.
        let identifier = "\(bundleID).jobs.\(UUID().uuidString)"

        // The handler runs on the main queue, so it can use this object.
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { [weak self] task in
            guard let task = task as? BGContinuedProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            MainActor.assumeIsolated {
                self?.run(task)
            }
        }
        guard registered else { return false }

        let request = BGContinuedProcessingTaskRequest(identifier: identifier, title: title, subtitle: subtitle)
        // Fail rather than wait in a queue: if it cannot start now, the
        // jobs run in the foreground straight away instead.
        request.strategy = .fail
        do {
            if #available(iOS 27.0, *) {
                try await BGTaskScheduler.shared.submitTaskRequest(request)
            } else {
                try BGTaskScheduler.shared.submit(request)
            }
            return true
        } catch {
            return false
        }
    }

    /// Runs the queue inside the continued processing task.
    private func run(_ task: BGContinuedProcessingTask) {
        backgroundTask = task
        task.progress.totalUnitCount = Self.progressUnits
        task.progress.completedUnitCount = 0
        let runner = runner
        task.expirationHandler = {
            // The system needs the time back: stop, and resume later.
            Task { await runner.interrupt() }
        }
        Task {
            await runner.runPending()
            task.setTaskCompleted(success: true)
            backgroundTask = nil
            isActive = false
        }
    }
}
