import XCTest

final class M2aWalkthroughUITests: XCTestCase {
    @MainActor
    func testSignInLogRepsAndOpenPlayers() throws {
        let app = XCUIApplication()
        app.launch()

        // 1. Sign in screen
        let emailField = app.textFields["email_field"]
        if emailField.waitForExistence(timeout: 8) {
            saveScreenshot(name: "01-signin")
            emailField.tap()
            emailField.typeText("dev@3musts.local")

            let passwordField = app.secureTextFields["password_field"]
            passwordField.tap()
            passwordField.typeText("devpassword123")

            app.buttons["sign_in_button"].tap()
        }

        // 2. Today empty (wait for bootstrap download of plans, catalogue & images)
        let todayTitle = app.staticTexts["today_title"]
        XCTAssertTrue(todayTitle.waitForExistence(timeout: 45), "Today screen did not appear after sign in")
        sleep(1)
        saveScreenshot(name: "02-today-empty")

        // 3. Log +20 legs (legs is selected by default when empty)
        let legsTile = app.buttons["block_legs"]
        if legsTile.waitForExistence(timeout: 5) {
            legsTile.tap()
        }
        let add20 = app.buttons["quick_add_20"]
        XCTAssertTrue(add20.waitForExistence(timeout: 5))
        add20.tap()

        let updatedTotal = app.staticTexts["20 / 300"]
        XCTAssertTrue(updatedTotal.waitForExistence(timeout: 5), "Expected move total to update to 20 / 300 after +20 tap")

        // Wait >2s so debounced sync completes against localhost:8088
        sleep(4)
        saveScreenshot(name: "03-today-logged")

        // 4. Open Stretch player
        let stretchCard = app.buttons["stretch_card"]
        XCTAssertTrue(stretchCard.waitForExistence(timeout: 5))
        stretchCard.tap()
        sleep(2)
        saveScreenshot(name: "04-stretch-player")

        let closeStretch = app.buttons["stretch_close_button"]
        XCTAssertTrue(closeStretch.waitForExistence(timeout: 5))
        closeStretch.tap()

        // 5. Open Meditation setup -> Begin session
        let meditateCard = app.buttons["meditate_card"]
        XCTAssertTrue(meditateCard.waitForExistence(timeout: 5))
        meditateCard.tap()

        let beginMeditation = app.buttons["meditate_begin_button"]
        XCTAssertTrue(beginMeditation.waitForExistence(timeout: 5))
        beginMeditation.tap()
        sleep(3)
        saveScreenshot(name: "05-meditation-session")
    }

    @MainActor
    private func saveScreenshot(name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
