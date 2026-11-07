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

    /// The Tools list's search text; kept here so a width change does not
    /// clear it.
    var query = ""

    /// The sessions of this tab's tools.
    @ObservationIgnored let sessions = ToolSessionStore()

    /// The compact stack's path: the open tool, or nothing. Empty while a
    /// stack that replaced the split view is held (see
    /// ``NavigationContainerSwitch``); its writes then keep the tool.
    var path: [ToolID] {
        get { sessions.containers.holdsStack ? [] : selection.map { [$0] } ?? [] }
        set {
            guard !sessions.containers.holdsStack else { return }
            selection = newValue.last
        }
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
///
/// The list gets the "Search Tools" field in the system's default
/// placement. It is attached to the list at the root of each container,
/// not to the container, so a tool pushed in the stack does not show it.
/// Its text is ``ToolsNavigation/query``, guarded like the selection, so
/// the container being torn down at a width change cannot clear it.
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
        let container: ToolContainer = sizeClass == .regular ? .split : .stack
        // Before the containers are built; see NavigationContainerSwitch.
        let _ = navigation.sessions.containers.show(container)
        Group {
            if container == .split {
                NavigationSplitView {
                    list(navigation.sessions.containers.guarding($navigation.selection, in: .split))
                        .searchable(text: navigation.sessions.containers.guarding($navigation.query, in: .split), prompt: Text("Search Tools"))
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
                NavigationStack(path: navigation.sessions.containers.guarding($navigation.path, in: .stack)) {
                    list(nil)
                        .searchable(text: navigation.sessions.containers.guarding($navigation.query, in: .stack), prompt: Text("Search Tools"))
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
            await navigation.sessions.containers.releaseWhenSettled()
        }
    }
}
