//
//  JobsModelTests.swift
//  PenknifeTests
//

import Foundation
import Testing
import PenknifeCore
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
