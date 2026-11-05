import Foundation
import UserNotifications

/// What notifications can do for a handed-off job.
public enum JobNotificationPermission: Sendable, Equatable {
    /// The user has not been asked yet.
    case notDetermined
    /// Alerts can be shown.
    case allowed
    /// The user turned notifications off, or they are unavailable.
    case denied
}

/// Posts the "Ready to finish in Penknife" notification. The real one is
/// ``SystemJobNotifier``; tests pass a fake.
public protocol JobNotifying: Sendable {
    func permission() async -> JobNotificationPermission
    /// Shows the system prompt and returns whether alerts are allowed.
    func requestPermission() async -> Bool
    /// Posts the notification that opens `JobLink.url(for: jobID)`.
    func postReady(jobID: UUID, toolTitle: String) async throws
}

/// Hands heavy work from the share extension to the app.
///
/// The extension cannot return results to the app it was opened from, and
/// heavy work does not fit in its time and memory, so it copies the
/// inputs into a pending job and tells the user to finish in Penknife.
/// Results are then exported from the Jobs tab.
public enum JobHandoff {
    /// What the extension tells the user after a handoff.
    public enum Outcome: Sendable, Equatable {
        /// A notification will open the job: "Ready to finish in Penknife".
        case notificationPosted(jobID: UUID)
        /// Notifications are off or failed: "Open Penknife to finish".
        case openAppToFinish(jobID: UUID)

        public var jobID: UUID {
            switch self {
            case .notificationPosted(let id), .openAppToFinish(let id): id
            }
        }
    }

    /// The key in the notification's user info holding the job link.
    public static let linkUserInfoKey = "penknifeJobLink"

    /// Creates a pending job from `inputs` and tells the user how to finish.
    ///
    /// Permission for notifications is asked for only while it is still
    /// undecided, which is the first handoff; after that the user's answer
    /// stands.
    ///
    /// - Throws: Any error copying the inputs; no job is left behind then.
    public static func handOff(
        toolID: ToolID,
        toolTitle: String,
        options: ToolOptions = .empty,
        inputs: [JobInputSource],
        store: FileJobStore,
        notifier: any JobNotifying
    ) async throws -> Outcome {
        let job = try await store.create(toolID: toolID, options: options, inputs: inputs)

        var permission = await notifier.permission()
        if permission == .notDetermined {
            permission = await notifier.requestPermission() ? .allowed : .denied
        }
        guard permission == .allowed else { return .openAppToFinish(jobID: job.id) }

        do {
            try await notifier.postReady(jobID: job.id, toolTitle: toolTitle)
            return .notificationPosted(jobID: job.id)
        } catch {
            return .openAppToFinish(jobID: job.id)
        }
    }
}

/// Posts job notifications with `UNUserNotificationCenter`.
///
/// Usable from the share extension: the notification belongs to Penknife,
/// and tapping it launches the app, which reads the link from the user
/// info and opens the job.
public struct SystemJobNotifier: JobNotifying {
    public init() {}

    public func permission() async -> JobNotificationPermission {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined: return .notDetermined
        case .authorized, .provisional, .ephemeral: return settings.alertSetting == .disabled ? .denied : .allowed
        case .denied: return .denied
        @unknown default: return .denied
        }
    }

    public func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    public func postReady(jobID: UUID, toolTitle: String) async throws {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Ready to finish in Penknife", bundle: .module)
        content.body = String(localized: "Tap to finish \(toolTitle) in the Penknife app.", bundle: .module)
        content.sound = .default
        content.userInfo = [JobHandoff.linkUserInfoKey: JobLink.url(for: jobID).absoluteString]
        // No trigger: delivered right away.
        let request = UNNotificationRequest(identifier: "job-\(jobID.uuidString)", content: content, trigger: nil)
        try await UNUserNotificationCenter.current().add(request)
    }
}
