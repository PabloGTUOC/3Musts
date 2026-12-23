import XCTest

final class M2bWalkthroughUITests: XCTestCase {
    @MainActor
    func testM2bLightWalkthrough() throws {
        let app = XCUIApplication()
        app.launch()

        signInIfNeeded(app)

        let todayTitle = app.staticTexts["today_title"]
        XCTAssertTrue(todayTitle.waitForExistence(timeout: 45), "Today screen did not appear")
        sleep(2)

        // 1. Move detail sheet (medium detent) — tap info on Legs (unilateral Bodyweight Reverse Lunge!)
        let legsInfo = app.buttons["move_info_legs"]
        XCTAssertTrue(legsInfo.waitForExistence(timeout: 5), "move_info_legs button missing")
        legsInfo.tap()

        let detailTitle = app.staticTexts["exercise_detail_title"]
        XCTAssertTrue(detailTitle.waitForExistence(timeout: 5), "Exercise detail sheet did not appear")
        sleep(1)
        saveScreenshot(name: "01-move-detail-medium")

        // 2. Expand sheet to large detent by dragging the title/grabber upward
        let startCoord = detailTitle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let endCoord = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        startCoord.press(forDuration: 0.05, thenDragTo: endCoord)
        sleep(1)
        saveScreenshot(name: "02-move-detail-large")

        // Close detail sheet
        let closeDetail = app.buttons["Close exercise details"]
        if closeDetail.waitForExistence(timeout: 3) {
            closeDetail.tap()
        } else {
            app.swipeDown()
        }
        XCTAssertTrue(todayTitle.waitForExistence(timeout: 5))

        // 3. Open Stretch player -> verify How-to panel
        let stretchCard = app.buttons["stretch_card"]
        XCTAssertTrue(stretchCard.waitForExistence(timeout: 5))
        stretchCard.tap()

        let howToPanel = app.otherElements["stretch_howto_panel"]
        let skipButton = app.buttons["stretch_skip_button"]
        XCTAssertTrue(skipButton.waitForExistence(timeout: 5))
        _ = howToPanel.waitForExistence(timeout: 3)
        sleep(1)
        saveScreenshot(name: "03-stretch-howto")

        // 4. Tap Skip once -> enters 5s transition showing next step's image, name, and first 2 lines
        skipButton.tap()
        sleep(1)
        saveScreenshot(name: "04-stretch-transition")

        // Close Stretch player quickly (<30s active -> must NOT log)
        let closeStretch = app.buttons["stretch_close_button"]
        XCTAssertTrue(closeStretch.waitForExistence(timeout: 5))
        closeStretch.tap()
        XCTAssertTrue(todayTitle.waitForExistence(timeout: 5))

        // 5. Open Meditation setup -> shows 5 practices + Voice guidance toggle
        let meditateCard = app.buttons["meditate_card"]
        XCTAssertTrue(meditateCard.waitForExistence(timeout: 5))
        meditateCard.tap()

        let beginMeditation = app.buttons["meditate_begin_button"]
        XCTAssertTrue(beginMeditation.waitForExistence(timeout: 5))
        sleep(1)
        saveScreenshot(name: "05-meditation-setup")

        // Select Focus reset or Loving-kindness and begin session
        let lovingKindnessCard = app.buttons["practice_card_loving_kindness"]
        if lovingKindnessCard.waitForExistence(timeout: 2) {
            lovingKindnessCard.tap()
        }
        beginMeditation.tap()

        // 6. Meditation session showing Settle ("Breathe naturally") + guidance cue line
        let settleLabel = app.staticTexts["meditation_settle_label"]
        XCTAssertTrue(settleLabel.waitForExistence(timeout: 5), "Settle should show 'Breathe naturally'")
        sleep(2)
        saveScreenshot(name: "06-meditation-session")
    }

    @MainActor
    func testM2bDarkDetailSheet() throws {
        let app = XCUIApplication()
        app.launch()

        signInIfNeeded(app)

        let todayTitle = app.staticTexts["today_title"]
        XCTAssertTrue(todayTitle.waitForExistence(timeout: 45))
        sleep(1)

        let legsInfo = app.buttons["move_info_legs"]
        XCTAssertTrue(legsInfo.waitForExistence(timeout: 5))
        legsInfo.tap()

        let detailTitle = app.staticTexts["exercise_detail_title"]
        XCTAssertTrue(detailTitle.waitForExistence(timeout: 5))

        // Expand to large detent so full sheet (images, chips, how-to, tips, muscles, swap) is visible in dark mode
        let startCoord = detailTitle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let endCoord = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        startCoord.press(forDuration: 0.05, thenDragTo: endCoord)
        sleep(1)
        saveScreenshot(name: "07-move-detail-dark")
    }

    @MainActor
    private func signInIfNeeded(_ app: XCUIApplication) {
        let emailField = app.textFields["email_field"]
        if emailField.waitForExistence(timeout: 4) {
            emailField.tap()
            emailField.typeText("dev@3musts.local")

            let passwordField = app.secureTextFields["password_field"]
            passwordField.tap()
            passwordField.typeText("devpassword123")

            app.buttons["sign_in_button"].tap()
        }
    }

    @MainActor
    private func saveScreenshot(name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
