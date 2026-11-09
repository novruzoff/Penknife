//
//  StatusStyleUITests.swift
//  PenknifeUITests
//

import XCTest

/// Photo Privacy's cleaned row in light and dark appearance: "Found" before
/// cleaning, then only "Removed" (green checkmark) and any "Not kept"
/// (yellow triangle), with the originals footer under the Photos card.
final class StatusStyleUITests: XCTestCase {
    @MainActor
    func testCleanedPhotoRowInLightAndDark() throws {
        defer { XCUIDevice.shared.appearance = .light }
        for (appearance, name) in [(XCUIDevice.Appearance.light, "light"), (.dark, "dark")] {
            XCUIDevice.shared.appearance = appearance
            // The system takes a moment to switch appearance.
            sleep(2)
            let app = XCUIApplication()
            app.launchArguments += ["-photo-privacy-fixture"]
            app.launch()
            let guide = app.navigationBars["How Penknife Works"]
            if guide.waitForExistence(timeout: 3) { guide.buttons["Done"].tap() }
            app.tabBars.buttons["Tools"].tap()
            let row = app.staticTexts["Photo Privacy"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            row.tap()

            let removed = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Removed'")).firstMatch
            XCTAssertTrue(removed.waitForExistence(timeout: 15), "The fixture photo wasn't cleaned")
            // After cleaning, "Found" is gone.
            XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Found'")).firstMatch.exists)
            let footer = app.staticTexts["Only copies are cleaned; originals keep their metadata."]
            for _ in 0..<3 where !(footer.exists && footer.isHittable) { app.swipeUp() }
            XCTAssertTrue(footer.exists)
            snap("photo-privacy-row-\(name)", app)
            app.terminate()
        }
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
