//
//  ToolsNavigationTests.swift
//  PenknifeTests
//

import Foundation
import SwiftUI
import Testing
import PenknifeCore
import PenknifeUI
import PenknifeTools
@testable import Penknife

/// The tab's selection lives above the stack or split view: both layouts
/// read the same selection, and leaving a tool releases its session.
@MainActor
struct ToolsNavigationTests {
    @Test func theStackPathAndTheSidebarShareOneSelection() {
        let navigation = ToolsNavigation()
        #expect(navigation.path.isEmpty)
        // Compact: pushing a tool.
        navigation.path = ["imageTools"]
        #expect(navigation.selection == "imageTools")
        // Regular: the sidebar shows the same tool.
        #expect(navigation.path == ["imageTools"])
        navigation.selection = "pdfTools"
        #expect(navigation.path == ["pdfTools"])
        // Back to the list.
        navigation.path = []
        #expect(navigation.selection == nil)
    }

    @Test func leavingAToolReleasesItsSession() {
        let navigation = ToolsNavigation()
        navigation.selection = "imageTools"
        let session = navigation.sessions.session(for: "imageTools") { NSObject() }
        // A width change does not touch the selection or the session.
        #expect(navigation.sessions.session(for: "imageTools") { NSObject() } === session)
        navigation.selection = "colorPicker"
        #expect(navigation.sessions.sessionIDs.isEmpty)
    }

    @Test func aSavedSelectionIsRestoredOnlyForKnownTools() throws {
        let registry = try ToolRegistry(ToolCatalog.engines)
        let navigation = ToolsNavigation()
        navigation.restore("gone.tool", in: registry)
        #expect(navigation.selection == nil)
        navigation.restore("pdfTools", in: registry)
        #expect(navigation.selection == "pdfTools")
        // A restore never replaces a choice already made.
        navigation.restore("imageTools", in: registry)
        #expect(navigation.selection == "pdfTools")
    }

    // A width change tears down the old container, which writes "nothing
    // open" to the bindings it was given. Those writes must not close the
    // tool the new container shows.
    @Test func writesFromAReplacedContainerAreDropped() {
        let navigation = ToolsNavigation()
        navigation.selection = "pdfTools"
        let containers = navigation.sessions.containers
        let path = Binding { navigation.path } set: { navigation.path = $0 }
        let selection = Binding { navigation.selection } set: { navigation.selection = $0 }
        containers.show(.split)
        // The old stack's teardown.
        containers.guarding(path, in: .stack).wrappedValue = []
        #expect(navigation.selection == "pdfTools")
        // The active split view still changes the selection.
        containers.guarding(selection, in: .split).wrappedValue = "imageTools"
        #expect(navigation.selection == "imageTools")
        // Outside the app's tabs nothing is guarded.
        containers.guarding(selection, in: nil).wrappedValue = nil
        #expect(navigation.selection == nil)
    }

    // A stack that replaces the split view starts empty and pushes the
    // open tool once the size transition is over.
    @Test func aHeldStackKeepsTheToolUntilReleased() {
        let navigation = ToolsNavigation()
        navigation.selection = "pdfTools"
        // The split view is replaced by a stack.
        navigation.sessions.containers.show(.split)
        navigation.sessions.containers.show(.stack)
        #expect(navigation.path.isEmpty)
        // The empty stack's own writes do not close the tool.
        navigation.path = []
        #expect(navigation.selection == "pdfTools")
        navigation.sessions.containers.release()
        #expect(navigation.path == ["pdfTools"])
        navigation.path = []
        #expect(navigation.selection == nil)
    }

    // MARK: - Last tool used (split view at launch)

    /// Settings backed by a fresh, empty defaults suite.
    private func emptySettings() throws -> ObservableSettings {
        let suite = "penknife.tests.toolsNavigation.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        return ObservableSettings(store: SettingsStore(defaults: defaults))
    }

    @Test func theLastToolUsedIsOpened() throws {
        let registry = try ToolRegistry(ToolCatalog.engines)
        let settings = try emptySettings()
        settings[ToolsSettings.lastUsedKey] = "imageTools"
        let navigation = ToolsNavigation()
        navigation.openLastUsed(from: settings, in: registry)
        #expect(navigation.selection == "imageTools")
        #expect(navigation.path == ["imageTools"], "A real selection, as if tapped")
    }

