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
}
