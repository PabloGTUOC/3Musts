import XCTest

final class M6WalkthroughUITests: XCTestCase {
    @MainActor
    func testM6InvitesFriendsAndJoinFlow() throws {
        let app = XCUIApplication()
        app.launch()

        // Sign in as dev@3musts.local if currently signed out
        let emailField = app.textFields["email_field"]
        if emailField.waitForExistence(timeout: 4) {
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

        // 1. Go to Profile -> Friends card (admin)
        let profileTab = app.buttons["tab_profile"]
        XCTAssertTrue(profileTab.waitForExistence(timeout: 5))
        profileTab.tap()
        XCTAssertTrue(app.staticTexts["profile_title"].waitForExistence(timeout: 5))

        let friendEmailField = app.textFields["friend_email_field"]
        for _ in 0..<4 where !friendEmailField.exists || !friendEmailField.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(friendEmailField.waitForExistence(timeout: 5))

        let ts = Int(Date().timeIntervalSince1970)
        let firstEmail = "pending-\(ts)@example.com"
        let secondEmail = "friend-\(ts)@example.com"

        friendEmailField.tap()
        friendEmailField.typeText(firstEmail)
        app.buttons["create_invite_button"].tap()
        XCTAssertTrue(app.staticTexts[firstEmail].waitForExistence(timeout: 10))

        friendEmailField.tap()
        friendEmailField.typeText(secondEmail)
        app.buttons["create_invite_button"].tap()
        XCTAssertTrue(app.staticTexts[secondEmail].waitForExistence(timeout: 10))

        let shareLatestBtn = app.buttons["share_latest_invite_button"]
        XCTAssertTrue(shareLatestBtn.waitForExistence(timeout: 5))
        sleep(1)
        saveScreenshot(name: "01-profile-friends")

        // 2. Open Share sheet
        shareLatestBtn.tap()
        let copyAction = app.buttons["Copy"].firstMatch
        let closeShareBtn = app.buttons["Close"].firstMatch
        _ = copyAction.waitForExistence(timeout: 5) || closeShareBtn.waitForExistence(timeout: 2)
        sleep(1)
        saveScreenshot(name: "02-share-sheet")

        // Dismiss Share sheet
        if closeShareBtn.exists {
            closeShareBtn.tap()
        } else {
            app.swipeDown()
        }
        sleep(1)

        // 3. Copy invite link
        let copyLatestBtn = app.buttons["copy_latest_invite_button"]
        XCTAssertTrue(copyLatestBtn.waitForExistence(timeout: 5))
        copyLatestBtn.tap()
        sleep(1)

        // 4. Sign out
        let signOutBtn = app.buttons["sign_out_button"]
        for _ in 0..<4 where !signOutBtn.exists || !signOutBtn.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(signOutBtn.waitForExistence(timeout: 5))
        signOutBtn.tap()

        // 5. Open Join sheet (empty)
        let haveInviteBtn = app.buttons["have_invite_button"]
        XCTAssertTrue(haveInviteBtn.waitForExistence(timeout: 8))
        haveInviteBtn.tap()

        let inviteCodeField = app.textFields["invite_code_field"]
        XCTAssertTrue(inviteCodeField.waitForExistence(timeout: 5))
        sleep(1)
        saveScreenshot(name: "03-join-sheet-empty")

        // 6. Invalid code -> inline clay error
        inviteCodeField.tap()
        inviteCodeField.typeText("INVALIDCODE999")
        let lookupError = app.staticTexts["invite_lookup_error"]
        XCTAssertTrue(lookupError.waitForExistence(timeout: 8))
        sleep(1)
        saveScreenshot(name: "04-join-sheet-error")

        // 7. Clear & Paste copied invite link -> email prefilled -> fill name & password
        inviteCodeField.tap()
        if let currentVal = inviteCodeField.value as? String, !currentVal.isEmpty {
            let deleteString = String(repeating: XCUIKeyboardKey.delete.rawValue, count: currentVal.count)
            inviteCodeField.typeText(deleteString)
        }
        app.buttons["invite_paste_button"].tap()

        let emailReadonly = app.otherElements["join_email_readonly"]
        let emailStatic = app.staticTexts[secondEmail]
        XCTAssertTrue(emailStatic.waitForExistence(timeout: 10) || emailReadonly.waitForExistence(timeout: 2))

        let nameField = app.textFields["join_name_field"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap()
        nameField.typeText("M6 Friend")

        app.buttons["toggle_password_visibility"].tap()
        let pwField = app.textFields["join_password_field"]
        XCTAssertTrue(pwField.waitForExistence(timeout: 5))
        pwField.tap()
        pwField.typeText("friendpassword123")
        sleep(1)
        saveScreenshot(name: "05-join-sheet-filled")

        // 8. Create account -> Today -> log reps
        let createBtn = app.buttons["create_account_button"]
        XCTAssertTrue(createBtn.isEnabled)
        createBtn.tap()
        XCTAssertTrue(todayTitle.waitForExistence(timeout: 30))

        if app.buttons["Not now"].waitForExistence(timeout: 2) {
            app.buttons["Not now"].tap()
        }

        let plus25 = app.buttons["+25"].firstMatch
        if plus25.waitForExistence(timeout: 5) {
            plus25.tap()
            sleep(2)
        }

        // 9. Verify member does NOT see Friends card, then sign out
        profileTab.tap()
        XCTAssertTrue(app.staticTexts["profile_title"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields["friend_email_field"].exists)
    }

    @MainActor
    func testSignInAsDevUser() throws {
        let app = XCUIApplication()
        app.launch()

        // If signed in as another user, sign out first
        let profileTab = app.buttons["tab_profile"]
        if profileTab.waitForExistence(timeout: 4) {
            profileTab.tap()
            if app.staticTexts["dev@3musts.local"].exists {
                return
            }
            let signOutBtn = app.buttons["sign_out_button"]
            for _ in 0..<6 where !signOutBtn.exists || !signOutBtn.isHittable {
                app.swipeUp()
            }
            if signOutBtn.waitForExistence(timeout: 4) {
                signOutBtn.tap()
            }
        }

        let emailField = app.textFields["email_field"]
        XCTAssertTrue(emailField.waitForExistence(timeout: 8))
        emailField.tap()
        emailField.typeText("dev@3musts.local")
        let passwordField = app.secureTextFields["password_field"]
        passwordField.tap()
        passwordField.typeText("devpassword123")
        app.buttons["sign_in_button"].tap()

        XCTAssertTrue(app.staticTexts["today_title"].waitForExistence(timeout: 30))
        if app.buttons["Not now"].waitForExistence(timeout: 2) {
            app.buttons["Not now"].tap()
        }
    }

    @MainActor
    func testCustomSchemeDeepLinksAndLeaveSignedInAsDev() throws {
        let app = XCUIApplication()
        app.launch()

        // If the system "Open in 3Musts?" alert was left up, dismiss it via SpringBoard or handle open
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let openPromptBtn = springboard.buttons["Open"].firstMatch
        if openPromptBtn.waitForExistence(timeout: 2) {
            openPromptBtn.tap()
            let okBtn = app.buttons["OK"].firstMatch
            XCTAssertTrue(okBtn.waitForExistence(timeout: 5))
            saveScreenshot(name: "08-already-signed-in-alert")
            okBtn.tap()
        }

        // Sign out current user if signed in
        let profileTab = app.buttons["tab_profile"]
        if profileTab.waitForExistence(timeout: 5) {
            profileTab.tap()
            let signOutBtn = app.buttons["sign_out_button"]
            for _ in 0..<6 where !signOutBtn.exists || !signOutBtn.isHittable {
                app.swipeUp()
            }
            if signOutBtn.waitForExistence(timeout: 4) {
                signOutBtn.tap()
            }
        }

        XCTAssertTrue(app.buttons["have_invite_button"].waitForExistence(timeout: 8))

        // Open custom scheme URL while signed out -> opens Join sheet prefilled
        app.open(URL(string: "threemusts://invite/VZI5ZKBBTT2MGRF5IP32MMYU5M")!)
        if openPromptBtn.waitForExistence(timeout: 3) {
            openPromptBtn.tap()
        }
        XCTAssertTrue(app.staticTexts["pending-1798227759@example.com"].waitForExistence(timeout: 10))
        saveScreenshot(name: "09-deeplink-join-prefilled")

        app.buttons["join_close_button"].tap()

        // Sign back in as dev@3musts.local and leave signed in
        let emailField = app.textFields["email_field"]
        XCTAssertTrue(emailField.waitForExistence(timeout: 5))
        emailField.tap()
        emailField.typeText("dev@3musts.local")
        let passwordField = app.secureTextFields["password_field"]
        passwordField.tap()
        passwordField.typeText("devpassword123")
        app.buttons["sign_in_button"].tap()

        XCTAssertTrue(app.staticTexts["today_title"].waitForExistence(timeout: 30))
        if app.buttons["Not now"].waitForExistence(timeout: 2) {
            app.buttons["Not now"].tap()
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
