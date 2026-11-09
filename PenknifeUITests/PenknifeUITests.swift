//
//  PenknifeUITests.swift
//  PenknifeUITests
//
//  Created by novruzoff on 2026-10-05.
//

import XCTest

final class PenknifeUITests: XCTestCase {

    /// A tab's button, wherever the system draws the tab bar: a bottom tab
    /// bar on iPhone, or a vertical side bar (exposed as a toolbar) on
    /// iPhone Duo's outer display.
    @MainActor
    private func tab(_ title: String, in app: XCUIApplication) -> XCUIElement {
        let bottom = app.tabBars.buttons[title]
        if bottom.exists { return bottom }
        let side = app.toolbars.buttons[title]
        if side.waitForExistence(timeout: 2) { return side }
        return bottom
    }

    /// Goes back from the screen titled `title`: the navigation bar's back
    /// button on iPhone, or the system back button in the side bar on
    /// iPhone Duo's outer display.
    @MainActor
    private func goBack(from title: String, in app: XCUIApplication) {
        let inBar = app.navigationBars[title].buttons.firstMatch
        if inBar.exists {
            inBar.tap()
        } else {
            app.toolbars.buttons["BackButton"].firstMatch.tap()
        }
    }

    /// Launches the app and closes the first-launch guide if it shows.
    @MainActor
    private func launch(arguments: [String] = [], before: (XCUIApplication) -> Void = { _ in }) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += arguments
        before(app)
        app.launch()
        let guide = app.buttons["guide.continue"]
        if guide.waitForExistence(timeout: 3) {
            guide.tap()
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

        // The main tabs are present in the tab bar, and only those: search
        // is a field on the Tools list, not a tab.
        XCTAssertTrue(tab("Tools", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(tab("Jobs", in: app).exists)
        XCTAssertTrue(tab("Settings", in: app).exists)
        if app.tabBars.firstMatch.exists {
            XCTAssertEqual(app.tabBars.firstMatch.buttons.count, 3)
        }

        // The Jobs tab opens; with nothing handed off it explains itself.
        tab("Jobs", in: app).tap()
        XCTAssertTrue(app.navigationBars["Jobs"].waitForExistence(timeout: 5))

        // Selecting Settings shows its navigation bar.
        tab("Settings", in: app).tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }

    /// Opens every tool from the Tools tab and checks that its own screen
    /// appears, so a tool falling back to "Tool Unavailable" fails here.
    @MainActor
    func testEachToolOpensItsScreen() throws {
        let app = launch()

        XCTAssertTrue(tab("Tools", in: app).waitForExistence(timeout: 5))
        tab("Tools", in: app).tap()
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
            goBack(from: title, in: app)
            XCTAssertTrue(app.navigationBars["Penknife"].waitForExistence(timeout: 5))
        }
    }

    /// The Tools list's search field: typing filters the list to matching
    /// tools, a result opens its screen, and clearing the field brings the
    /// category sections back.
    @MainActor
    func testSearchingTheToolsList() throws {
        let app = launch()
        XCTAssertTrue(tab("Tools", in: app).waitForExistence(timeout: 5))
        tab("Tools", in: app).tap()
        XCTAssertTrue(app.navigationBars["Penknife"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Link Cleaner"].waitForExistence(timeout: 5))

        // The field may start scrolled out of sight under the title.
        let field = app.searchFields["Search Tools"].firstMatch
        if !field.waitForExistence(timeout: 3) || !field.isHittable {
            app.swipeDown()
        }
        XCTAssertTrue(field.waitForExistence(timeout: 5), "No Search Tools field")
        field.tap()
        field.typeText("password")

        // Only the matching tool is listed, without category sections.
        let result = app.staticTexts["Password Generator"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Link Cleaner"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Network Tools"].exists)

        // A search with no results says so.
        field.typeText("zzzz")
        let noResults = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'No Results'")).firstMatch
        XCTAssertTrue(noResults.waitForExistence(timeout: 5))
        for _ in 0..<4 { field.typeText(XCUIKeyboardKey.delete.rawValue) }

        // A result opens its screen, as tapping it in the list does.
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        result.tap()
        XCTAssertTrue(app.navigationBars["Password Generator"].waitForExistence(timeout: 5))
        goBack(from: "Password Generator", in: app)

        // Clearing the search brings every tool and the sections back.
        let clear = app.searchFields["Search Tools"].buttons.firstMatch
        if clear.waitForExistence(timeout: 3) {
            clear.tap()
        }
        let cancel = app.buttons["Cancel"].firstMatch
        if cancel.exists { cancel.tap() }
        XCTAssertTrue(app.staticTexts["Link Cleaner"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Password Generator"].exists)
        let header = app.staticTexts.matching(NSPredicate(format: "label ==[c] 'Privacy'")).firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 5), "The category sections did not come back")
    }

    /// Switching to another tab and back keeps the Photo Privacy screen
    /// and its state. The mode is changed away from the default first, so
    /// a recreated screen would show the default again. Photos cannot be
    /// picked in a UI test, so keeping them is covered by the model's unit
    /// tests (PhotoPrivacyModelLifetimeTests) instead.
    @MainActor
    func testPhotoPrivacyKeepsStateAcrossTabSwitch() throws {
        let app = launch()

        XCTAssertTrue(tab("Tools", in: app).waitForExistence(timeout: 5))
        tab("Tools", in: app).tap()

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
        tab("Settings", in: app).tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        tab("Tools", in: app).tap()

        // Still on Photo Privacy, with the chosen mode.
        XCTAssertTrue(app.navigationBars["Photo Privacy"].waitForExistence(timeout: 5))
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertTrue(picker.label.contains("Remove All Metadata"), "Mode was reset: \(picker.label)")
    }

    /// Settings opens the "How Penknife Works" guide, which closes with Continue.
    @MainActor
    func testSettingsShowsTheGuide() throws {
        let app = launch()
        XCTAssertTrue(tab("Settings", in: app).waitForExistence(timeout: 5))
        tab("Settings", in: app).tap()
        let row = app.buttons["How Penknife Works"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        // The Settings row has the same title, so the sheet is found by
        // its Continue button.
        let proceed = app.buttons["guide.continue"]
        XCTAssertTrue(proceed.waitForExistence(timeout: 5))
        XCTAssertEqual(proceed.label, "Continue")
        proceed.tap()
        XCTAssertTrue(proceed.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }

    /// Saves a finished job's video to the simulator's real photo library.
    /// Photos runs its change block on its own queue, so the app stops
    /// here if that block is ever main-actor isolated again.
    ///
    /// The Debug-only launch argument seeds one finished Video Compressor
    /// job with a tiny generated .mov (see UITestJobSeed in the app).
    @MainActor
    func testSavingAJobVideoToPhotos() throws {
        // Accept the add-only Photos prompt when it shows. Resetting the
        // Photos permission makes it show again on most runs; if access was
        // already given there is no prompt and the save goes straight on.
        let monitor = addUIInterruptionMonitor(withDescription: "Photos access") { alert in
            let allow = alert.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] 'Allow'")).firstMatch
            guard allow.exists else { return false }
            allow.tap()
            return true
        }
        defer { removeUIInterruptionMonitor(monitor) }

        let app = launch(arguments: ["-seed-finished-video-job"]) { app in
            app.resetAuthorizationStatus(for: .photos)
        }
        XCTAssertTrue(tab("Jobs", in: app).waitForExistence(timeout: 5))
        tab("Jobs", in: app).tap()
        XCTAssertTrue(app.navigationBars["Jobs"].waitForExistence(timeout: 5))

        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Video Compressor'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "The seeded job is missing")
        row.tap()
        XCTAssertTrue(app.navigationBars["Job"].waitForExistence(timeout: 5))

        let save = app.buttons["Save to Photos"].firstMatch
        if !save.waitForExistence(timeout: 5) { app.swipeUp() }
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()

        // The monitor runs only when the test next touches the app, so tap
        // the top of the screen, where nothing reacts, until the result
        // shows or the app is gone.
        let saved = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Saved 1 video to Photos'")).firstMatch
        let denied = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'allowed to add photos'")).firstMatch
        for _ in 0..<5 {
            if saved.waitForExistence(timeout: 3) { break }
            guard app.state == .runningForeground else { break }
            XCTAssertFalse(denied.exists, "Photos add access is denied on this simulator")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)).tap()
        }
        XCTAssertEqual(app.state, .runningForeground, "Penknife stopped while saving to Photos")
        XCTAssertTrue(saved.exists, "The saved message did not appear")
    }

    /// A job reads as one row: file name, tool, size, time and state, in one
    /// VoiceOver label.
    @MainActor
    func testJobRowReadsAsOneLine() throws {
        let app = launch(arguments: ["-seed-finished-video-job"])
        XCTAssertTrue(tab("Jobs", in: app).waitForExistence(timeout: 5))
        tab("Jobs", in: app).tap()
        XCTAssertTrue(app.navigationBars["Jobs"].waitForExistence(timeout: 5))

        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Seed Video.mov, Video Compressor, ' AND label ENDSWITH ', Done'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "The job row's label: \(app.buttons.allElementsBoundByIndex.map(\.label))")
        XCTAssertTrue(row.label.contains("kB"), row.label)
    }

    /// The finished job's detail has no empty space between State and
    /// Created. The gap was inside the State row itself (a Label as its
    /// value made the cell about 116 pt tall, against 52 pt for the rows
    /// around it), so the check compares row heights as well as order.
    @MainActor
    func testJobDetailHasNoEmptyRowAfterState() throws {
        let app = launch(arguments: ["-seed-finished-video-job"])
        XCTAssertTrue(tab("Jobs", in: app).waitForExistence(timeout: 5))
        tab("Jobs", in: app).tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Seed Video.mov'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        XCTAssertTrue(app.navigationBars["Job"].waitForExistence(timeout: 5))

        // The form's rows, top to bottom.
        let cells = app.collectionViews.firstMatch.cells.allElementsBoundByIndex
            .filter(\.exists)
            .sorted { $0.frame.minY < $1.frame.minY }
        let descriptions = cells.map { cell in
            "\(Int(cell.frame.minY))–\(Int(cell.frame.maxY)): [\(cell.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " | "))]"
        }.joined(separator: "\n")
        let tool = try XCTUnwrap(cells.firstIndex { $0.staticTexts["Tool"].exists }, descriptions)
        let state = try XCTUnwrap(cells.firstIndex { $0.staticTexts["State"].exists }, descriptions)
        let created = try XCTUnwrap(cells.firstIndex { $0.staticTexts["Created"].exists }, descriptions)

        // Created is the very next row after State, with no gap between them.
        XCTAssertEqual(created, state + 1, descriptions)
        XCTAssertLessThanOrEqual(cells[created].frame.minY - cells[state].frame.maxY, 1, descriptions)
        // The State row is as tall as the one-line rows around it.
        XCTAssertLessThanOrEqual(cells[state].frame.height, cells[tool].frame.height + 4, descriptions)
        XCTAssertTrue(cells[state].staticTexts["State, Done"].exists || cells[state].staticTexts["Done"].exists, descriptions)
    }

    /// An app screen's primary action is pinned above the tab bar, never
    /// under it: the finished job's Share.
    @MainActor
    func testPrimaryActionSitsAboveTheTabBar() throws {
        let app = launch(arguments: ["-seed-finished-video-job"])
        XCTAssertTrue(tab("Jobs", in: app).waitForExistence(timeout: 5))
        tab("Jobs", in: app).tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Seed Video.mov'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        XCTAssertTrue(app.navigationBars["Job"].waitForExistence(timeout: 5))

        let share = app.buttons["Share"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 5))
        XCTAssertTrue(share.isHittable)
        let tabBar = app.tabBars.firstMatch
        if tabBar.exists {
            XCTAssertLessThanOrEqual(share.frame.maxY, tabBar.frame.minY + 1, "Share \(share.frame) overlaps the tab bar \(tabBar.frame)")
        }
        // Wide, not a toolbar icon.
        XCTAssertGreaterThan(share.frame.width, app.windows.firstMatch.frame.width * 0.6)
    }

