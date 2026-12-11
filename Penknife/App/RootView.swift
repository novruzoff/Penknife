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
}

/// The app's root: a system tab bar with one navigation stack per tab.
struct RootView: View {
    /// The currently selected tab; the app opens on Tools.
    @State private var selection: AppTab = .tools

    @Environment(JobsModel.self) private var jobs
    @Environment(ObservableSettings.self) private var settings
    @State private var isShowingGuide = false
    /// Whether this session began with the first-launch guide. The App
    /// Store review request never comes during it. Read from the existing
    /// "has seen the guide" setting at launch; nothing new is stored.
    @State private var isFirstLaunchSession = false

    /// Whether a job is waiting or running; the review request waits for it.
    private var hasActiveJob: Bool {
        jobs.listing.jobs.contains { $0.state == .pending || $0.state == .running }
    }

    /// The Tools tab's selected tool, search text and tool sessions, held
    /// above the stack or split view so folding or unfolding keeps them.
    @State private var toolsNavigation = ToolsNavigation()

    var body: some View {
        TabView(selection: $selection) {
            // Browse all tools grouped by category, or search them.
            Tab("Tools", systemImage: "wrench.and.screwdriver", value: .tools) {
                // A stack on compact width, list and tool side by side on
                // regular width; the open tool and the search text survive
                // the switch.
                AdaptiveToolsTab(navigation: toolsNavigation, storageKey: "penknife.tools.selectedTool") { selection in
                    ToolListView(query: toolsNavigation.query, selection: selection)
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
        }
        // The guide is shown once, at first launch.
        .onAppear {
            #if DEBUG
            if IntroSettings.isResetRequested { settings[IntroSettings.hasSeenKey] = false }
            #endif
            if !settings[IntroSettings.hasSeenKey] {
                isShowingGuide = true
                // First launch: no review request this session.
                isFirstLaunchSession = true
            }
        }
        // The App Store review request, after the 3rd successful export
        // (ReviewPrompt); never in the first launch's session, never while
        // a job is waiting or running.
        .requestsReviewWhenDue(isBlocked: isFirstLaunchSession || hasActiveJob)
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
                            ContentUnavailableView("Choose a Job", systemImage: "tray")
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
