//
//  GuideUITests.swift
//  PenknifeUITests
//

import XCTest

/// The "How Penknife Works" sheet: shown once at first launch, closed with
/// its Continue button, reachable at the largest text size, and Settings'
/// sections. Screenshots go to docs/screens.
final class GuideUITests: XCTestCase {

    private static let features = ["Use the Share Sheet", "Keep Penknife Close", "Use Shortcuts", "Finish Big Jobs in the App", "Private by Design"]

    override func tearDown() {
        XCUIDevice.shared.appearance = .light
        super.tearDown()
    }

    /// First launch shows the sheet; Continue closes it, and it doesn't
    /// come back on the next launch.
    @MainActor
    func testTheGuideShowsOnceAtFirstLaunch() throws {
        var app = launch(arguments: ["-reset-intro"])
        let proceed = app.buttons["guide.continue"]
        XCTAssertTrue(proceed.waitForExistence(timeout: 5), "No guide at first launch")
        XCTAssertEqual(proceed.label, "Continue")
        XCTAssertTrue(app.staticTexts["How Penknife Works"].exists)
        XCTAssertFalse(app.buttons["Done"].exists, "The toolbar Done button is back")
        XCTAssertFalse(app.navigationBars["How Penknife Works"].exists, "The guide still has a navigation bar")
        for feature in Self.features {
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", feature)).firstMatch.exists, "No \(feature) row")
        }
        // Rows aren't tappable.
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Use the Share Sheet'")).firstMatch.exists)
        // Continue spans the content's width.
        XCTAssertGreaterThan(proceed.frame.width, app.windows.firstMatch.frame.width * 0.75)
        proceed.tap()
        XCTAssertTrue(proceed.waitForNonExistence(timeout: 5))
        app.terminate()

        app = launch()
        XCTAssertFalse(app.buttons["guide.continue"].waitForExistence(timeout: 3), "The guide showed again")
    }

    /// Settings and the sheet, in light and dark appearance.
    @MainActor
    func testSettingsAndGuideInLightAndDark() throws {
        for (appearance, name) in [(XCUIDevice.Appearance.light, "light"), (.dark, "dark")] {
            XCUIDevice.shared.appearance = appearance
            // The system takes a moment to switch appearance.
            sleep(2)
            let app = launch(arguments: ["-reset-intro"])
            let proceed = app.buttons["guide.continue"]
            XCTAssertTrue(proceed.waitForExistence(timeout: 5))
            sleep(1)
            snap("guide-\(name)", app)
            proceed.tap()
            XCTAssertTrue(proceed.waitForNonExistence(timeout: 5))

            app.tabBars.buttons["Settings"].tap()
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
            snap("settings-\(name)", app)
            app.swipeUp()
            snap("settings-\(name)-bottom", app)

            // Settings still opens it.
            app.swipeDown()
            app.buttons["How Penknife Works"].firstMatch.tap()
            XCTAssertTrue(proceed.waitForExistence(timeout: 5), "Settings didn't open the guide")
            proceed.tap()
            XCTAssertTrue(proceed.waitForNonExistence(timeout: 5))
            app.terminate()
        }
    }

    /// At the largest accessibility text size the content scrolls under a
    /// Continue button that stays on screen.
    @MainActor
    func testTheGuideScrollsAtTheLargestTextSize() throws {
        let app = launch(arguments: ["-reset-intro", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        let proceed = app.buttons["guide.continue"]
        XCTAssertTrue(proceed.waitForExistence(timeout: 5))
        sleep(1)
        snap("guide-largest-text", app)
        XCTAssertTrue(proceed.isHittable, "Continue isn't on screen")

        let last = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Private by Design'")).firstMatch
        for _ in 0..<12 where !(last.exists && last.isHittable && last.frame.maxY < proceed.frame.minY) { app.swipeUp() }
        XCTAssertTrue(last.isHittable, "The last feature can't be scrolled to")
        XCTAssertTrue(proceed.isHittable, "Continue scrolled away")
        snap("guide-largest-text-end", app)
        proceed.tap()
        XCTAssertTrue(proceed.waitForNonExistence(timeout: 5))
    }

    // MARK: - Helpers

    @MainActor
    private func launch(arguments: [String] = []) -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments += arguments
        app.launch()
        return app
    }

    @MainActor
    private func snap(_ name: String, _ app: XCUIApplication) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "docs/screens", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? shot.pngRepresentation.write(to: folder.appending(path: "\(name).png"))
    }
}