    @Test func aFreshInstallOpensTheFirstToolInSidebarOrder() throws {
        let registry = try ToolRegistry(ToolCatalog.engines)
        let settings = try emptySettings()
        let navigation = ToolsNavigation()
        navigation.openLastUsed(from: settings, in: registry)
        // Privacy is the first category, and Link Cleaner its first tool.
        #expect(navigation.selection == "linkCleaner")
        #expect(navigation.selection == ToolsNavigation.sidebarOrder(registry.all).first?.id)
    }

    @Test func aLastToolThatNoLongerExistsFallsBackToTheFirst() throws {
        let registry = try ToolRegistry(ToolCatalog.engines)
        let settings = try emptySettings()
        settings[ToolsSettings.lastUsedKey] = "gone.tool"
        let navigation = ToolsNavigation()
        navigation.openLastUsed(from: settings, in: registry)
        #expect(navigation.selection == "linkCleaner")
    }

    @Test func theScenesRestoredToolWinsOverTheLastUsed() throws {
        let registry = try ToolRegistry(ToolCatalog.engines)
        let settings = try emptySettings()
        settings[ToolsSettings.lastUsedKey] = "imageTools"
        let navigation = ToolsNavigation()
        // The order the tab uses: the scene's restore first.
        navigation.restore("pdfTools", in: registry)
        navigation.openLastUsed(from: settings, in: registry)
        #expect(navigation.selection == "pdfTools")
    }

    @Test func theOpenToolIsRememberedButGoingBackKeepsIt() throws {
        let settings = try emptySettings()
        let navigation = ToolsNavigation()
        navigation.selection = "colorPicker"
        navigation.rememberSelection(in: settings)
        #expect(settings[ToolsSettings.lastUsedKey] == "colorPicker")
        // Back to the list: the last tool used stays.
        navigation.path = []
        navigation.rememberSelection(in: settings)
        #expect(settings[ToolsSettings.lastUsedKey] == "colorPicker")
        navigation.selection = "pdfTools"
        navigation.rememberSelection(in: settings)
        #expect(settings[ToolsSettings.lastUsedKey] == "pdfTools")
    }

    // Unfolding a Duo or rotating a Pro Max to landscape: the stack showed
    // the list (no selection), then the split view appears.
    @Test func aSplitViewThatReplacesTheListOpensTheLastTool() throws {
        let registry = try ToolRegistry(ToolCatalog.engines)
        let settings = try emptySettings()
        settings[ToolsSettings.lastUsedKey] = "qrStudio"
        let navigation = ToolsNavigation()
        navigation.sessions.containers.show(.stack)
        navigation.containerShown(.stack, settings: settings, registry: registry)
        #expect(navigation.selection == nil, "The stack keeps showing the list")
        navigation.sessions.containers.show(.split)
        navigation.containerShown(.split, settings: settings, registry: registry)
        #expect(navigation.selection == "qrStudio")
    }

    @Test func aSplitViewThatReplacesAnOpenToolKeepsIt() throws {
        let registry = try ToolRegistry(ToolCatalog.engines)
        let settings = try emptySettings()
        settings[ToolsSettings.lastUsedKey] = "qrStudio"
        let navigation = ToolsNavigation()
        navigation.sessions.containers.show(.stack)
        navigation.path = ["pdfTools"]
        navigation.sessions.containers.show(.split)
        navigation.containerShown(.split, settings: settings, registry: registry)
        #expect(navigation.selection == "pdfTools")
    }

    @Test func theSidebarOrderFollowsTheCategories() throws {
        let registry = try ToolRegistry(ToolCatalog.engines)
        let order = ToolsNavigation.sidebarOrder(registry.all)
        #expect(order.count == registry.all.count)
        let categoryIndexes = order.map { ToolCategory.allCases.firstIndex(of: $0.category) ?? -1 }
        #expect(categoryIndexes == categoryIndexes.sorted())
    }
}
