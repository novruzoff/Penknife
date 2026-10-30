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
    /// Tracks foreground/background transitions for the app's scenes.
    @Environment(\.scenePhase) private var scenePhase

    /// Shared dependencies, built once when the app launches.
    private let dependencies = AppDependencies.live()

    init() {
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
        }
        .onChange(of: scenePhase) { _, newPhase in
            // The Share Extension runs in another process and may have
            // changed shared settings while the app was in the background.
            if newPhase == .active {
                dependencies.settings.reload()
            }
        }
    }
}
