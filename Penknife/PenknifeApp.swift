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
