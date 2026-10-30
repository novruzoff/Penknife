import Foundation
import Photos
import Testing
@testable import PhotoPrivacy

/// A photo library that records what it was asked to do. Authorization
/// answers and per-file failures are set up front.
@MainActor
private final class FakePhotoLibrary: PhotoLibraryWriting {
    var status: PHAuthorizationStatus
    var statusAfterRequest: PHAuthorizationStatus
    var failingFiles: Set<URL> = []
    private(set) var requestCount = 0
    private(set) var added: [URL] = []

    init(status: PHAuthorizationStatus, statusAfterRequest: PHAuthorizationStatus = .authorized) {
        self.status = status
        self.statusAfterRequest = statusAfterRequest
    }

    func authorizationStatus() -> PHAuthorizationStatus { status }

    func requestAuthorization() async -> PHAuthorizationStatus {
        requestCount += 1
        status = statusAfterRequest
        return status
    }

    func addPhoto(at url: URL) async throws {
        if failingFiles.contains(url) {
            throw CocoaError(.fileReadCorruptFile)
        }
        added.append(url)
    }
}

private let files = (1...3).map { URL(filePath: "/tmp/Photo \($0) (clean).jpg") }

@MainActor
@Test(arguments: [PHAuthorizationStatus.authorized, .limited])
func allowedAccessSavesEveryFile(status: PHAuthorizationStatus) async {
    let library = FakePhotoLibrary(status: status)
    let saver = PhotoLibrarySaver(library: library)

    await saver.save(files)

    #expect(library.added == files)
    #expect(library.requestCount == 0)
    #expect(saver.summary == .init(saved: 3, failed: 0))
    #expect(saver.summary?.message == "Saved 3 photos to Photos.")
    #expect(files.allSatisfy { saver.outcomes[$0] == .saved })
    #expect(saver.accessProblem == nil)
}

@MainActor
@Test func partialFailureIsCountedAndReportedPerPhoto() async {
    let library = FakePhotoLibrary(status: .authorized)
    library.failingFiles = [files[1]]
    let saver = PhotoLibrarySaver(library: library)

    await saver.save(files)

    // The failure does not stop the remaining files.
    #expect(library.added == [files[0], files[2]])
    #expect(saver.summary == .init(saved: 2, failed: 1))
    #expect(saver.summary?.message == "Saved 2 of 3 photos. 1 could not be saved.")
    #expect(saver.outcomes[files[0]] == .saved)
    #expect(saver.outcomes[files[2]] == .saved)
    guard case .failed(let message) = saver.outcomes[files[1]] else {
        Issue.record("Expected a failure for the second file")
        return
    }
    #expect(!message.isEmpty)
}

@MainActor
@Test func everyFileFailingIsReported() async {
    let library = FakePhotoLibrary(status: .authorized)
    library.failingFiles = Set(files)
    let saver = PhotoLibrarySaver(library: library)

    await saver.save(files)

    #expect(saver.summary == .init(saved: 0, failed: 3))
    #expect(saver.summary?.message == "None of the 3 photos could be saved.")
}

@MainActor
@Test(arguments: [
    (PHAuthorizationStatus.denied, PhotoLibrarySaver.AccessProblem.denied),
    (.restricted, .restricted),
])
func blockedAccessSavesNothingAndExplains(status: PHAuthorizationStatus, problem: PhotoLibrarySaver.AccessProblem) async {
    let library = FakePhotoLibrary(status: status)
    let saver = PhotoLibrarySaver(library: library)

    await saver.save(files)

    #expect(library.added.isEmpty)
    #expect(library.requestCount == 0)
    #expect(saver.accessProblem == problem)
    #expect(saver.summary == nil)
    #expect(!problem.message.isEmpty)
}

@MainActor
@Test func undecidedAccessAsksThenSaves() async {
    let library = FakePhotoLibrary(status: .notDetermined, statusAfterRequest: .authorized)
    let saver = PhotoLibrarySaver(library: library)

    await saver.save([files[0]])

    #expect(library.requestCount == 1)
    #expect(library.added == [files[0]])
    #expect(saver.summary?.message == "Saved 1 photo to Photos.")
}

@MainActor
@Test func undecidedAccessThatIsDeniedSavesNothing() async {
    let library = FakePhotoLibrary(status: .notDetermined, statusAfterRequest: .denied)
    let saver = PhotoLibrarySaver(library: library)

    await saver.save(files)

    #expect(library.requestCount == 1)
    #expect(library.added.isEmpty)
    #expect(saver.accessProblem == .denied)
}

@MainActor
@Test func resetForgetsTheLastSave() async {
    let saver = PhotoLibrarySaver(library: FakePhotoLibrary(status: .authorized))
    await saver.save(files)
    saver.reset()
    #expect(saver.outcomes.isEmpty)
    #expect(saver.summary == nil)
    #expect(saver.accessProblem == nil)
}
