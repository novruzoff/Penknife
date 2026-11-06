//
//  JobsModelTests.swift
//  PenknifeTests
//

import Foundation
import Testing
import PenknifeCore
import PenknifeUI
import SwiftUI
@testable import Penknife

/// The app's side of job links: a notification tap or penknife:// URL
/// opens the right job, and other links are ignored.
@MainActor
struct JobsModelTests {
    @Test func aJobLinkOpensTheJob() {
        let model = JobsModel(store: nil, registry: .empty)
        let id = UUID()
        model.open(JobLink.url(for: id))
        #expect(model.path == [id])
        #expect(model.openRequest == id)
    }

    // A width change swaps the split view for a stack. The split view's
    // teardown and the new stack's first writes must not close the job;
    // the stack shows it once released, and going back closes it.
    @Test func theOpenJobSurvivesAContainerSwitchAndClosesOnBack() {
        let model = JobsModel(store: nil, registry: .empty)
        let containers = model.containers
        let id = UUID()
        let selection = Binding { model.selectedJob } set: { model.selectedJob = $0 }
        let stackPath = Binding { model.stackPath } set: { model.stackPath = $0 }

        containers.show(.split)
        containers.guarding(selection, in: .split).wrappedValue = id
        #expect(model.selectedJob == id)

        // Regular to compact: the old sidebar clears its selection, and the
        // held stack writes an empty path.
        containers.show(.stack)
        containers.guarding(selection, in: .split).wrappedValue = nil
        #expect(model.selectedJob == id)
        #expect(model.stackPath.isEmpty)
        containers.guarding(stackPath, in: .stack).wrappedValue = []
        #expect(model.selectedJob == id)

        // Once settled, the stack shows the same job.
        containers.release()
        #expect(model.stackPath == [id])

        // Compact to regular: the old stack clears its path; the split
        // view still shows the job.
        containers.show(.split)
        #expect(!containers.holdsStack)
        containers.guarding(stackPath, in: .stack).wrappedValue = []
        #expect(model.selectedJob == id)

        // Back in the stack, going back closes the job.
        containers.show(.stack)
        containers.release()
        containers.guarding(stackPath, in: .stack).wrappedValue = []
        #expect(model.selectedJob == nil)
        #expect(model.path.isEmpty)
    }

    @Test func otherLinksAreIgnored() throws {
        let model = JobsModel(store: nil, registry: .empty)
        model.open(try #require(URL(string: "penknife://tool/linkCleaner")))
        #expect(model.path.isEmpty)
        #expect(model.openRequest == nil)
    }

    @Test func jobsAreReadFromTheStore() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "JobsModelTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileJobStore(root: root)
        let source = root.appending(path: ".source.mov")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: source)
        let job = try await store.create(toolID: "unknown.tool", inputs: [JobInputSource(url: source, kind: .movie)])

        let model = JobsModel(store: store, registry: .empty)
        await model.refresh()
        #expect(model.listing.jobs.map(\.id) == [job.id])
        #expect(model.job(job.id)?.state == .pending)
        // A tool this build does not have is shown by its ID.
        #expect(model.toolTitle(for: job) == "unknown.tool")
    }
}
