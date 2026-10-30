//
//  RootView.swift
//  Penknife
//

import SwiftUI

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

    var body: some View {
        TabView(selection: $selection) {
            // Browse all tools grouped by category.
            Tab("Tools", systemImage: "wrench.and.screwdriver", value: .tools) {
                NavigationStack {
                    ToolListView()
                }
            }

            // Large shared files processed in the background.
            Tab("Jobs", systemImage: "tray", value: .jobs) {
                NavigationStack {
                    JobsView()
                }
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
