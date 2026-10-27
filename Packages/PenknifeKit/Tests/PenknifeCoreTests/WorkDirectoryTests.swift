import Foundation
import Testing
@testable import PenknifeCore

/// Creates a fresh parent folder for work directories, runs `body` with it
/// and removes it afterwards.
private func withParent(_ body: (URL) throws -> Void) throws {
    let parent = FileManager.default.temporaryDirectory.appending(path: "WorkDirectoryTests-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: parent) }
    try body(parent)
}

private func exists(_ url: URL) -> Bool {
    FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
}

@Test func createMakesDirectoryExcludedFromBackup() throws {
    try withParent { parent in
        let directory = try WorkDirectory.create(in: parent)

        var isDirectory: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: directory.url.path(percentEncoded: false), isDirectory: &isDirectory))
        #expect(isDirectory.boolValue)
        #expect(directory.url.deletingLastPathComponent().standardizedFileURL == parent.standardizedFileURL)

        // Read the flag from a fresh URL so no cached value is returned.
        let values = try URL(filePath: directory.url.path(percentEncoded: false))
            .resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }
}

@Test func createUsesUniqueNames() throws {
    try withParent { parent in
        let directories = try (0..<20).map { _ in try WorkDirectory.create(in: parent) }
        #expect(Set(directories.map(\.url.lastPathComponent)).count == directories.count)
    }
}

@Test func removeDeletesDirectoryAndContents() throws {
    try withParent { parent in
        let directory = try WorkDirectory.create(in: parent)
        try Data("scratch".utf8).write(to: directory.url.appending(path: "file.txt"))

        try directory.remove()
        #expect(!exists(directory.url))
    }
}

@Test func purgeRemovesOnlyOldWorkDirectories() throws {
    try withParent { parent in
        let now = Date.now
        let old = try WorkDirectory.create(in: parent, createdAt: now.addingTimeInterval(-2 * 24 * 60 * 60))
        let recent = try WorkDirectory.create(in: parent, createdAt: now.addingTimeInterval(-60 * 60))
        let current = try WorkDirectory.create(in: parent)

        // Entries that were not made by WorkDirectory are never touched.
        let unrelated = parent.appending(path: "notes")
        try FileManager.default.createDirectory(at: unrelated, withIntermediateDirectories: false)
        let unrelatedNumbered = parent.appending(path: "1000-not-a-uuid")
        try FileManager.default.createDirectory(at: unrelatedNumbered, withIntermediateDirectories: false)

        try WorkDirectory.purge(in: parent, olderThan: now.addingTimeInterval(-24 * 60 * 60))

        #expect(!exists(old.url))
        #expect(exists(recent.url))
        #expect(exists(current.url))
        #expect(exists(unrelated))
        #expect(exists(unrelatedNumbered))
    }
}

@Test func purgeOfMissingParentDoesNothing() throws {
    let missing = FileManager.default.temporaryDirectory.appending(path: "WorkDirectoryTests-missing-\(UUID().uuidString)")
    try WorkDirectory.purge(in: missing, olderThan: .now)
    #expect(!exists(missing))
}

@Test func creationDateRoundTripsThroughName() throws {
    try withParent { parent in
        let date = Date(timeIntervalSince1970: 1_767_225_600)
        let directory = try WorkDirectory.create(in: parent, createdAt: date)
        #expect(WorkDirectory.creationDate(fromName: directory.url.lastPathComponent) == date)
    }
}

@Test func temporaryParentIsInsideTemporaryDirectory() {
    let parent = WorkDirectory.temporaryParent()
    #expect(parent.lastPathComponent == "PenknifeWork")
    #expect(parent.deletingLastPathComponent().standardizedFileURL == FileManager.default.temporaryDirectory.standardizedFileURL)
}
