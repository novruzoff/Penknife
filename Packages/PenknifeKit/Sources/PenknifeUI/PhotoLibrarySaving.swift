import Foundation
import Observation
import Photos
import UniformTypeIdentifiers

/// Adds files to the photo library. The real one is ``SystemPhotoLibrary``;
/// tests pass a fake so no permission prompt or library is involved.
@MainActor
protocol PhotoLibraryWriting {
    /// The current add-only authorization status.
    func authorizationStatus() -> PHAuthorizationStatus

    /// Asks for add-only access, showing the system prompt when the user
    /// has not decided yet, and returns the resulting status.
    func requestAuthorization() async -> PHAuthorizationStatus

    /// Adds the image or video file at `url` to the library as a new
    /// photo or video.
    func addPhoto(at url: URL) async throws
}

/// The device's photo library, used with add-only access only.
///
/// Add-only access lets Penknife add photos but never read, list or
/// change any photo in the library, so no read access is ever requested.
struct SystemPhotoLibrary: PhotoLibraryWriting {
    func authorizationStatus() -> PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .addOnly)
    }

    func requestAuthorization() async -> PHAuthorizationStatus {
        await PHPhotoLibrary.requestAuthorization(for: .addOnly)
    }

    func addPhoto(at url: URL) async throws {
        // The file's bytes are added as they are, so the photo keeps the
        // cleaned copy's metadata exactly. Photos copies the file; the
        // copy in the work directory stays in place until it is deleted.
        let resource: PHAssetResourceType = PhotoLibrarySaver.isVideo(url) ? .video : .photo
        // Photos runs the change block on its own serial queue
        // (PHPhotoLibrary.h), never on the main thread. Written plainly
        // here it would inherit this type's main-actor isolation, and
        // Swift 6's executor check would stop the app when Photos calls
        // it. @Sendable makes it nonisolated; it only captures the URL and
        // the resource type, which are both Sendable.
        try await PHPhotoLibrary.shared().performChanges { @Sendable in
            PHAssetCreationRequest.forAsset().addResource(with: resource, fileURL: url, options: nil)
        }
    }
}

/// Saves files, such as cleaned or converted copies and compressed videos,
/// to the photo library and keeps what happened to each one. Used by the
/// in-app screens of Photo Privacy and Image Tools and by the Jobs tab;
/// never by the share extension.
///
/// Every file is saved on its own, so one failure never hides the others:
/// the outcome of each file and a summary of the whole save are kept
/// until the next save or ``reset()``.
@MainActor
@Observable
public final class PhotoLibrarySaver {
    /// What happened to one file.
    public enum Outcome: Equatable, Sendable {
        case saved
        case failed(message: String)
    }

    /// Why nothing could be saved.
    public enum AccessProblem: Equatable, Sendable {
        /// The user turned off adding photos for Penknife.
        case denied
        /// Adding photos is blocked on this device, e.g. by Screen Time
        /// or device management, and the user may be unable to change it.
        case restricted
        /// A status this version of Penknife does not know.
        case unknown

        /// The explanation shown with the Open Settings button.
        public var message: String {
            switch self {
            case .denied:
                String(localized: "Penknife isn't allowed to add photos. You can allow it in Settings under Penknife > Photos.", bundle: .module)
            case .restricted:
                String(localized: "Adding photos is restricted on this iPhone, for example by Screen Time or device management.", bundle: .module)
            case .unknown:
                String(localized: "Penknife can't add photos with the current Photos permission. You can check it in Settings under Penknife > Photos.", bundle: .module)
            }
        }
    }

    /// What a save held, for its wording.
    public enum Media: Equatable, Sendable {
        case photos
        case videos
        /// Photos and videos together.
        case items
    }

    /// The counts of the last save.
    public struct Summary: Equatable, Sendable {
        public let saved: Int
        public let failed: Int
        public let media: Media

        public init(saved: Int, failed: Int, media: Media = .photos) {
            self.saved = saved
            self.failed = failed
            self.media = media
        }

        /// One line for the screen, e.g. "Saved 2 of 3 photos. 1 could
        /// not be saved."
        public var message: String {
            switch media {
            case .photos: photoMessage
            case .videos: videoMessage
            case .items: itemMessage
            }
        }

