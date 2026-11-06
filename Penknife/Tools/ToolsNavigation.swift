//
//  ToolsNavigation.swift
//  Penknife
//

import Observation
import SwiftUI
import PenknifeCore
import PenknifeUI

/// One tab's tool selection and the sessions of its open tools, kept above
/// the navigation container.
///
/// On compact width the tab is a `NavigationStack` and the selection is
/// its one-item path; on regular width it is a `NavigationSplitView` and
/// the selection is the sidebar's. Both read and write ``selection`` here,
/// so a width change, such as folding or unfolding an iPhone Duo, keeps
/// the open tool, and ``sessions`` keeps that tool's model and scratch
/// files. Choosing another tool, or going back to the list, releases the
/// previous tool's session.
@MainActor
@Observable
final class ToolsNavigation {
    /// The open tool, if any.
    var selection: ToolID? {
        didSet {
            guard selection != oldValue else { return }
            sessions.retainOnly(selection)
        }
    }

    /// The search text, for the Search tab; kept here so a width change
    /// does not clear it.
    var query = ""

    /// The sessions of this tab's tools.
    @ObservationIgnored let sessions = ToolSessionStore()

    /// Whether a stack just built after a width change is held empty until
    /// the size transition ends (see ``releasePath()``).
    @ObservationIgnored var holdsPath = false
    /// Bumped to make the stack read ``path`` again once it is released.
    private var pathReleases = 0

    /// The compact stack's path: the open tool, or nothing.
    var path: [ToolID] {
        get {
            _ = pathReleases
            return holdsPath ? [] : selection.map { [$0] } ?? []
        }
        set {
            // An empty stack waiting to push the tool again keeps the tool.
            guard !holdsPath else { return }
            selection = newValue.last
        }
    }

    /// Lets a held stack push the open tool again.
    func releasePath() {
        guard holdsPath else { return }
        holdsPath = false
        pathReleases += 1
    }

    /// Restores a selection saved by the scene, ignoring IDs of tools that
    /// no longer exist.
    func restore(_ rawValue: String?, in registry: ToolRegistry) {
        guard selection == nil, let rawValue, registry.descriptor(for: ToolID(rawValue: rawValue)) != nil else { return }
        selection = ToolID(rawValue: rawValue)
    }
}

/// A tab that shows a list of tools: a stack on compact width, a split
/// view with the list as its sidebar on regular width. The scene saves the
/// selected tool's ID (only the ID) under `storageKey`.
struct AdaptiveToolsTab<Sidebar: View>: View {
    @Bindable var navigation: ToolsNavigation
    let storageKey: String
    /// The tool list; it is given a selection binding when it is a sidebar.
    @ViewBuilder let list: (Binding<ToolID?>?) -> Sidebar

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.toolRegistry) private var registry
    @SceneStorage private var savedSelection: String?

    init(navigation: ToolsNavigation, storageKey: String, @ViewBuilder list: @escaping (Binding<ToolID?>?) -> Sidebar) {
        self.navigation = navigation
        self.storageKey = storageKey
        self.list = list
        _savedSelection = SceneStorage(storageKey)
    }

    var body: some View {
        // Recorded before the containers are built, so bindings from the
        // container being torn down are already stale (see
        // ToolSessionStore.guarding(_:in:)). Not observed; no update.
        let container: ToolContainer = sizeClass == .regular ? .split : .stack
        // A stack built with the tool already in its path during the size
        // transition does not push it and clears the path, so a stack that
        // replaces the split view starts empty and pushes once settled.
        let _ = navigation.holdsPath = navigation.holdsPath
            || (container == .stack && navigation.sessions.activeContainer == .split)
        let _ = navigation.sessions.activeContainer = container
        Group {
            if container == .split {
                NavigationSplitView {
                    list(navigation.sessions.guarding($navigation.selection, in: .split))
                } detail: {
                    // A fresh stack per tool, for the tool's own screens.
                    NavigationStack {
                        if let selection = navigation.selection {
                            ToolScreenFactory.screen(for: selection)
                        } else {
                            ContentUnavailableView(
                                "Choose a Tool",
                                systemImage: "wrench.and.screwdriver",
                                description: Text("Pick a tool from the list.")
                            )
                        }
                    }
                    .id(navigation.selection)
                }
                .environment(\.toolContainer, .split)
            } else {
                NavigationStack(path: navigation.sessions.guarding($navigation.path, in: .stack)) {
                    list(nil)
                        .toolDestination()
                }
                .environment(\.toolContainer, .stack)
            }
        }
        // Tool screens take their models from this tab's sessions.
        .environment(\.toolSessions, navigation.sessions)
        .onAppear { navigation.restore(savedSelection, in: registry) }
        .onChange(of: navigation.selection) { _, newValue in
            savedSelection = newValue?.rawValue
        }
        // The container is swapped; sessions keep their state but may stop
        // work shown on the old screens.
        .onChange(of: sizeClass) {
            navigation.sessions.containerDidChange()
        }
        .task(id: sizeClass) {
            guard navigation.holdsPath else { return }
            try? await Task.sleep(for: ToolSessionStore.restoreDelay)
            navigation.releasePath()
        }
    }
}
