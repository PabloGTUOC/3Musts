import XCTest

final class I18nScreenshotsUITests: XCTestCase {
    private let outputDir = "/tmp/3musts-shots/i18n"

    override func setUpWithError() throws {
        continueAfterFailure = true
        try FileManager.default.createDirectory(
            atPath: outputDir,
            withIntermediateDirectories: true
        )
    }

    @MainActor
    func testCaptureSpanishAndGermanScreens() throws {
        let app = XCUIApplication()
        app.launch()

        signInIfNeeded(app)

        let todayTitle = app.staticTexts["today_title"]
        XCTAssertTrue(todayTitle.waitForExistence(timeout: 45), "Today screen did not appear")

        let notNow = app.buttons["notification_not_now_button"]
        if notNow.waitForExistence(timeout: 2) {
            notNow.tap()
        }

        // Ensure some reps are logged today so progress rings & Day Detail & Medium Widget look realistic
        if app.staticTexts["move_total_label"].label.hasPrefix("0 /") {
            app.buttons["block_legs"].tap()
            app.buttons["quick_add_25"].tap()
            app.buttons["block_core"].tap()
            app.buttons["quick_add_10"].tap()
        }

        // Capture German first, then Spanish (so dev user finishes on Spanish as required)
        try captureAllScreens(app: app, langCode: "de")
        try captureAllScreens(app: app, langCode: "es")
    }

    @MainActor
    private func captureAllScreens(app: XCUIApplication, langCode: String) throws {
        // Switch language in Profile (no relaunch!)
        let profileTab = app.buttons["tab_profile"]
        XCTAssertTrue(profileTab.waitForExistence(timeout: 5))
        profileTab.tap()
        XCTAssertTrue(app.staticTexts["profile_title"].waitForExistence(timeout: 5))

        // Scroll to language picker and tap language button
        let langButton = app.buttons["language_option_\(langCode)"]
        for _ in 0..<4 where !langButton.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(langButton.waitForExistence(timeout: 5), "Language button \(langCode) not found")
        langButton.tap()
        sleep(2) // Allow debounced PATCH /v1/me/settings and widget reload

        // Scroll back to top of Profile and screenshot Profile
        for _ in 0..<4 {
            app.swipeDown()
        }
        sleep(1)
        saveShot(name: "\(langCode)-06-profile")

        // 1. Today (with tab bar)
        app.buttons["tab_today"].tap()
        XCTAssertTrue(app.staticTexts["today_title"].waitForExistence(timeout: 5))
        sleep(1)
        saveShot(name: "\(langCode)-01-today")

        // 2. Exercise detail & Swap sheet
        let legsInfo = app.buttons["move_info_legs"]
        XCTAssertTrue(legsInfo.waitForExistence(timeout: 5))
        legsInfo.tap()
        let detailTitle = app.staticTexts["exercise_detail_title"]
        XCTAssertTrue(detailTitle.waitForExistence(timeout: 5))
        // Drag to large detent
        let startCoord = detailTitle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let endCoord = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        startCoord.press(forDuration: 0.05, thenDragTo: endCoord)
        sleep(1)
        saveShot(name: "\(langCode)-07-exercise-detail")

        let swapButton = app.buttons["swap_exercise_button"]
        if !swapButton.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(swapButton.waitForExistence(timeout: 5))
        swapButton.tap()
        XCTAssertTrue(app.staticTexts["swap_sheet_title"].waitForExistence(timeout: 5))
        sleep(2)
        saveShot(name: "\(langCode)-08-swap-sheet")

        let closeSwap = app.buttons["swap_sheet_close_button"]
        if closeSwap.exists { closeSwap.tap() } else { app.swipeDown() }
        sleep(1)
        let closeDetail = app.buttons["exercise_detail_close_button"]
        if closeDetail.exists { closeDetail.tap() } else { app.swipeDown() }
        sleep(1)

        // 3. Stretch player (hold & transition)
        let stretchCard = app.buttons["stretch_card"]
        if !stretchCard.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(stretchCard.waitForExistence(timeout: 5))
        stretchCard.tap()
        let skipBtn = app.buttons["stretch_skip_button"]
        XCTAssertTrue(skipBtn.waitForExistence(timeout: 5))
        sleep(1)
        saveShot(name: "\(langCode)-02a-stretch-hold")

        // Skip once to enter 5-second transition ("Get ready · 5")
        skipBtn.tap()
        usleep(400_000)
        saveShot(name: "\(langCode)-02b-stretch-transition")

        let closeStretch = app.buttons["stretch_close_button"]
        if closeStretch.exists { closeStretch.tap() }
        sleep(1)

        // 4. Meditation setup & session
        let meditateCard = app.buttons["meditate_card"]
        if !meditateCard.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(meditateCard.waitForExistence(timeout: 5))
        meditateCard.tap()
        let beginBtn = app.buttons["meditate_begin_button"]
        XCTAssertTrue(beginBtn.waitForExistence(timeout: 5))
        sleep(1)
        saveShot(name: "\(langCode)-03a-meditate-setup")

        beginBtn.tap()
        sleep(2)
        saveShot(name: "\(langCode)-03b-meditate-session")

        let endMed = app.buttons["meditate_end_button"]
        if endMed.waitForExistence(timeout: 3) {
            endMed.tap()
            let confirmEnd = app.alerts.buttons.matching(
                NSPredicate(format: "label CONTAINS[c] 'Beenden' OR label CONTAINS[c] 'Terminar' OR label CONTAINS[c] 'End'")
            ).firstMatch
            if confirmEnd.waitForExistence(timeout: 3) {
                confirmEnd.tap()
                sleep(1)
            }
        }
        // Dismiss summary sheet ("Back to Today")
        let summaryBtn = app.buttons["meditate_summary_done_button"]
        if summaryBtn.waitForExistence(timeout: 4) {
            summaryBtn.tap()
            sleep(1)
        }

        // 5. History & Day detail
        app.buttons["tab_history"].tap()
        XCTAssertTrue(app.staticTexts["history_title"].waitForExistence(timeout: 5))
        sleep(2)
        saveShot(name: "\(langCode)-04-history")

        let editToday = app.buttons["history_edit_today_button"]
        XCTAssertTrue(editToday.waitForExistence(timeout: 5))
        editToday.tap()
        XCTAssertTrue(app.staticTexts["day_detail_title"].waitForExistence(timeout: 5))
        sleep(1)
        saveShot(name: "\(langCode)-05-day-detail")

        let closeDayDetail = app.buttons["day_detail_close_button"]
        if closeDayDetail.exists { closeDayDetail.tap() } else { app.swipeDown() }
        sleep(1)

        // 6. Medium widget on Home Screen
        XCUIDevice.shared.press(.home)
        sleep(2)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // Ensure medium widget exists if not yet added
        let mediumWidgetMove = springboard.staticTexts.matching(
            NSPredicate(format: "label IN {'Move', 'Moverse', 'Bewegen'}")
        ).firstMatch
        if !mediumWidgetMove.waitForExistence(timeout: 2) {
            springboard.swipeLeft()
            sleep(1)
        }
        if !mediumWidgetMove.waitForExistence(timeout: 2) {
            springboard.swipeRight()
            sleep(1)
            addMediumWidgetIfNeeded(springboard: springboard)
        }
        sleep(2)
        saveShot(name: "\(langCode)-09-medium-widget")

        // Relaunch app cleanly to continue
        app.activate()
        XCTAssertTrue(app.staticTexts["history_title"].waitForExistence(timeout: 10) || app.staticTexts["today_title"].waitForExistence(timeout: 10))
    }

