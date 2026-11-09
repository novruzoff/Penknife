//
//  PreReleaseUITests.swift
//  PenknifeUITests
//

import XCTest

/// Settings, Target Size, Contrast Checker, Password Generator, Network
/// Status and Edit Pages after the pre-release fixes, and an accessibility
/// audit of the screens those fixes touched.
final class PreReleaseUITests: XCTestCase {

    // MARK: - Settings (C)

    @MainActor
    func testSettingsHasPrivacySupportAndAbout() throws {
        let app = launch()
        tab("Settings", in: app).tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["How Penknife Works"].exists)
        XCTAssertFalse(app.staticTexts["Penknife collects no data."].exists, "The privacy statement row is back")
        XCTAssertTrue(app.staticTexts["PRIVACY & SUPPORT"].exists || app.staticTexts["Privacy & Support"].exists, "No Privacy & Support section")
        XCTAssertFalse(app.staticTexts["SUPPORT"].exists || app.staticTexts["Support"].exists, "A separate Support section is back")
        XCTAssertTrue(app.links["Privacy Policy"].exists)
        XCTAssertTrue(app.buttons["Contact Support"].exists)
        XCTAssertTrue(app.links["Website"].exists)
        XCTAssertFalse(app.staticTexts["Network Tools contacts only the host you enter."].exists)
        let version = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '1.0 (1)'")).firstMatch
        for _ in 0..<3 where !version.exists { app.swipeUp() }
        XCTAssertTrue(version.exists, "No 1.0 (1) version")
        XCTAssertTrue(app.staticTexts["Penknife"].exists, "No app name under the icon")

        app.buttons["Acknowledgments"].tap()
        XCTAssertTrue(app.navigationBars["Acknowledgments"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'CC BY 3.0'")).firstMatch.exists)
        snap("c-acknowledgments", app)
        audit("Acknowledgments", app)
    }

    // MARK: - Image Tools Target Size (A2, A3)

    @MainActor
    func testTargetSizeIsBoundedAndCheckedWhenEditingEnds() throws {
        let app = launch(arguments: ["-image-tools-fixture"])
        open("Image Tools", in: app)
        let saveToFiles = app.buttons["Save to Files"].firstMatch
        XCTAssertTrue(saveToFiles.waitForExistence(timeout: 10))

        let compression = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Compress By'")).firstMatch
        for _ in 0..<4 where !(compression.exists && compression.isHittable) { app.swipeUp() }
        // Quality, then Target Size: a fresh target, the largest image's
        // size, shows as an empty field.
        compression.tap()
        app.buttons["Quality"].firstMatch.tap()
        compression.tap()
        app.buttons["Target Size"].firstMatch.tap()

        let field = app.textFields.matching(NSPredicate(format: "placeholderValue BEGINSWITH 'Up to'")).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "No Target Size field with an 'Up to' placeholder")
        for _ in 0..<3 where !field.isHittable { app.swipeUp() }
        let fresh = field.value as? String ?? ""
        XCTAssertTrue(fresh.isEmpty || fresh == field.placeholderValue, "A fresh Target Size isn't empty: \(fresh)")
        field.tap()
        field.typeText("5000000000")
        let problem = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Enter a size from 1 kB to'")).firstMatch
        XCTAssertFalse(problem.exists, "A problem showed while typing")
        app.toolbars.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(problem.waitForExistence(timeout: 5), "No problem after editing ended")
        XCTAssertEqual(app.state, .runningForeground, "A huge target size crashed the app")
        snap("a2-target-size-problem", app)

        // Editing clears the problem; a small target is taken.
        field.tap()
        field.clearText()
        XCTAssertTrue(problem.waitForNonExistence(timeout: 5))
        // The fixture photos are about 17 kB, so 5 KB is within the limit.
        field.typeText("5")
        app.toolbars.buttons["Done"].firstMatch.tap()
        XCTAssertFalse(problem.waitForExistence(timeout: 2))
        XCTAssertEqual(app.state, .runningForeground)
    }

    // MARK: - Contrast Checker (E1, B3)

    @MainActor
    func testContrastCheckerHasOneRowPerColor() throws {
        // Without a picked color there is nothing to offer.
        var app = launch()
        open("Color Picker", in: app)
        openContrastChecker(app)
        XCTAssertFalse(app.textFields["HEX, RGB or HSL"].exists, "Separate entry rows are back")
        XCTAssertFalse(app.buttons["Use Picked Color"].exists, "Use Picked Color shows before a color was picked")
        let textValue = app.textFields["Text"].firstMatch
        XCTAssertTrue(textValue.exists, "The Text color's value isn't editable in its row")
        textValue.tap()
        textValue.clearText()
        textValue.typeText("#FF0000\n")
        XCTAssertEqual(textValue.value as? String, "#FF0000")
        app.terminate()

        // With a color picked from the fixture photo, it is offered.
        app = launch(arguments: ["-color-picker-fixture"])
        open("Color Picker", in: app)
        XCTAssertTrue(app.otherElements["colorPicker.photo"].firstMatch.waitForExistence(timeout: 15))
        openContrastChecker(app)
        XCTAssertEqual(app.buttons.matching(identifier: "Use Picked Color").count, 2)
        snap("e1-contrast-checker", app)
        audit("Contrast Checker", app)
    }

