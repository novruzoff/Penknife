//
//  JobsModel.swift
//  Penknife
//

import Foundation
import Observation
import PenknifeCore
import PenknifeUI

/// The state behind the Jobs tab: every job in the shared store, kept up
/// to date by the runner, plus the actions the screens offer.
///
/// Jobs are created by the share extension in another process, so the
/// list is read again whenever the app becomes active.
@Observable
final class JobsModel {
    /// The jobs and unreadable folders, as last read.
    private(set) var listing: JobListing = .empty

    /// Why the store could not be opened, e.g. a missing App Group.
    private(set) var storeProblem: String?

    /// A problem with the last action, shown as an alert.
    var actionError: String?

    /// The Jobs tab's navigation path, so a job link can open a job.
    var path: [UUID] = []

    /// The job shown in the split view's detail on regular width: the
    /// path's last job, so both layouts show the same one.
    var selectedJob: UUID? {
        get { path.last }
        set { path = newValue.map { [$0] } ?? [] }
    }

    /// The Jobs tab's stack or split view; keeps the open job across a
    /// width change.
    @ObservationIgnored let containers = NavigationContainerSwitch()

    /// The compact stack's path: ``path``, but empty while a stack that
    /// replaced the split view is held, and its writes then keep the job.
    var stackPath: [UUID] {
        get { containers.holdsStack ? [] : path }
        set {
            guard !containers.holdsStack else { return }
            path = newValue
        }
    }

    /// Set when a job link arrives, so the root view switches to Jobs.
    var openRequest: UUID?

    let store: FileJobStore?
    let runner: JobRunner?
    private let registry: ToolRegistry
    @ObservationIgnored private var execution: JobExecution?
    @ObservationIgnored private var queueObserver: (any NSObjectProtocol)?

    init(store: FileJobStore?, registry: ToolRegistry, storeProblem: String? = nil) {
        self.store = store
        self.registry = registry
        self.storeProblem = storeProblem
        if let store {
            runner = JobRunner(store: store, engineLookup: { registry.engine(for: $0) })
        } else {
            runner = nil
        }
        execution = runner.map { JobExecution(runner: $0) }
    }

    /// The store in the App Group container; a missing container is
    /// reported on the Jobs tab rather than stopping the app.
    static func live(registry: ToolRegistry) -> JobsModel {
        do {
            return JobsModel(store: try FileJobStore.appGroup(), registry: registry)
        } catch {
            return JobsModel(store: nil, registry: registry, storeProblem: error.localizedDescription)
        }
    }

    // MARK: - Reading

    /// The job with `id`, as last read.
    func job(_ id: UUID) -> Job? {
        listing.jobs.first { $0.id == id }
    }

    /// The tool's title for a job, or its raw ID when the tool is gone.
    func toolTitle(for job: Job) -> String {
        registry.descriptor(for: job.toolID).map { String(localized: $0.title) } ?? job.toolID.rawValue
    }

    /// The tool's symbol for a job, or a generic one when the tool is gone.
    func toolSymbol(for job: Job) -> String {
        registry.descriptor(for: job.toolID)?.systemImage ?? "gearshape"
    }

    /// The URLs of a done job's outputs.
    func outputURLs(of job: Job) -> [URL] {
        store?.outputURLs(of: job) ?? []
    }

    /// Reads the store again.
    func refresh() async {
        guard let store else { return }
        listing = await store.listing()
    }

    // MARK: - Lifecycle

    /// Called at launch: removes finished jobs older than a week and starts
    /// following the runner and jobs queued by tool screens.
    func start() async {
        guard let store, let runner else { return }
        queueObserver = NotificationCenter.default.addObserver(forName: JobQueueSignal.name, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.activate() }
        }
        await runner.setObserver { [weak self] id, job in
            Task { @MainActor in self?.apply(id, job) }
        }
        await store.purge()
        await refresh()
    }

    /// Called whenever the app becomes active: reads jobs the extension
    /// handed off and runs the pending ones, one at a time.
    func activate() async {
        await refresh()
        guard listing.jobs.contains(where: { $0.state == .pending || $0.state == .running }) else { return }
        execution?.start(title: String(localized: "Finishing in Penknife"), subtitle: pendingSubtitle)
    }

    /// Opens the job a `penknife://job/<id>` link names.
    func open(_ url: URL) {
        guard let id = JobLink.jobID(from: url) else { return }
        openRequest = id
        path = [id]
    }

    private var pendingSubtitle: String {
        let pending = listing.jobs.filter { $0.state == .pending }
        guard pending.count == 1, let job = pending.first else {
            return String(localized: "\(pending.count) jobs waiting")
        }
        return toolTitle(for: job)
    }

    /// Applies one change from the runner.
    private func apply(_ id: UUID, _ job: Job?) {
        guard let job else {
            listing.jobs.removeAll { $0.id == id }
            return
        }
        if let index = listing.jobs.firstIndex(where: { $0.id == id }) {
            listing.jobs[index] = job
        } else {
            listing.jobs.insert(job, at: 0)
        }
        execution?.reportProgress(job)
    }

    // MARK: - Actions

    func cancel(_ job: Job) async {
        await runner?.cancel(job.id)
    }

    func retry(_ job: Job) async {
        guard let runner else { return }
        do {
            // Saves the job as pending, then runs the queue; the observer
            // keeps the list current meanwhile.
            try await runner.retry(job.id)
        } catch {
            actionError = error.localizedDescription
        }
        await refresh()
    }

    func delete(_ job: Job) async {
        do {
            try await runner?.delete(job.id)
            path.removeAll { $0 == job.id }
        } catch {
            actionError = error.localizedDescription
        }
        await refresh()
    }

    func deleteUnreadable(_ item: UnreadableJob) async {
        do {
            try await store?.deleteUnreadable(item.id)
        } catch {
            actionError = error.localizedDescription
        }
        await refresh()
    }
}
