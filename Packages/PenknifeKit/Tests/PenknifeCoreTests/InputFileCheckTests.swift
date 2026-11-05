import Foundation
import Testing
@testable import PenknifeCore

// The pre-check engines run before ImageIO and other frameworks, so
// missing, unreadable and empty files give the same error on every iOS
// version.

/// Runs `body` with a fresh folder that is deleted afterwards.
private func withFolder(_ body: (URL) throws -> Void) throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "InputFileCheckTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try body(folder)
}

@Test func aFileWithBytesHasNoProblem() throws {
    try withFolder { folder in
        let file = folder.appending(path: "one.bin")
        try Data([1]).write(to: file)
        #expect(InputFileCheck.problem(at: file) == nil)
    }
}

@Test func aZeroByteFileIsEmpty() throws {
    try withFolder { folder in
        let file = folder.appending(path: "empty.png")
        try Data().write(to: file)
        #expect(InputFileCheck.problem(at: file) == .empty)
    }
}

@Test func aMissingFileIsUnreadable() throws {
    try withFolder { folder in
        #expect(InputFileCheck.problem(at: folder.appending(path: "missing.jpg")) == .unreadable)
    }
}

@Test func aFolderIsUnreadable() throws {
    try withFolder { folder in
        #expect(InputFileCheck.problem(at: folder) == .unreadable)
    }
}

@Test func aFileWithoutReadPermissionIsUnreadable() throws {
    try withFolder { folder in
        let file = folder.appending(path: "locked.jpg")
        try Data([1, 2, 3]).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path(percentEncoded: false))
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path(percentEncoded: false)) }
        #expect(InputFileCheck.problem(at: file) == .unreadable)
    }
}
