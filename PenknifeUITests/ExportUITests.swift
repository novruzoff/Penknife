//
//  ExportUITests.swift
//  PenknifeUITests
//

import XCTest

/// Save to Files and Share open their system sheets with the real output
/// files, and never crash the app (an exported file with an empty name
/// made `NSFileWrapper` raise).
final class ExportUITests: XCTestCase {

    /// Image Tools: Save to Files and Share are disabled until the copies
    /// exist, then open their sheets.
    @MainActor
    func testImageToolsSavesAndSharesItsCopies() throws {
        let app = launch(arguments: ["-image-tools-fixture"])
        open("Image Tools", in: app)
        let saveToFiles = app.buttons["Save to Files"].firstMatch
        XCTAssertTrue(saveToFiles.waitForExistence(timeout: 10))
        XCTAssertTrue(waitUntilEnabled(saveToFiles, timeout: 20), "The copies were never made")
        saveToFiles.tap()
        assertExporterOpensAndCancels(app, "Image Tools Save to Files")

        let share = app.buttons["Share"].firstMatch
        XCTAssertTrue(share.isEnabled)
        share.tap()
        assertShareSheetOpensAndCloses(app, "Image Tools Share")
    }

    /// PDF Tools › Edit Pages: after Save, Save to Files and Share export
    /// the new PDF.
    @MainActor
    func testEditPagesSavesAndSharesTheNewPDF() throws {
        let app = launch(arguments: ["-edit-pages-fixture"])
        open("PDF Tools", in: app)
        app.staticTexts["Edit Pages"].firstMatch.tap()
        let page = app.buttons["Page 1"].firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 10))
        page.tap()
        app.buttons["Rotate Right"].firstMatch.tap()
        app.navigationBars["Edit Pages"].buttons["Save"].tap()

        let saveToFiles = app.buttons["Save to Files"].firstMatch
        XCTAssertTrue(saveToFiles.waitForExistence(timeout: 15))
        XCTAssertTrue(waitUntilEnabled(saveToFiles, timeout: 15), "No result after Save")
        saveToFiles.tap()
        assertExporterOpensAndCancels(app, "Edit Pages Save to Files")

        app.buttons["Share"].firstMatch.tap()
        assertShareSheetOpensAndCloses(app, "Edit Pages Share")
    }

    /// Jobs: a finished job's Save to Files and Share.
    @MainActor
    func testJobSavesAndSharesItsResult() throws {
        let app = launch(arguments: ["-seed-finished-video-job"])
        app.tabBars.buttons["Jobs"].tap()
        let job = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Seed Video.mov'")).firstMatch
        XCTAssertTrue(job.waitForExistence(timeout: 10))
        job.tap()
        XCTAssertTrue(app.navigationBars["Job"].waitForExistence(timeout: 5))

        let saveToFiles = app.buttons["Save to Files"].firstMatch
        for _ in 0..<3 where !(saveToFiles.exists && saveToFiles.isHittable) { app.swipeUp() }
        saveToFiles.tap()
        assertExporterOpensAndCancels(app, "Job Save to Files")

        app.buttons["Share"].firstMatch.tap()
        assertShareSheetOpensAndCloses(app, "Job Share")
    }

    // MARK: - Helpers

    /// The Save to Files sheet appears and the app is still running; then
    /// it is cancelled.
    @MainActor
    private func assertExporterOpensAndCancels(_ app: XCUIApplication, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        let cancel = app.buttons["Cancel"].firstMatch
        let opened = cancel.waitForExistence(timeout: 10)
        XCTAssertEqual(app.state, .runningForeground, "\(what) crashed the app", file: file, line: line)
        XCTAssertTrue(opened, "\(what) didn't open the Files sheet", file: file, line: line)
        if opened { cancel.tap() }
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 10), "\(what): the Files sheet didn't close", file: file, line: line)
        XCTAssertEqual(app.state, .runningForeground, "\(what) crashed the app on cancel", file: file, line: line)
    }

    /// The share sheet appears and the app is still running; then it is
    /// closed.
    @MainActor
    private func assertShareSheetOpensAndCloses(_ app: XCUIApplication, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        let sheet = app.otherElements["ActivityListView"].firstMatch
        let close = app.buttons["Close"].firstMatch
        let opened = sheet.waitForExistence(timeout: 10) || close.waitForExistence(timeout: 2)
        XCTAssertEqual(app.state, .runningForeground, "\(what) crashed the app", file: file, line: line)
        XCTAssertTrue(opened, "\(what) didn't open the share sheet", file: file, line: line)
        if close.exists { close.tap() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap() }
        XCTAssertEqual(app.state, .runningForeground, "\(what) crashed the app on close", file: file, line: line)
    }

    @MainActor
    private func waitUntilEnabled(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: element)
        return XCTWaiter().wait(for: [enabled], timeout: timeout) == .completed
    }

    @MainActor
    private func launch(arguments: [String]) -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments += arguments
        app.launch()
        let guide = app.navigationBars["How Penknife Works"]
        if guide.waitForExistence(timeout: 3) {
            guide.buttons["Done"].tap()
        }
        XCTAssertTrue(app.tabBars.buttons["Tools"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Tools"].tap()
        return app
    }

    @MainActor
    private func open(_ tool: String, in app: XCUIApplication) {
        XCTAssertTrue(app.navigationBars["Penknife"].waitForExistence(timeout: 5))
        let row = app.staticTexts[tool].firstMatch
        for _ in 0..<4 where !(row.exists && row.isHittable) { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.navigationBars[tool].waitForExistence(timeout: 5), "\(tool) did not open")
    }
}