    // MARK: - Password Generator (E2, B3)

    @MainActor
    func testPasswordLengthIsASliderOnly() throws {
        let app = launch()
        open("Password Generator", in: app)
        XCTAssertTrue(app.sliders["Length"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.steppers.count, 0, "The length stepper is still there")
        // The password reads as itself; its copy icon names it.
        XCTAssertTrue(app.staticTexts["passwordGenerator.value"].exists)
        snap("e2-password-generator", app)
        audit("Password Generator", app)
    }

    // MARK: - Network Status (E3)

    @MainActor
    func testNetworkStatusShowsDashesUntilChecked() throws {
        let app = launch()
        open("Network Tools", in: app)
        app.staticTexts["Network Status"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Network Status"].waitForExistence(timeout: 5))
        let dashes = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH ', —'"))
        XCTAssertGreaterThanOrEqual(dashes.count, 9, "Values aren't dashes before the first check")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH ', No' OR label ENDSWITH ', None'")).firstMatch.exists, "A value reads No or None before the first check")
        snap("e3-network-status-before", app)
        app.buttons["Check Now"].firstMatch.tap()
        XCTAssertTrue(dashes.firstMatch.waitForNonExistence(timeout: 10), "Dashes stayed after the check")
        snap("e3-network-status-after", app)
    }

    // MARK: - Edit Pages (E4, B3)

    @MainActor
    func testUndoAllAsksFromTheMoreButton() throws {
        let app = launch(arguments: ["-edit-pages-fixture"])
        open("PDF Tools", in: app)
        app.staticTexts["Edit Pages"].firstMatch.tap()
        let page = app.buttons["Page 1"].firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 10))
        audit("Edit Pages", app)
        page.tap()
        app.buttons["Rotate Left"].firstMatch.tap()
        let more = app.buttons["More"].firstMatch
        let moreFrame = more.frame
        more.tap()
        app.buttons["Undo All Changes"].firstMatch.tap()
        let confirm = app.buttons.matching(NSPredicate(format: "label == 'Undo All Changes'")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "No confirmation")
        snap("e4-undo-dialog", app)
        // Anchored to More, at the bottom trailing corner, not centered.
        XCTAssertGreaterThan(confirm.frame.midY, app.windows.firstMatch.frame.midY, "The dialog isn't near the More button")
        XCTAssertGreaterThan(confirm.frame.maxX, moreFrame.minX, "The dialog isn't near the More button")
        confirm.tap()
    }

    // MARK: - Helpers

    @MainActor
    private func openContrastChecker(_ app: XCUIApplication) {
        let row = app.buttons["Contrast Checker"].firstMatch
        for _ in 0..<5 where !(row.exists && row.isHittable) { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.navigationBars["Contrast Checker"].waitForExistence(timeout: 5))
    }

    /// Runs the accessibility audit and prints each issue, without failing
    /// the test, so the report can list them.
    @MainActor
    private func audit(_ screen: String, _ app: XCUIApplication) {
        var count = 0
        do {
            try app.performAccessibilityAudit { issue in
                count += 1
                let element = issue.element.map { "\($0.elementType.rawValue)|\($0.label)" } ?? "-"
                print("AUDIT|\(screen)|\(issue.auditType.rawValue)|\(issue.compactDescription)|\(element)")
                return true
            }
        } catch {
            print("AUDIT|\(screen)|ERROR|\(error)")
        }
        print("AUDITDONE|\(screen)|\(count)")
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

    @MainActor
    private func launch(arguments: [String] = []) -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments += arguments
        app.launch()
        let guide = app.buttons["guide.continue"]
        if guide.waitForExistence(timeout: 3) {
            guide.tap()
        }
        XCTAssertTrue(tab("Tools", in: app).waitForExistence(timeout: 5))
        tab("Tools", in: app).tap()
        return app
    }

    @MainActor
    private func tab(_ title: String, in app: XCUIApplication) -> XCUIElement {
        let bottom = app.tabBars.buttons[title]
        if bottom.exists { return bottom }
        let side = app.toolbars.buttons[title]
        if side.waitForExistence(timeout: 2) { return side }
        return bottom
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

private extension XCUIElement {
    /// Deletes the field's text: a double tap selects the value, then
    /// Delete removes it.
    func clearText() {
        guard let current = value as? String, !current.isEmpty, current != placeholderValue else { return }
        doubleTap()
        typeText(XCUIKeyboardKey.delete.rawValue)
    }
}
