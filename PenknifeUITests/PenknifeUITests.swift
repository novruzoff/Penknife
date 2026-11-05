//
//  PenknifeUITests.swift
//  PenknifeUITests
//
//  Created by novruzoff on 2026-10-05.
//

import XCTest

final class PenknifeUITests: XCTestCase {

    /// Launches the app and closes the first-launch guide if it shows.
    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launch()
        let guide = app.navigationBars["How Penknife Works"]
        if guide.waitForExistence(timeout: 3) {
            guide.buttons["Done"].tap()
        }
        return app
    }

    override func setUpWithError() throws {
        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false
    }

    @MainActor
    func testExample() throws {
        let app = launch()

        // The main tabs are present in the tab bar.
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.buttons["Tools"].waitForExistence(timeout: 5))
        XCTAssertTrue(tabBar.buttons["Jobs"].exists)
        XCTAssertTrue(tabBar.buttons["Settings"].exists)

        // The Jobs tab opens; with nothing handed off it explains itself.
        tabBar.buttons["Jobs"].tap()
        XCTAssertTrue(app.navigationBars["Jobs"].waitForExistence(timeout: 5))

        // Selecting Settings shows its navigation bar.
        tabBar.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }

    /// Opens every tool from the Tools tab and checks that its own screen
    /// appears, so a tool falling back to "Tool Unavailable" fails here.
    @MainActor
    func testEachToolOpensItsScreen() throws {
        let app = launch()

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.buttons["Tools"].waitForExistence(timeout: 5))
        tabBar.buttons["Tools"].tap()
        XCTAssertTrue(app.navigationBars["Penknife"].waitForExistence(timeout: 5))

        for title in ["Link Cleaner", "Photo Privacy", "Text Tools", "Password Generator", "QR Studio", "Image Tools", "Color Picker", "PDF Tools", "Network Tools", "Video Compressor"] {
            // Tap the row by its title, scrolling it into view if needed.
            let row = app.staticTexts[title].firstMatch
            if !row.waitForExistence(timeout: 5) || !row.isHittable {
                app.swipeUp()
            }
            XCTAssertTrue(row.isHittable, "No row for \(title)")
            row.tap()

            // The tool's own screen shows its title in the navigation bar.
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5), "\(title) did not open its screen")
            XCTAssertFalse(app.staticTexts["Tool Unavailable"].exists, "\(title) has no screen")

            // Back to the tool list.
            app.navigationBars[title].buttons.firstMatch.tap()
            XCTAssertTrue(app.navigationBars["Penknife"].waitForExistence(timeout: 5))
        }
    }

    /// Switching to another tab and back keeps the Photo Privacy screen
    /// and its state. The mode is changed away from the default first, so
    /// a recreated screen would show the default again. Photos cannot be
    /// picked in a UI test, so keeping them is covered by the model's unit
    /// tests (PhotoPrivacyModelLifetimeTests) instead.
    @MainActor
    func testPhotoPrivacyKeepsStateAcrossTabSwitch() throws {
        let app = launch()

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.buttons["Tools"].waitForExistence(timeout: 5))
        tabBar.buttons["Tools"].tap()

        let row = app.staticTexts["Photo Privacy"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.navigationBars["Photo Privacy"].waitForExistence(timeout: 5))

        // The mode picker starts on the default and is set to all metadata.
        let picker = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Mode'")).firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertTrue(picker.label.contains("Remove Location Only"), "Unexpected starting mode: \(picker.label)")
        picker.tap()
        let allMetadata = app.buttons["Remove All Metadata"].firstMatch
        XCTAssertTrue(allMetadata.waitForExistence(timeout: 5))
        allMetadata.tap()
        XCTAssertTrue(picker.label.contains("Remove All Metadata"), "Mode did not change: \(picker.label)")

        // Away to Settings and back to Tools.
        tabBar.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        tabBar.buttons["Tools"].tap()

        // Still on Photo Privacy, with the chosen mode.
        XCTAssertTrue(app.navigationBars["Photo Privacy"].waitForExistence(timeout: 5))
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertTrue(picker.label.contains("Remove All Metadata"), "Mode was reset: \(picker.label)")
    }

    /// Settings opens the "How Penknife Works" guide, which closes with Done.
    @MainActor
    func testSettingsShowsTheGuide() throws {
        let app = launch()
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.buttons["Settings"].waitForExistence(timeout: 5))
        tabBar.buttons["Settings"].tap()
        let row = app.buttons["How Penknife Works"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let guide = app.navigationBars["How Penknife Works"]
        XCTAssertTrue(guide.waitForExistence(timeout: 5))
        guide.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }
}
