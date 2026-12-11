import XCTest
final class NavTests: XCTestCase {
    func focused(_ app: XCUIApplication) -> String {
        app.descendants(matching: .any).element(matching: NSPredicate(format: "hasFocus == true")).identifier
    }
    func testFocusAndNav() {
        let app = XCUIApplication(); app.launch()
        let r = XCUIRemote.shared
        XCTAssertTrue(app.buttons["app0"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tab0"].exists, "一开始不显示导航栏")
        r.press(.right); sleep(1); XCTAssertEqual(focused(app), "app1")
        r.press(.down); sleep(1); print("PROBE down-from-app1 ->", focused(app)); XCTAssertEqual(focused(app), "app5")
        r.press(.menu); sleep(1); print("PROBE after back ->", focused(app), "nav", app.buttons["tab0"].exists)
        XCTAssertTrue(app.buttons["tab0"].exists); XCTAssertEqual(app.state, .runningForeground)
        r.press(.right); sleep(1); XCTAssertTrue(app.staticTexts["settingsPage"].exists, "焦点到「设置」就切页")
        r.press(.left); sleep(1)
        r.press(.down); sleep(1); print("PROBE down from nav ->", focused(app), "nav", app.buttons["tab0"].exists)
        XCTAssertFalse(app.buttons["tab0"].exists, "回到内容后收起导航栏")
        for k in 1...3 { r.press(.menu); sleep(4); print("PROBE back#\(k) state", app.state.rawValue); if app.state != .runningForeground { break }; print("PROBE   nav", app.buttons["tab0"].exists, "tab0f", app.buttons["tab0"].exists && app.buttons["tab0"].hasFocus, "app2f", app.buttons["app2"].hasFocus, "app0f", app.buttons["app0"].hasFocus) }
        print("PROBE back twice state", app.state.rawValue); XCTAssertEqual(app.state, .runningBackgroundSuspended); XCTAssertTrue(true)
    }
    func testDirectSuspend() {
        let app = XCUIApplication(); app.launchEnvironment["PROBE_SUSPEND"] = "1"; app.launch()
        sleep(5); print("PROBE direct suspend state", app.state.rawValue)
    }
}
