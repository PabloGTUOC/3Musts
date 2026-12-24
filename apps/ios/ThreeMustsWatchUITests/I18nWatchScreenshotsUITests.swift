import XCTest

final class I18nWatchScreenshotsUITests: XCTestCase {
    private let outputDir = "/tmp/3musts-shots/i18n"

    override func setUpWithError() throws {
        continueAfterFailure = true
        try FileManager.default.createDirectory(
            atPath: outputDir,
            withIntermediateDirectories: true
        )
    }

    @MainActor
    func testCaptureWatchCurrentLanguage() throws {
        let lang = ProcessInfo.processInfo.environment["CAPTURE_LANG"] ?? "es"

        let app = XCUIApplication()
        app.launch()

        // Wait for Watch to sync settings/session and show Rings screen
        let ringsText = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS '3'")
        ).firstMatch
        XCTAssertTrue(ringsText.waitForExistence(timeout: 25), "Watch rings screen did not appear")
        sleep(3) // Allow syncNow() to refresh language from server if changed
        saveShot(name: "\(lang)-10-watch-rings")

        app.terminate()
        app.launchArguments = ["--watch-page", "1"]
        app.launch()
        let add10 = app.buttons["watch_add_10"]
        XCTAssertTrue(add10.waitForExistence(timeout: 10), "Watch Move +10 button not found")
        sleep(2)
        saveShot(name: "\(lang)-11-watch-move")
    }

    @MainActor
    private func saveShot(name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)

        let fileURL = URL(fileURLWithPath: "\(outputDir)/\(name).png")
        try? shot.pngRepresentation.write(to: fileURL)
    }
}
