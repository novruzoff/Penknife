//
//  RootView.swift
//  Penknife
//

import SwiftUI
import PenknifeCore

/// The top-level tabs of the app.
enum AppTab: Hashable {
    case tools
    case jobs
    case settings
    case search
}

/// The app's root: a system tab bar with one navigation stack per tab.
struct RootView: View {
    /// The currently selected tab; the app opens on Tools.
    @State private var selection: AppTab = .tools

    @Environment(JobsModel.self) private var jobs
    @Environment(ObservableSettings.self) private var settings
    @State private var isShowingGuide = false

    var body: some View {
        TabView(selection: $selection) {
            // Browse all tools grouped by category.
            Tab("Tools", systemImage: "wrench.and.screwdriver", value: .tools) {
                NavigationStack {
                    ToolListView()
                }
            }

            // Heavy work handed off from the share sheet.
            Tab("Jobs", systemImage: "tray", value: .jobs) {
                JobsTab()
            }

            // Privacy statement and app information.
            Tab("Settings", systemImage: "gear", value: .settings) {
                NavigationStack {
                    SettingsView()
                }
            }

            // The search role places this tab in the system search position.
            Tab(value: .search, role: .search) {
                NavigationStack {
                    ToolSearchView()
                }
            }
        }
        // The guide is shown once, at first launch.
        .onAppear {
            if !settings[IntroSettings.hasSeenKey] { isShowingGuide = true }
        }
        .sheet(isPresented: $isShowingGuide, onDismiss: {
            settings[IntroSettings.hasSeenKey] = true
        }) {
            HowPenknifeWorksView()
        }
        // A job link switches to the Jobs tab, which shows the job.
        .onChange(of: jobs.openRequest) { _, request in
            guard request != nil else { return }
            selection = .jobs
            jobs.openRequest = nil
        }
    }
}

/// The Jobs tab's stack, bound to the model's path so a job link can
/// push the job.
private struct JobsTab: View {
    @Environment(JobsModel.self) private var jobs
    @Environment(ObservableSettings.self) private var settings
    @State private var isShowingGuide = false

    var body: some View {
        @Bindable var jobs = jobs
        NavigationStack(path: $jobs.path) {
            JobsView()
        }
    }
}

// Previews are Debug-only so preview fixtures never ship.
#if DEBUG

#Preview {
    RootView()
        .appDependencies(.preview)
}

#Preview("With Sample Tools") {
    RootView()
        .appDependencies(.previewWithSampleTools)
}

#endif
