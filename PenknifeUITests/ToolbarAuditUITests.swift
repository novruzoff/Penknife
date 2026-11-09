//
//  ToolbarAuditUITests.swift
//  PenknifeUITests
//

import XCTest

/// Each screen's top toolbar has at most one Share and one Save to Files
/// (the PDF screens had one per result row), PDF's are disabled until a
/// result exists, and screenshots of every tool screen's toolbar and of the
/// screens this round changed are saved to docs/screens.
final class ToolbarAuditUITests: XCTestCase {

    // MARK: - PDF (item 4)

    @MainActor
    func testEachPDFScreenHasOneShareAndOneSaveToFiles() throws {
        let app = launch(arguments: ["-edit-pages-fixture"])
        open("PDF Tools", in: app)

        // Before a result: one of each, disabled.
        for screen in ["Merge PDFs", "Compress PDF", "PDF to Images", "Images to PDF"] {
            app.staticTexts[screen].firstMatch.tap()
            XCTAssertTrue(app.navigationBars[screen].waitForExistence(timeout: 5))
            sleep(1)
            assertOneEach(app, screen, enabled: false)
            snap("toolbar-pdf-\(slug(screen))", app)
            back(screen, app)
        }

        // With a result: still one of each, now enabled. PDF to Images
        // makes three files, three rows, which gave three of each.
        for (screen, primary) in [("Compress PDF", "Compress"), ("PDF to Images", "Convert")] {
            app.staticTexts[screen].firstMatch.tap()
            XCTAssertTrue(app.navigationBars[screen].waitForExistence(timeout: 5))
            let run = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", primary)).allElementsBoundByIndex.last
            XCTAssertTrue(run?.waitForExistence(timeout: 10) == true)
            XCTAssertTrue(waitUntilEnabled(run!, timeout: 10), "\(screen): the PDF didn't load")
            run!.tap()
            XCTAssertTrue(app.staticTexts["Result"].waitForExistence(timeout: 30), "\(screen) made no result")
            assertOneEach(app, screen, enabled: true)
            snap("toolbar-pdf-\(slug(screen))-result", app)
            back(screen, app)
        }

        app.staticTexts["Edit Pages"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Page 1"].firstMatch.waitForExistence(timeout: 10))
        assertOneEach(app, "Edit Pages", enabled: false)
        snap("toolbar-pdf-edit-pages", app)
    }

    // MARK: - Every other tool screen (item 4)

    @MainActor
    func testToolbarsOfEveryToolScreen() throws {
        let app = launch(arguments: ["-image-tools-fixture", "-photo-privacy-fixture", "-color-picker-fixture"])
        for tool in ["Link Cleaner", "Photo Privacy", "Text Tools", "Password Generator", "QR Studio", "Image Tools", "Color Picker", "Video Compressor"] {
            open(tool, in: app)
            sleep(tool == "Image Tools" || tool == "Photo Privacy" ? 6 : 1)
            assertAtMostOneEach(app, tool)
            snap("toolbar-\(slug(tool))", app)
            back(tool, app)
        }
        open("Network Tools", in: app)
        for check in ["HTTPS Inspector", "DNS Lookup", "TCP Latency", "Network Status"] {
            app.staticTexts[check].firstMatch.tap()
            XCTAssertTrue(app.navigationBars[check].waitForExistence(timeout: 5))
            assertAtMostOneEach(app, check)
            snap("toolbar-network-\(slug(check))", app)
            back(check, app)
        }
        back("Network Tools", app)
        app.terminate()

        let jobs = launch(arguments: ["-seed-finished-video-job"])
        jobs.tabBars.buttons["Jobs"].tap()
        let job = jobs.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Seed Video.mov'")).firstMatch
        XCTAssertTrue(job.waitForExistence(timeout: 10))
        job.tap()
        XCTAssertTrue(jobs.navigationBars["Job"].waitForExistence(timeout: 5))
        assertAtMostOneEach(jobs, "Job")
        snap("toolbar-job-detail", jobs)
    }

    // MARK: - Screens changed this round (items 1, 3, 5)

    @MainActor
    func testChangedScreens() throws {
        let app = launch(arguments: ["-image-tools-fixture", "-photo-privacy-fixture"])
        open("Image Tools", in: app)
        let compressBy = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Compress By'")).firstMatch
        for _ in 0..<4 where !(compressBy.exists && compressBy.isHittable) { app.swipeUp() }
        XCTAssertTrue(compressBy.exists, "No Compress By row")
        XCTAssertTrue(app.staticTexts["Compression"].exists, "No Compression header")
        snap("image-tools-compress-by", app)
        back("Image Tools", app)

        open("Photo Privacy", in: app)
        let kept = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Kept:'")).firstMatch
        XCTAssertTrue(kept.waitForExistence(timeout: 15), "No Kept line after Remove Location Only")
        snap("photo-privacy-kept", app)
    }

    // MARK: - Helpers

    /// The top toolbar's buttons named `label`: those in the top 200 points.
    @MainActor
    private func topButtons(_ app: XCUIApplication, _ label: String) -> [XCUIElement] {
        app.buttons.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex.filter { $0.exists && $0.frame.maxY < 200 }
    }

    @MainActor
    private func assertOneEach(_ app: XCUIApplication, _ screen: String, enabled: Bool, file: StaticString = #filePath, line: UInt = #line) {
        let share = topButtons(app, "Share"), files = topButtons(app, "Save to Files")
        print("TOOLBAR|\(screen)|Share \(share.count)|Save to Files \(files.count)|enabled \(share.first?.isEnabled ?? false)")
        XCTAssertEqual(share.count, 1, "\(screen): \(share.count) Share", file: file, line: line)
        XCTAssertEqual(files.count, 1, "\(screen): \(files.count) Save to Files", file: file, line: line)
        XCTAssertEqual(share.first?.isEnabled, enabled, "\(screen): Share enabled should be \(enabled)", file: file, line: line)
        XCTAssertEqual(files.first?.isEnabled, enabled, "\(screen): Save to Files enabled should be \(enabled)", file: file, line: line)
    }

    @MainActor
    private func assertAtMostOneEach(_ app: XCUIApplication, _ screen: String, file: StaticString = #filePath, line: UInt = #line) {
        let names = app.buttons.allElementsBoundByIndex.filter { $0.exists && $0.frame.maxY < 200 }.map(\.label)
        print("TOOLBAR|\(screen)|\(names.joined(separator: ", "))")
        for label in ["Share", "Save to Files", "Copy result", "Copy clean link", "Copy QR code image"] {
            XCTAssertLessThanOrEqual(names.filter { $0 == label }.count, 1, "\(screen): \(label) more than once", file: file, line: line)
        }
    }

    @MainActor
    private func waitUntilEnabled(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: element)
        return XCTWaiter().wait(for: [enabled], timeout: timeout) == .completed
    }

    private func slug(_ title: String) -> String {
        title.lowercased().replacingOccurrences(of: " ", with: "-")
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
    private func launch(arguments: [String]) -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments += arguments
        app.launch()
        let guide = app.navigationBars["How Penknife Works"]
        if guide.waitForExistence(timeout: 3) { guide.buttons["Done"].tap() }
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

    @MainActor
    private func back(_ title: String, _ app: XCUIApplication) {
        let inBar = app.navigationBars[title].buttons.firstMatch
        if inBar.exists { inBar.tap() } else { app.toolbars.buttons["BackButton"].firstMatch.tap() }
        sleep(1)
    }
}
