//
//  PenknifeUITests.swift
//  PenknifeUITests
//
//  Created by novruzoff on 2026-10-05.
//

import XCTest

final class PenknifeUITests: XCTestCase {

    override func setUpWithError() throws {
        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false
    }

    @MainActor
    func testExample() throws {
        let app = XCUIApplication()
        app.launch()

        // The main tabs are present in the tab bar.
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.buttons["Tools"].waitForExistence(timeout: 5))
        XCTAssertTrue(tabBar.buttons["Jobs"].exists)
        XCTAssertTrue(tabBar.buttons["Settings"].exists)

        // Selecting Settings shows its navigation bar.
        tabBar.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }

    /// Opens every tool from the Tools tab and checks that its own screen
    /// appears, so a tool falling back to "Tool Unavailable" fails here.
    @MainActor
    func testEachToolOpensItsScreen() throws {
        let app = XCUIApplication()
        app.launch()

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.buttons["Tools"].waitForExistence(timeout: 5))
        tabBar.buttons["Tools"].tap()
        XCTAssertTrue(app.navigationBars["Penknife"].waitForExistence(timeout: 5))

        for title in ["Link Cleaner", "Photo Privacy", "Text Tools", "Password Generator", "QR Studio"] {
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
}
