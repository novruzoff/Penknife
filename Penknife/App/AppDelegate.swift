//
//  AppDelegate.swift
//  Penknife
//

import UIKit
import UserNotifications
import PenknifeCore

/// Receives taps on the "Ready to finish in Penknife" notification posted
/// by the share extension and passes the job link to the app.
///
/// The notification center's delegate must be set before launching
/// finishes (UNUserNotificationCenter.h), which only an app delegate can
/// guarantee in a SwiftUI app.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// Opens a job link; set by the app once its model exists. Links that
    /// arrive earlier, e.g. the tap that launched the app, wait here.
    var openLink: ((URL) -> Void)? {
        didSet {
            guard let openLink else { return }
            pendingLinks.forEach(openLink)
            pendingLinks = []
        }
    }

    private var pendingLinks: [URL] = []

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    // Both delegate methods are main-actor isolated, like the rest of this
    // class. For the async forms Swift calls UIKit's completion handler
    // where the method returns; a `nonisolated` method returned on a
    // background thread, and UIKit's snapshot update in that handler
    // asserts the main thread, which ended the app when a notification
    // was tapped (crash report of 2026-11-08 00:10).

    /// Shows the banner even while Penknife is open.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    /// A tap on the notification opens its job.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let string = response.notification.request.content.userInfo[JobHandoff.linkUserInfoKey] as? String,
              let url = URL(string: string)
        else { return }
        receive(url)
    }

    private func receive(_ url: URL) {
        if let openLink {
            openLink(url)
        } else {
            pendingLinks.append(url)
        }
    }
}
