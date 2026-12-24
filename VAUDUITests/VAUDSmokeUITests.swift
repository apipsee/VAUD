import XCTest

final class VAUDSmokeUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testTabsAndAudioSourceMenu() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest"]
        app.launch()

        XCTAssertTrue(app.buttons["audio-picker-button"].waitForExistence(timeout: 30), "Home should show the audio picker button")
        XCTAssertTrue(app.buttons["record-button"].exists, "Record button should exist")
        XCTAssertTrue(app.buttons["visualizer-empty"].exists, "Visualizer empty state should exist")
        snapshot("01-home")

        tap(app, "tab-gallery")
        XCTAssertTrue(app.buttons["gallery-record"].waitForExistence(timeout: 6), "Gallery empty state expected")
        snapshot("02-gallery")

        tap(app, "tab-sort")
        XCTAssertTrue(app.buttons["empty-import-files"].waitForExistence(timeout: 6), "Sort empty state expected")
        snapshot("03-sort")

        tap(app, "tab-folders")
        XCTAssertTrue(app.buttons["folders-record"].waitForExistence(timeout: 6), "Folders empty state expected")
        snapshot("04-folders")

        tap(app, "tab-settings")
        XCTAssertTrue(app.staticTexts["Pengaturan"].waitForExistence(timeout: 6), "Settings title expected")
        snapshot("05-settings")

        tap(app, "tab-home")
        app.buttons["audio-picker-button"].tap()
        XCTAssertTrue(app.buttons["source-files"].waitForExistence(timeout: 6), "Audio source menu expected")
        snapshot("06-source-menu")
        app.buttons["source-files"].tap()
        sleep(3)
        snapshot("07-file-picker")
    }

    private func tap(_ app: XCUIApplication, _ identifier: String) {
        let button = app.buttons[identifier]
        XCTAssertTrue(button.waitForExistence(timeout: 8), "Missing \(identifier)")
        button.tap()
        usleep(700_000)
    }

    private func snapshot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
