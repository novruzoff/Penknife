//
//  RootView.swift
//  Penknife
//

import SwiftUI
import PenknifeCore
import PenknifeUI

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

    /// Each tab's selected tool and tool sessions, held above the stack or
    /// split view so folding or unfolding keeps them.
    @State private var toolsNavigation = ToolsNavigation()
    @State private var searchNavigation = ToolsNavigation()

    var body: some View {
        TabView(selection: $selection) {
            // Browse all tools grouped by category.
            Tab("Tools", systemImage: "wrench.and.screwdriver", value: .tools) {
                // A stack on compact width, list and tool side by side on
                // regular width; the open tool survives the switch.
                AdaptiveToolsTab(navigation: toolsNavigation, storageKey: "penknife.tools.selectedTool") { selection in
                    ToolListView(selection: selection)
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
                AdaptiveToolsTab(navigation: searchNavigation, storageKey: "penknife.search.selectedTool") { selection in
                    ToolSearchView(query: $searchNavigation.query, selection: selection)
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

/// The Jobs tab: a stack on compact width, the list and the selected job
/// side by side on regular width. Both use the model's path, so a link to
/// a job, or a width change, shows the same job. Writes from the container
/// being replaced are dropped (see NavigationContainerSwitch).
private struct JobsTab: View {
    @Environment(JobsModel.self) private var jobs
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        @Bindable var jobs = jobs
        let container: ToolContainer = sizeClass == .regular ? .split : .stack
        // Before the containers are built, so the old one's writes are stale.
        let _ = jobs.containers.show(container)
        Group {
            if container == .split {
                NavigationSplitView {
                    JobsView(selection: jobs.containers.guarding($jobs.selectedJob, in: .split))
                } detail: {
                    NavigationStack {
                        if let id = jobs.selectedJob {
                            JobDetailView(jobID: id)
                        } else {
                            ContentUnavailableView("Choose a Job", systemImage: "tray", description: Text("Pick a job from the list."))
                        }
                    }
                    .id(jobs.selectedJob)
                }
            } else {
                NavigationStack(path: jobs.containers.guarding($jobs.stackPath, in: .stack)) {
                    JobsView()
                        .navigationDestination(for: UUID.self) { id in
                            JobDetailView(jobID: id)
                        }
                }
            }
        }
        // A stack that replaced the split view pushes the job once settled.
        .task(id: sizeClass) {
            await jobs.containers.releaseWhenSettled()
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
