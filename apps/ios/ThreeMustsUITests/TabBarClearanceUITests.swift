import XCTest

final class TabBarClearanceUITests: XCTestCase {
    /// The Stretch/Meditate Start buttons must stay tappable above the floating tab bar.
    @MainActor
    func testTodayBottomClearsTabBar() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["today_title"].waitForExistence(timeout: 45))
        for _ in 0..<4 { app.swipeUp() }
        sleep(1)
        let tabBar = app.buttons["tab_today"].frame
        let cards = ["stretch_card", "meditate_card"].map { app.descendants(matching: .any)[$0].firstMatch }
        let shot = XCUIScreen.main.screenshot()
        let a = XCTAttachment(screenshot: shot); a.lifetime = .keepAlways; add(a)
        try? shot.pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/3musts-shots/fix-tabbar.png"))
        for card in cards {
            XCTAssertTrue(card.exists)
            print("CARD \(card.identifier) maxY=\(card.frame.maxY) tabBarMinY=\(tabBar.minY)")
            XCTAssertLessThanOrEqual(card.frame.maxY, tabBar.minY, "\(card.identifier) is hidden behind the tab bar")
        }
    }
}