    @MainActor
    private func addMediumWidgetIfNeeded(springboard: XCUIApplication) {
        let emptyArea = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.82))
        emptyArea.press(forDuration: 1.5)
        sleep(1)

        let editButton = springboard.buttons["Edit"].firstMatch
        let plusButton = springboard.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Add Widget' OR label == 'Add'")).firstMatch
        if editButton.waitForExistence(timeout: 3) {
            editButton.tap()
            sleep(1)
            let addWidgetItem = springboard.buttons["Add Widget"].firstMatch
            if addWidgetItem.waitForExistence(timeout: 3) {
                addWidgetItem.tap()
            }
        } else if plusButton.waitForExistence(timeout: 3) {
            plusButton.tap()
        }

        let searchField = springboard.searchFields.firstMatch
        if searchField.waitForExistence(timeout: 5) {
            searchField.tap()
            searchField.typeText("3Musts")
            sleep(1)
            let widgetRow = springboard.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] '3Musts'")).firstMatch
            if widgetRow.waitForExistence(timeout: 4) {
                widgetRow.tap()
                sleep(1)
                let galleryCenter = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.45))
                let galleryLeft = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.45))
                galleryCenter.press(forDuration: 0.05, thenDragTo: galleryLeft)
                sleep(1)
                let addBtn = springboard.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Add Widget'")).firstMatch
                if addBtn.waitForExistence(timeout: 4) {
                    addBtn.tap()
                    sleep(1)
                }
            }
        }
        let doneBtn = springboard.buttons["Done"].firstMatch
        if doneBtn.waitForExistence(timeout: 3) {
            doneBtn.tap()
            sleep(1)
        }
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
