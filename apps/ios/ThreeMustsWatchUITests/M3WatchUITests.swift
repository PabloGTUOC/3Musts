import XCTest

final class M3WatchUITests: XCTestCase {
    @MainActor
    func testWatchFlowAndCaptureScreens() throws {
        // 1. Rings page
        let app = XCUIApplication()
        app.launch()

        let ringsText = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'of 3'")).firstMatch
        XCTAssertTrue(ringsText.waitForExistence(timeout: 20), "Watch did not connect / show Rings screen")
        sleep(1)
        saveScreenshot(name: "01-watch-rings")

        // 2. Move page -> capture Move + Crown amount
        app.terminate()
        app.launchArguments = ["--watch-page", "1"]
        app.launch()
        let add10 = app.buttons["watch_add_10"]
        XCTAssertTrue(add10.waitForExistence(timeout: 8), "Watch Move +10 button not found")
        sleep(1)
        saveScreenshot(name: "02-watch-move")

        // 3. Stretch page -> tap Start to capture active stretch player
        app.terminate()
        app.launchArguments = ["--watch-page", "2"]
        app.launch()
        let stretchStart = app.buttons["watch_stretch_start"]
        XCTAssertTrue(stretchStart.waitForExistence(timeout: 8), "Watch Stretch Start button not found")
        stretchStart.tap()
        sleep(2)
        saveScreenshot(name: "03-watch-stretch")

        // 4. Meditation page -> tap Begin to capture active meditation
        app.terminate()
        app.launchArguments = ["--watch-page", "3"]
        app.launch()
        let beginBtn = app.buttons["watch_meditate_begin"]
        XCTAssertTrue(beginBtn.waitForExistence(timeout: 8), "Watch Meditate Begin button not found")
        if !beginBtn.isHittable {
            app.swipeUp()
        }
        beginBtn.tap()
        sleep(3)
        saveScreenshot(name: "04-watch-meditation")
    }

    @MainActor
    private func saveScreenshot(name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
