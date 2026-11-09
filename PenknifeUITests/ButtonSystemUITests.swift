//
//  ButtonSystemUITests.swift
//  PenknifeUITests
//

import XCTest

/// The button system: Edit Pages as a full-screen modal, its Cancel, its
/// share-sheet bottom bar, and screenshots of the changed screens for a
/// visual check (written to docs/screens, which is not committed).
final class ButtonSystemUITests: XCTestCase {

    // MARK: - Edit Pages

    /// With no edits, Cancel closes Edit Pages at once.
    @MainActor
    func testEditPagesCancelClosesAtOnceWithoutEdits() throws {
        let app = openEditPages()
        XCTAssertTrue(app.buttons["Page 1"].firstMatch.waitForExistence(timeout: 10), "The fixture PDF didn't load")
        app.navigationBars["Edit Pages"].buttons["Cancel"].tap()
        XCTAssertFalse(app.staticTexts["Discard Changes?"].waitForExistence(timeout: 1), "Cancel asked with nothing to discard")
        XCTAssertTrue(app.navigationBars["PDF Tools"].waitForExistence(timeout: 5), "Edit Pages didn't close")
    }

    /// With unsaved edits, Cancel asks first; Discard Changes closes it.
    @MainActor
    func testEditPagesCancelAsksBeforeDiscardingEdits() throws {
        let app = openEditPages()
        let page = app.buttons["Page 1"].firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 10), "The fixture PDF didn't load")
        // A modal: the tab bar is covered, not hidden by the screen.
        XCTAssertFalse(app.tabBars.firstMatch.exists && app.tabBars.firstMatch.isHittable, "The tab bar shows over Edit Pages")

        page.tap()
        let rotate = app.buttons["Rotate Left"].firstMatch
        XCTAssertTrue(rotate.isEnabled)
        rotate.tap()

        app.navigationBars["Edit Pages"].buttons["Cancel"].tap()
        XCTAssertTrue(app.staticTexts["Discard Changes?"].waitForExistence(timeout: 5), "No confirmation before discarding")
        // Cancel in the dialog keeps the edits and the screen.
        // The dialog is a popover on Cancel; Cancel dismisses it. Wait for
        // it to close before tapping Cancel again.
        app.buttons.matching(NSPredicate(format: "label == 'Cancel'")).allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(app.staticTexts["Discard Changes?"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Edit Pages"].waitForExistence(timeout: 5))

        app.navigationBars["Edit Pages"].buttons["Cancel"].tap()
        let discard = app.buttons["Discard Changes"].firstMatch
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        discard.tap()
        XCTAssertTrue(app.navigationBars["PDF Tools"].waitForExistence(timeout: 5), "Edit Pages didn't close")
    }

    /// The share sheet's Edit Pages bar (Rotate Left, Rotate Right, Delete,
    /// More, Save) fits the narrowest supported iPhone, 375 points wide
    /// (iPhone SE and mini). Measured here on iPhone 18 Pro: the items'
    /// own widths plus the gaps the bar puts between them, against 375
    /// minus the bar's margins.
    @MainActor
    func testShareSheetEditPagesBarFitsTheNarrowestIPhone() throws {
        let app = openEditPages(shareLayout: true)
        XCTAssertTrue(app.buttons["Page 1"].firstMatch.waitForExistence(timeout: 10), "The fixture PDF didn't load")
        let names = ["Rotate Left", "Rotate Right", "Delete", "More", "Save"]
        let frames = names.map { app.buttons[$0].firstMatch.frame }
        for (name, frame) in zip(names, frames) {
            XCTAssertFalse(frame.isEmpty, "\(name) is not in the bar")
        }
        let screen = app.windows.firstMatch.frame.width
        let margin = frames[0].minX
        // Gaps inside the leading group and before Save; the flexible space
        // between Delete and More is left out, as it shrinks to a gap.
        let gaps = [frames[1].minX - frames[0].maxX, frames[2].minX - frames[1].maxX, frames[4].minX - frames[3].maxX]
        let needed = frames.map(\.width).reduce(0, +) + gaps.reduce(0, +) + (gaps.max() ?? 0) + 2 * margin
        let message = "Needs \(Int(needed.rounded(.up))) pt (items \(frames.map { Int($0.width) }), gaps \(gaps.map { Int($0) }), margin \(Int(margin))) on a \(Int(screen)) pt screen"
        print("Share-sheet Edit Pages bar: \(message)")
        XCTAssertLessThanOrEqual(needed, 375, message)
        snap("14-edit-pages-share-layout", app)
    }

    // MARK: - Screenshots

    /// Opens each changed screen that needs no picked content (plus the
    /// Color Picker fixture photo, the Edit Pages fixture PDF and the
    /// seeded job) and saves a screenshot of each.
    @MainActor
    func testScreenshotsOfChangedScreens() throws {
        var app = launch(arguments: ["-color-picker-fixture"])
        tab("Tools", in: app).tap()

        open("Link Cleaner", in: app)
        let link = app.textFields["https://example.com/page"].firstMatch
        link.tap()
        link.typeText("https://example.com/a?utm_source=news&id=4")
        snap("01-link-cleaner", app)
        goBack(from: "Link Cleaner", in: app)

        open("Text Tools", in: app)
        let editor = app.textViews.firstMatch
        editor.tap()
        editor.typeText("Hello, Penknife")
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Operation'")).firstMatch.tap()
        let base64 = app.buttons["Base64 Encode"].firstMatch
        if base64.waitForExistence(timeout: 3) { base64.tap() }
        snap("02-text-tools", app)
        goBack(from: "Text Tools", in: app)

        open("Password Generator", in: app)
        snap("03-password-generator", app)
        goBack(from: "Password Generator", in: app)

        open("QR Studio", in: app)
        let qrLink = app.textFields["https://example.com"].firstMatch
        if qrLink.waitForExistence(timeout: 3) {
            qrLink.tap()
            qrLink.typeText("https://apple.com")
        }
        snap("04-qr-studio-create", app)
        app.buttons["Scan"].firstMatch.tap()
        snap("05-qr-studio-scan", app)
        goBack(from: "QR Studio", in: app)

        open("Color Picker", in: app)
        XCTAssertTrue(app.otherElements["colorPicker.photo"].firstMatch.waitForExistence(timeout: 15))
        snap("06-color-picker", app)
        let contrast = app.buttons["Contrast Checker"].firstMatch
        for _ in 0..<4 where !(contrast.exists && contrast.isHittable) { app.swipeUp() }
        contrast.tap()
        XCTAssertTrue(app.navigationBars["Contrast Checker"].waitForExistence(timeout: 5))
        snap("07-contrast-checker", app)
        goBack(from: "Contrast Checker", in: app)
        goBack(from: "Color Picker", in: app)

        for (index, title) in ["Image Tools", "Photo Privacy", "Video Compressor"].enumerated() {
            open(title, in: app)
            snap("\(String(format: "%02d", index + 8))-\(title.lowercased().replacingOccurrences(of: " ", with: "-"))", app)
            goBack(from: title, in: app)
        }

        open("Network Tools", in: app)
        app.staticTexts["DNS Lookup"].firstMatch.tap()
        let host = app.textFields["example.com"].firstMatch
        XCTAssertTrue(host.waitForExistence(timeout: 5))
        host.tap()
        host.typeText("hello")
        app.buttons["Look Up"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Enter a full address, like apple.com."].waitForExistence(timeout: 5))
        snap("11-dns-lookup-problem", app)
        goBack(from: "DNS Lookup", in: app)
        app.staticTexts["Network Status"].firstMatch.tap()
        app.buttons["Check Now"].firstMatch.tap()
        _ = app.staticTexts["Connection"].waitForExistence(timeout: 10)
        snap("12-network-status", app)
        goBack(from: "Network Status", in: app)
        goBack(from: "Network Tools", in: app)

        // Edit Pages with the fixture PDF: a page selected, then the More menu.
        app = openEditPages()
        let page = app.buttons["Page 1"].firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 10))
        page.tap()
        app.buttons["Rotate Right"].firstMatch.tap()
        snap("13a-edit-pages", app)
        app.buttons["More"].firstMatch.tap()
        snap("13b-edit-pages-more", app)
        app.buttons["Undo All Changes"].firstMatch.tap()
        snap("13c-edit-pages-undo-dialog", app)
        app.terminate()

        // The seeded finished job.
        app = launch(arguments: ["-seed-finished-video-job"])
        tab("Jobs", in: app).tap()
        let job = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Seed Video.mov'")).firstMatch
        XCTAssertTrue(job.waitForExistence(timeout: 10))
        job.tap()
        XCTAssertTrue(app.navigationBars["Job"].waitForExistence(timeout: 5))
        snap("15-job-detail", app)
        app.swipeUp()
        snap("16-job-detail-actions", app)
    }

    // MARK: - Helpers

    /// Launches the app with the Edit Pages fixture PDF and opens Edit Pages.
    @MainActor
    private func openEditPages(shareLayout: Bool = false) -> XCUIApplication {
        let app = launch(arguments: ["-edit-pages-fixture"] + (shareLayout ? ["-edit-pages-share-layout"] : []))
        tab("Tools", in: app).tap()
        open("PDF Tools", in: app)
        app.staticTexts["Edit Pages"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Edit Pages"].waitForExistence(timeout: 5), "Edit Pages didn't open")
        return app
    }

    /// Saves a screenshot to docs/screens/<name>.png and attaches it.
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
        let guide = app.navigationBars["How Penknife Works"]
        if guide.waitForExistence(timeout: 3) {
            guide.buttons["Done"].tap()
        }
        XCTAssertTrue(tab("Tools", in: app).waitForExistence(timeout: 5))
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
        for _ in 0..<4 where !(row.exists && row.isHittable) {
            app.swipeUp()
        }
        row.tap()
        XCTAssertTrue(app.navigationBars[tool].waitForExistence(timeout: 5), "\(tool) did not open")
    }

    @MainActor
    private func goBack(from title: String, in app: XCUIApplication) {
        let inBar = app.navigationBars[title].buttons.firstMatch
        if inBar.exists {
            inBar.tap()
        } else {
            app.toolbars.buttons["BackButton"].firstMatch.tap()
        }
    }
}