    /// A host that isn't a full address is never flagged while typing:
    /// Look Up is enabled once something is typed, the one message under
    /// the field appears when it is tapped, and editing clears it.
    @MainActor
    func testNetworkToolsAsksForAFullAddress() throws {
        let app = launch()
        XCTAssertTrue(tab("Tools", in: app).waitForExistence(timeout: 5))
        tab("Tools", in: app).tap()
        openTool("Network Tools", in: app)
        app.staticTexts["DNS Lookup"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["DNS Lookup"].waitForExistence(timeout: 5))

        let field = app.textFields["example.com"].firstMatch
        let lookUp = app.buttons["Look Up"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertFalse(lookUp.isEnabled, "Look Up is enabled with an empty field")
        field.tap()
        field.typeText("hello")
        let message = app.staticTexts["Enter a full address, like apple.com."]
        XCTAssertFalse(message.waitForExistence(timeout: 1), "A problem showed while typing")
        XCTAssertTrue(lookUp.isEnabled)

        lookUp.tap()
        XCTAssertTrue(message.waitForExistence(timeout: 5))

        // Back in the field, after the text, to edit it.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        field.typeText(".com")
        XCTAssertTrue(message.waitForNonExistence(timeout: 5))
        XCTAssertTrue(lookUp.isEnabled)
    }

    // MARK: - Color Picker gestures

    /// Opens Color Picker with the Debug fixture photo and returns the
    /// photo, once loaded.
    @MainActor
    private func openColorPickerWithFixture() throws -> (XCUIApplication, XCUIElement) {
        let app = launch(arguments: ["-color-picker-fixture"])
        XCTAssertTrue(tab("Tools", in: app).waitForExistence(timeout: 5))
        tab("Tools", in: app).tap()
        openTool("Color Picker", in: app)
        let photo = app.otherElements["colorPicker.photo"].firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 15), "The fixture photo didn't load")
        return (app, photo)
    }

    /// Waits until `element`'s value is no longer `old`.
    @MainActor
    private func waitForValueChange(of element: XCUIElement, from old: String, timeout: TimeInterval = 5) -> Bool {
        let changed = NSPredicate(format: "value != %@", old)
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: changed, object: element)], timeout: timeout) == .completed
    }

    /// A tap picks the color under it.
    @MainActor
    func testTappingThePhotoPicksAColor() throws {
        let (_, photo) = try openColorPickerWithFixture()
        let before = try XCTUnwrap(photo.value as? String)
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.2)).tap()
        XCTAssertTrue(waitForValueChange(of: photo, from: before), "The tap didn't pick a color: still \(before)")
    }

    /// Touching and holding, then dragging, moves the point, and the form
    /// doesn't scroll.
    @MainActor
    func testPressAndDragMovesThePointWithoutScrolling() throws {
        let (_, photo) = try openColorPickerWithFixture()
        let before = try XCTUnwrap(photo.value as? String)
        let frame = photo.frame
        let start = photo.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        let end = photo.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.25))
        start.press(forDuration: 0.5, thenDragTo: end)
        XCTAssertTrue(waitForValueChange(of: photo, from: before), "The drag didn't move the point: still \(before)")
        XCTAssertEqual(photo.frame.minY, frame.minY, accuracy: 1, "The form scrolled during the drag")
    }

    /// A quick swipe that starts on the photo scrolls the form.
    @MainActor
    func testASwipeOnThePhotoScrolls() throws {
        let (_, photo) = try openColorPickerWithFixture()
        let frame = photo.frame
        photo.swipeUp()
        XCTAssertLessThan(photo.frame.minY, frame.minY - 20, "The form didn't scroll")
    }

    // MARK: - Notifications

    /// Tapping the job's notification while Penknife is in the background
    /// opens the job, and Penknife keeps running (it used to end here).
    @MainActor
    func testTappingTheJobNotificationOpensTheJob() throws {
        let app = launch(arguments: ["-seed-finished-video-job", "-schedule-job-notification"])
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

        // Allow notifications if this simulator hasn't been asked yet.
        // The notification is due 12 s after the job is seeded, so the app
        // is in the background by then.
        let allow = springboard.alerts.buttons["Allow"].firstMatch
        if allow.waitForExistence(timeout: 2) {
            allow.tap()
        }
        XCTAssertTrue(tab("Jobs", in: app).waitForExistence(timeout: 5))

        // Leave the app; the notification arrives a few seconds later.
        XCUIDevice.shared.press(.home)
        let banner = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Ready to finish in Penknife'"))
            .firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 25), "No notification banner")
        banner.tap()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10), "Penknife isn't running: \(app.state.rawValue)")
        XCTAssertTrue(app.navigationBars["Job"].waitForExistence(timeout: 10), "The job didn't open")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// Copy buttons are icons at the end of their value's row, and the
    /// Color Picker's HEX value, its copy icon and Add to Palette share one
    /// header row.
    @MainActor
    func testCopyIconsSitOnTheirValueRows() throws {
        let app = launch()
        XCTAssertTrue(tab("Tools", in: app).waitForExistence(timeout: 5))
        tab("Tools", in: app).tap()

        openTool("Password Generator", in: app)
        let password = app.staticTexts["passwordGenerator.value"].firstMatch
        let copyPassword = app.buttons["Copy password"].firstMatch
        XCTAssertTrue(password.waitForExistence(timeout: 5))
        XCTAssertTrue(copyPassword.exists)
        assertSameRow(copyPassword, password)
        goBack(from: "Password Generator", in: app)

        openTool("Color Picker", in: app)
        let copyHex = app.buttons["Copy HEX"].firstMatch
        for _ in 0..<4 where !(copyHex.exists && copyHex.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(copyHex.isHittable, "No Copy HEX button")
        // One header row: the HEX value's copy icon and Add to Palette side
        // by side, with the color space under the value; no separate HEX
        // or "Fits in sRGB" rows.
        let addToPalette = app.buttons["Add to Palette"].firstMatch
        XCTAssertTrue(addToPalette.exists)
        XCTAssertLessThan(abs(addToPalette.frame.midY - copyHex.frame.midY), 4, "Add to Palette is not on the HEX row")
        XCTAssertGreaterThan(addToPalette.frame.minX, copyHex.frame.minX)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == 'sRGB' OR label BEGINSWITH 'Display P3,'")).firstMatch.exists)
        XCTAssertFalse(app.staticTexts["HEX"].exists)
        XCTAssertFalse(app.staticTexts["Fits in sRGB"].exists)
        XCTAssertFalse(app.staticTexts["Nearest sRGB"].exists)
    }

    /// Opens a tool from the Tools list by its title.
    @MainActor
    private func openTool(_ title: String, in app: XCUIApplication) {
        XCTAssertTrue(app.navigationBars["Penknife"].waitForExistence(timeout: 5))
        let row = app.staticTexts[title].firstMatch
        for _ in 0..<3 where !(row.exists && row.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(row.isHittable, "No row for \(title)")
        row.tap()
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5), "\(title) did not open")
    }

    /// Fails unless `button` is vertically within `value`'s row.
    @MainActor
    private func assertSameRow(_ button: XCUIElement, _ value: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let row = value.frame.insetBy(dx: 0, dy: -12)
        XCTAssertTrue(row.minY <= button.frame.midY && button.frame.midY <= row.maxY,
                      "\(button.label) at \(button.frame) is not on the row of \(value.frame)", file: file, line: line)
        XCTAssertGreaterThan(button.frame.minX, value.frame.minX, "The copy icon is not at the trailing end", file: file, line: line)
    }

    /// On regular width the Tools tab shows the list and the tool side by
    /// side. Landscape gives regular width only on some displays (such as
    /// an unfolded iPhone Duo); elsewhere the test is skipped. Unfolding
    /// cannot be simulated, so the inner display is on the manual list.
    @MainActor
    func testSplitLayoutOpensAToolBesideTheList() throws {
        let app = launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        guard isSplitLayout(app) else {
            throw XCTSkip("Compact width in landscape on this display; the split layout needs regular width.")
        }
        let row = app.staticTexts["Link Cleaner"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        // The tool opens in the detail while the list stays visible.
        XCTAssertTrue(app.navigationBars["Link Cleaner"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Penknife"].exists, "The tool list should stay beside the tool")
    }

    /// On regular width Text Tools shows its input and its result side by
    /// side (iOS 27.1 and later); skipped where landscape is compact.
    @MainActor
    func testTextToolsShowsInputBesideResultOnRegularWidth() throws {
        let app = launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        guard isSplitLayout(app) else {
            throw XCTSkip("Compact width in landscape on this display; the split layout needs regular width.")
        }
        let row = app.staticTexts["Text Tools"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        // Typed text shows its statistics in a column beside the input.
        let input = app.textViews.firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText("one two three")
        let words = app.staticTexts["Words"].firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(words.frame.minX, input.frame.maxX, "The result should be beside the input")
    }

    // MARK: - State across a width change

    /// Opens `tool` from the Tools tab, and then `screen` inside it if
    /// given, in portrait (compact width).
    @MainActor
    private func open(_ tool: String, then screen: String? = nil, in app: XCUIApplication) {
        // A failed earlier test may have stopped in landscape.
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.navigationBars["Penknife"].waitForExistence(timeout: 5))
        // Rows below the fold exist only once scrolled to.
        let row = app.staticTexts[tool].firstMatch
        for _ in 0..<4 where !(row.exists && row.isHittable) {
            app.swipeUp()
        }
        row.tap()
        XCTAssertTrue(app.navigationBars[tool].waitForExistence(timeout: 5))
        if let screen {
            app.staticTexts[screen].firstMatch.tap()
            XCTAssertTrue(app.navigationBars[screen].waitForExistence(timeout: 5))
        }
    }

    /// Whether the Tools tab is a split view: its sidebar has the system's
    /// Hide Sidebar or Show Sidebar button, which a stack never has. The
    /// detail may show a tool already (the last one used), so the "Choose
    /// a Tool" placeholder can't tell.
    @MainActor
    private func isSplitLayout(_ app: XCUIApplication) -> Bool {
        app.buttons.matching(NSPredicate(format: "label == 'Hide Sidebar' OR label == 'Show Sidebar'")).firstMatch.waitForExistence(timeout: 5)
    }

    /// Rotates to landscape and back, checking `isKept` each time. Skips
    /// when landscape is compact too (the width class never changes).
    @MainActor
    private func changeWidth(of app: XCUIApplication, screen: String, sidebar: String = "Penknife", isKept: () -> Bool) throws {
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        // Regular width shows the list beside the open screen.
        guard app.navigationBars[sidebar].waitForExistence(timeout: 5) else {
            throw XCTSkip("Compact width in landscape on this display; the width class does not change.")
        }
        XCTAssertTrue(app.navigationBars[screen].waitForExistence(timeout: 5), "\(screen) was closed by the switch to regular width")
        XCTAssertTrue(isKept(), "State lost on the switch to regular width")
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.navigationBars[screen].waitForExistence(timeout: 5), "\(screen) was closed by the switch to compact width")
        XCTAssertTrue(isKept(), "State lost on the switch to compact width")
    }

    /// PDF Tools: the open operation and its option survive a width change.
    @MainActor
    func testPDFOperationAndOptionSurviveAWidthChange() throws {
        let app = launch()
        open("PDF Tools", then: "Compress PDF", in: app)
        let flatten = app.switches["Flatten Pages to Images"].firstMatch
        XCTAssertTrue(flatten.waitForExistence(timeout: 5))
        flatten.switches.firstMatch.tap()
        XCTAssertEqual(flatten.value as? String, "1")
        try changeWidth(of: app, screen: "Compress PDF") {
            app.switches["Flatten Pages to Images"].firstMatch.value as? String == "1"
        }
    }

    /// Network Tools: the open check and the host typed survive a width
    /// change.
    @MainActor
    func testNetworkCheckAndHostSurviveAWidthChange() throws {
        let app = launch()
        open("Network Tools", then: "DNS Lookup", in: app)
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("example.org")
        try changeWidth(of: app, screen: "DNS Lookup") {
            app.textFields.firstMatch.value as? String == "example.org"
        }
    }

    /// QR Studio: the payload type and its fields survive a width change.
    @MainActor
    func testQRStudioFieldsSurviveAWidthChange() throws {
        let app = launch()
        open("QR Studio", in: app)
        // The Type picker is a menu button labelled with its value.
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Type'")).firstMatch.tap()
        app.buttons["Text"].firstMatch.tap()
        let field = app.textFields["Text"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Meet at noon")
        try changeWidth(of: app, screen: "QR Studio") {
            app.textFields["Text"].firstMatch.value as? String == "Meet at noon"
        }
    }

    /// Jobs: the open job survives a width change. A job link opens the
    /// detail, as a job notification does; no job has this ID, so the
    /// detail says so, which is enough to see whether it stays open.
    @MainActor
    func testOpenJobSurvivesAWidthChange() throws {
        let app = launch()
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.navigationBars["Penknife"].waitForExistence(timeout: 5))
        app.open(URL(string: "penknife://job/\(UUID().uuidString)")!)
        XCTAssertTrue(app.navigationBars["Job"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Job Not Found"].exists)
        try changeWidth(of: app, screen: "Job", sidebar: "Jobs") {
            app.staticTexts["Job Not Found"].exists
        }
    }
}