        private var videoMessage: String {
            if failed == 0 {
                return saved == 1
                    ? String(localized: "Saved 1 video to Photos.", bundle: .module)
                    : String(localized: "Saved \(saved) videos to Photos.", bundle: .module)
            }
            if saved == 0 {
                return failed == 1
                    ? String(localized: "The video could not be saved.", bundle: .module)
                    : String(localized: "None of the \(failed) videos could be saved.", bundle: .module)
            }
            let total = saved + failed
            return String(localized: "Saved \(saved) of \(total) videos. \(failed) could not be saved.", bundle: .module)
        }

        private var itemMessage: String {
            if failed == 0 {
                return String(localized: "Saved \(saved) items to Photos.", bundle: .module)
            }
            if saved == 0 {
                return String(localized: "None of the \(failed) items could be saved.", bundle: .module)
            }
            let total = saved + failed
            return String(localized: "Saved \(saved) of \(total) items. \(failed) could not be saved.", bundle: .module)
        }

        private var photoMessage: String {
            if failed == 0 {
                return saved == 1
                    ? String(localized: "Saved 1 photo to Photos.", bundle: .module)
                    : String(localized: "Saved \(saved) photos to Photos.", bundle: .module)
            }
            if saved == 0 {
                return failed == 1
                    ? String(localized: "The photo could not be saved.", bundle: .module)
                    : String(localized: "None of the \(failed) photos could be saved.", bundle: .module)
            }
            let total = saved + failed
            return failed == 1
                ? String(localized: "Saved \(saved) of \(total) photos. 1 could not be saved.", bundle: .module)
                : String(localized: "Saved \(saved) of \(total) photos. \(failed) could not be saved.", bundle: .module)
        }
    }

    /// The outcome for each file of the last save, keyed by file URL.
    public private(set) var outcomes: [URL: Outcome] = [:]

    /// The counts of the last save that ran.
    public private(set) var summary: Summary?

    /// Set when the last attempt stopped because access was not given.
    public private(set) var accessProblem: AccessProblem?

    /// Whether a save is in progress.
    public private(set) var isSaving = false

    private let library: any PhotoLibraryWriting

    /// Creates a saver for `library`, or for the device's photo library
    /// when `nil`; tests pass a fake. The real library is built here
    /// rather than as a default argument, which would be evaluated outside
    /// the main actor.
    init(library: (any PhotoLibraryWriting)?) {
        self.library = library ?? SystemPhotoLibrary()
    }

    /// Creates a saver for the device's photo library.
    public convenience init() {
        self.init(library: nil)
    }

    /// Saves each file as a new photo, asking for add-only access first
    /// when the user has not decided yet.
    ///
    /// Authorized and limited access both allow saving. Denied and
    /// restricted access save nothing and set ``accessProblem``.
    public func save(_ files: [URL]) async {
        guard !isSaving, !files.isEmpty else { return }
        isSaving = true
        defer { isSaving = false }
        reset()

        var status = library.authorizationStatus()
        if status == .notDetermined {
            status = await library.requestAuthorization()
        }
        switch status {
        case .authorized, .limited:
            break
        case .denied:
            accessProblem = .denied
            return
        case .restricted:
            accessProblem = .restricted
            return
        case .notDetermined:
            // The prompt was dismissed without a choice; nothing to report.
            return
        @unknown default:
            // A status this version does not know; treat it as no access
            // rather than try to save.
            accessProblem = .unknown
            return
        }

        var saved = 0
        for file in files {
            do {
                try await library.addPhoto(at: file)
                outcomes[file] = .saved
                saved += 1
            } catch {
                outcomes[file] = .failed(message: error.localizedDescription)
            }
        }
        summary = Summary(saved: saved, failed: files.count - saved, media: Self.media(of: files))
    }

    /// Whether `url` names a video file, by its extension.
    nonisolated static func isVideo(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) ?? false
    }

    /// Whether `url` is a photo or video that Photos can take.
    public nonisolated static func canSave(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .image) || type.conforms(to: .movie)
    }

    /// The wording for a save of `files`.
    nonisolated static func media(of files: [URL]) -> Media {
        let videos = files.filter(isVideo).count
        if videos == 0 { return .photos }
        return videos == files.count ? .videos : .items
    }

    /// Forgets the last save, e.g. when the cleaned copies are replaced
    /// and the old outcomes no longer describe them.
    public func reset() {
        outcomes = [:]
        summary = nil
        accessProblem = nil
    }
}
