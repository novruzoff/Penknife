//
//  ToolsNavigationTests.swift
//  PenknifeTests
//

import Foundation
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
}
