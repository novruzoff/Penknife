//
//  PenknifeApp.swift
//  Penknife
//
//  Created by novruzoff on 2026-10-05.
//

import SwiftUI
import PenknifeCore

@main
struct PenknifeApp: App {
    /// Receives taps on job notifications.
    @UIApplicationDelegateAdaptor private var appDelegate: AppDelegate

    /// Tracks foreground/background transitions for the app's scenes.
    @Environment(\.scenePhase) private var scenePhase

    /// Shared dependencies, built once when the app launches.
    private let dependencies = AppDependencies.live()

    init() {
        // Successful exports count toward the App Store review request in
        // the app only; the share extension never turns this on. Debug
        // builds, which UI tests run, keep it off unless launched with
        // -review-prompt: there the system shows the review dialog on every
        // request, which would cover the screen under test.
        #if DEBUG
        ReviewPrompt.shared.isEnabled = ProcessInfo.processInfo.arguments.contains("-review-prompt")
        #else
        ReviewPrompt.shared.isEnabled = true
        #endif

        // Backstop for scratch folders that were never deleted, e.g. after
        // a crash. At launch no screen of this process has created one yet,
        // so every work directory in the app's temporary folder is left
        // over from an earlier run. The share extension has its own
        // temporary folder and purges it itself.
        // Work directory names record whole seconds, so the cutoff is the
        // launch time rounded down: anything this run creates, even within
        // its first second, is never older than that.
        let launchSecond = Date(timeIntervalSince1970: Date.now.timeIntervalSince1970.rounded(.down))
        Task.detached(priority: .utility) {
            try? WorkDirectory.purge(in: WorkDirectory.temporaryParent(), olderThan: launchSecond)
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .appDependencies(dependencies)
                // penknife://job/<id>, e.g. from the job notification.
                .onOpenURL { url in
                    dependencies.jobs.open(url)
                }
                .task {
                    appDelegate.openLink = { [jobs = dependencies.jobs] url in jobs.open(url) }
                    #if DEBUG
                    // Only with the UI-test launch argument.
                    await dependencies.jobs.seedForUITestsIfRequested()
                    #endif
                    // Removes finished jobs older than 7 days.
                    await dependencies.jobs.start()
                    await dependencies.jobs.activate()
                }
        }
        .onChange(of: scenePhase) { _, newPhase in
            // The Share Extension runs in another process and may have
            // changed shared settings, or handed off jobs, while the app
            // was in the background.
            if newPhase == .active {
                dependencies.settings.reload()
                Task { await dependencies.jobs.activate() }
            }
        }
    }
}
