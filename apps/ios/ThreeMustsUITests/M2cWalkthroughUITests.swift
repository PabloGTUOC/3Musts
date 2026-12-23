import XCTest

final class M2cWalkthroughUITests: XCTestCase {
    @MainActor
    func testM2cScreensLight() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--schedule-test-nudge"]
        app.launch()

        signInIfNeeded(app)

        let todayTitle = app.staticTexts["today_title"]
        XCTAssertTrue(todayTitle.waitForExistence(timeout: 45), "Today screen did not appear")

        // Handle notification explainer card if present -> tap Enable reminders + allow system alert
        let enableReminders = app.buttons["Enable reminders"]
        if enableReminders.waitForExistence(timeout: 3) {
            let monitor = addUIInterruptionMonitor(withDescription: "Notifications permission") { alert in
                let allow = alert.buttons["Allow"]
                if allow.exists {
                    allow.tap()
                    return true
                }
                return false
            }
            enableReminders.tap()
            sleep(1)
            app.tap()
            removeUIInterruptionMonitor(monitor)
        }

        // Check if the 2s test notification banner appeared on SpringBoard and expand it for +10 action screenshot
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let notifBanner = springboard.otherElements.matching(NSPredicate(format: "label CONTAINS[c] 'Time to move'")).firstMatch
        if notifBanner.waitForExistence(timeout: 5) {
            notifBanner.press(forDuration: 0.9)
            sleep(1)
            saveScreenshot(name: "05-notification-plus10")
            // Dismiss expanded notification
            let appWindow = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92))
            appWindow.tap()
            sleep(1)
        }

        // 1. Open Exercise Detail (Legs) -> tap Swap exercise -> screenshot Swap sheet (with Standing only toggle + 3 alternatives)
        let legsInfo = app.buttons["move_info_legs"]
        XCTAssertTrue(legsInfo.waitForExistence(timeout: 5))
        legsInfo.tap()

        let detailTitle = app.staticTexts["exercise_detail_title"]
        XCTAssertTrue(detailTitle.waitForExistence(timeout: 5))

        // Drag sheet up to large detent
        let startCoord = detailTitle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let endCoord = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        startCoord.press(forDuration: 0.05, thenDragTo: endCoord)
        sleep(1)

        let swapButton = app.buttons["swap_exercise_button"]
        XCTAssertTrue(swapButton.waitForExistence(timeout: 5), "Swap button not found")
        swapButton.tap()

        let swapTitle = app.staticTexts["swap_sheet_title"]
        XCTAssertTrue(swapTitle.waitForExistence(timeout: 5), "Swap sheet did not appear")
        sleep(2)
        saveScreenshot(name: "01-swap-sheet")

        // Pick the first alternative so we verify optimistic swap + earlier reps note on Detail sheet
        let firstAlt = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'swap_option_'")).firstMatch
        if firstAlt.waitForExistence(timeout: 5) {
            firstAlt.tap()
            sleep(1)
        }

        // Close detail sheet
        let closeDetail = app.buttons["Close exercise details"]
        if closeDetail.waitForExistence(timeout: 3) {
            closeDetail.tap()
        } else {
            app.swipeDown()
        }

        // 2. History tab -> month calendar + streaks
        let historyTab = app.buttons["tab_history"]
        XCTAssertTrue(historyTab.waitForExistence(timeout: 5))
        historyTab.tap()
        XCTAssertTrue(app.staticTexts["history_title"].waitForExistence(timeout: 5))
        sleep(2)
        saveScreenshot(name: "02-history-month")

        // 3. Open Day Detail for today (with chunks + stepper + swipe-to-delete)
        let editToday = app.buttons["history_edit_today_button"]
        XCTAssertTrue(editToday.waitForExistence(timeout: 5))
        editToday.tap()
        XCTAssertTrue(app.staticTexts["day_detail_title"].waitForExistence(timeout: 5))
        sleep(1)
        saveScreenshot(name: "03-day-detail-today")

        // Close Day Detail
        let closeDayDetail = app.buttons["Close day detail"]
        if closeDayDetail.waitForExistence(timeout: 3) {
            closeDayDetail.tap()
        } else {
            app.swipeDown()
        }

        // 4. Profile tab -> work hours, nudges, sessions, About
        let profileTab = app.buttons["tab_profile"]
        XCTAssertTrue(profileTab.waitForExistence(timeout: 5))
        profileTab.tap()
        XCTAssertTrue(app.staticTexts["profile_title"].waitForExistence(timeout: 5))
        sleep(2)
        saveScreenshot(name: "04-profile")
    }

    @MainActor
    func testM2cDarkHistoryAndOfflineHeader() throws {
        let app = XCUIApplication()
        app.launch()

        signInIfNeeded(app)

        let todayTitle = app.staticTexts["today_title"]
        XCTAssertTrue(todayTitle.waitForExistence(timeout: 45))
        sleep(1)

        if app.buttons["Not now"].waitForExistence(timeout: 2) {
            app.buttons["Not now"].tap()
        }

        // Screenshot Today (or History) in dark mode
        let historyTab = app.buttons["tab_history"]
        XCTAssertTrue(historyTab.waitForExistence(timeout: 5))
        historyTab.tap()
        XCTAssertTrue(app.staticTexts["history_title"].waitForExistence(timeout: 5))
        sleep(2)
        saveScreenshot(name: "06-history-dark")
    }

    @MainActor
    func testOfflineThreeChunksLogging() throws {
        let app = XCUIApplication()
        app.launch()

        signInIfNeeded(app)
        let todayTitle = app.staticTexts["today_title"]
        XCTAssertTrue(todayTitle.waitForExistence(timeout: 45))

        if app.buttons["Not now"].waitForExistence(timeout: 2) {
            app.buttons["Not now"].tap()
        }

        // Log +25 legs
        app.buttons["block_legs"].tap()
        app.buttons["quick_add_25"].tap()

        // Log +25 core
        app.buttons["block_core"].tap()
        app.buttons["quick_add_25"].tap()

        // Log custom 13 upper
        app.buttons["block_upper"].tap()
        app.buttons["custom_rep_button"].tap()
        let field = app.textFields["custom_rep_field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("13")
        app.buttons["custom_rep_submit_button"].tap()

        sleep(2)
        saveScreenshot(name: "07-offline-header")
    }

    @MainActor
    func testNotificationBannerPlus10() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--schedule-test-nudge"]
        app.launch()

        // Ensure fresh sign-in so the post-sign-in notification explainer card appears
        if !app.textFields["email_field"].waitForExistence(timeout: 3) {
            let profileTab = app.buttons["tab_profile"]
            if profileTab.waitForExistence(timeout: 5) {
                profileTab.tap()
                let signOutBtn = app.buttons["sign_out_button"]
                if signOutBtn.waitForExistence(timeout: 5) {
                    app.swipeUp()
                    app.swipeUp()
                    signOutBtn.tap()
                }
            }
        }

        signInIfNeeded(app)

        let todayTitle = app.staticTexts["today_title"]
        XCTAssertTrue(todayTitle.waitForExistence(timeout: 45))

        let enableReminders = app.buttons["Enable reminders"]
        if enableReminders.waitForExistence(timeout: 5) {
            let monitor = addUIInterruptionMonitor(withDescription: "Notifications permission") { alert in
                let allow = alert.buttons["Allow"]
                if allow.exists {
                    allow.tap()
                    return true
                }
                return false
            }
            enableReminders.tap()
            sleep(1)
            app.tap()
            removeUIInterruptionMonitor(monitor)
        }

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let notifBanner = springboard.otherElements.matching(NSPredicate(format: "label CONTAINS[c] 'Time to move'")).firstMatch
        if notifBanner.waitForExistence(timeout: 6) {
            notifBanner.swipeDown()
            sleep(1)
            saveScreenshot(name: "05-notification-plus10")
        }
    }

    @MainActor
    func testForegroundSyncAfterRestart() throws {
        let app = XCUIApplication()
        app.launch()
        let todayTitle = app.staticTexts["today_title"]
        XCTAssertTrue(todayTitle.waitForExistence(timeout: 30))
        sleep(4)
        saveScreenshot(name: "08-synced-after-reconnect")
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
