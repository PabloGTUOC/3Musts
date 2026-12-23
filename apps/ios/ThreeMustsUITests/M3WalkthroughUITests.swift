import XCTest

final class M3WalkthroughUITests: XCTestCase {
    @MainActor
    func testM3HistoryAddendumProfileAndWidgets() throws {
        let app = XCUIApplication()
        app.launch()

        let emailField = app.textFields["email_field"]
        if emailField.waitForExistence(timeout: 3) {
            emailField.tap()
            emailField.typeText("dev@3musts.local")
            let passwordField = app.secureTextFields["password_field"]
            passwordField.tap()
            passwordField.typeText("devpassword123")
            app.buttons["sign_in_button"].tap()
        }

        let todayTitle = app.staticTexts["today_title"]
        XCTAssertTrue(todayTitle.waitForExistence(timeout: 30))

        // Dismiss notification prompt if present
        if app.buttons["Not now"].waitForExistence(timeout: 2) {
            app.buttons["Not now"].tap()
        }

        // 1. History Addendum verification
        let historyTab = app.buttons["tab_history"]
        XCTAssertTrue(historyTab.waitForExistence(timeout: 5))
        historyTab.tap()
        XCTAssertTrue(app.staticTexts["history_title"].waitForExistence(timeout: 5))
        sleep(2)
        saveScreenshot(name: "07-history-addendum")

        // 2. Profile (Apple Health toggle + Apple Watch session)
        let profileTab = app.buttons["tab_profile"]
        XCTAssertTrue(profileTab.waitForExistence(timeout: 5))
        profileTab.tap()
        XCTAssertTrue(app.staticTexts["profile_title"].waitForExistence(timeout: 5))
        sleep(2)
        app.swipeUp()
        sleep(1)
        saveScreenshot(name: "08-profile-health-watch")

        // 3. Home Screen Widgets (Small + Medium) via SpringBoard
        XCUIDevice.shared.press(.home)
        sleep(1)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

        // Swipe to an empty or primary Home Screen page and enter edit mode
        let emptyArea = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.82))
        emptyArea.press(forDuration: 1.5)
        sleep(1)

        // Tap Edit -> Add Widget (iOS 18+) or "+" button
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

        // Search for 3Musts in widget gallery
        let searchField = springboard.searchFields.firstMatch
        if searchField.waitForExistence(timeout: 5) {
            searchField.tap()
            searchField.typeText("3Musts")
            sleep(1)

            let widgetRow = springboard.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] '3Musts'")).firstMatch
            if widgetRow.waitForExistence(timeout: 4) {
                widgetRow.tap()
                sleep(1)

                // Add Small widget
                let addBtn = springboard.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Add Widget'")).firstMatch
                if addBtn.waitForExistence(timeout: 4) {
                    addBtn.tap()
                    sleep(1)
                }
            }
        }

        // Also add Medium widget
        let edit2 = springboard.buttons["Edit"].firstMatch
        if edit2.waitForExistence(timeout: 3) {
            edit2.tap()
            sleep(1)
            let addWidgetItem2 = springboard.buttons["Add Widget"].firstMatch
            if addWidgetItem2.waitForExistence(timeout: 3) {
                addWidgetItem2.tap()
            }
        } else if plusButton.waitForExistence(timeout: 3) {
            plusButton.tap()
        }

        let searchField2 = springboard.searchFields.firstMatch
        if searchField2.waitForExistence(timeout: 5) {
            searchField2.tap()
            searchField2.typeText("3Musts")
            sleep(1)
            let widgetRow = springboard.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] '3Musts'")).firstMatch
            if widgetRow.waitForExistence(timeout: 4) {
                widgetRow.tap()
                sleep(1)
                // Swipe left in the widget size carousel to reach Medium widget
                let galleryCenter = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.45))
                let galleryLeft = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.45))
                galleryCenter.press(forDuration: 0.05, thenDragTo: galleryLeft)
                sleep(1)
                let addBtn2 = springboard.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Add Widget'")).firstMatch
                if addBtn2.waitForExistence(timeout: 4) {
                    addBtn2.tap()
                    sleep(1)
                }
            }
        }

        let doneBtn = springboard.buttons["Done"].firstMatch
        if doneBtn.waitForExistence(timeout: 3) {
            doneBtn.tap()
            sleep(2)
        }
        saveScreenshot(name: "05-iphone-widgets")
    }

    @MainActor
    private func saveScreenshot(name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
