import XCTest
final class MenuTests: XCTestCase {
    func launch(hook: Bool, suspender: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        if hook { app.launchEnvironment["PROBE_HOOK"] = "1" }
        if suspender { app.launchEnvironment["PROBE_SUSPENDER"] = "1" }
        app.launch()
        sleep(2)
        return app
    }
    func left(_ app: XCUIApplication) -> Bool {
        app.wait(for: .runningBackgroundSuspended, timeout: 6) || app.state == .runningBackground
    }
    func testControlMenuExits() {
        let app = launch(hook: false)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(left(app), "对照组：不拦截时按返回退到桌面")
    }
    func testFirstMenuHintsSecondReturns() {
        let app = launch(hook: true)
        XCUIRemote.shared.press(.menu)
        sleep(1)
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertTrue(app.staticTexts["hint"].exists, "第一次只提示")
        XCTAssertFalse(app.staticTexts["returned"].exists)
        XCUIRemote.shared.press(.menu)
        sleep(1)
        XCTAssertTrue(app.staticTexts["returned"].exists, "2 秒内第二次：回容器")
    }
    func testSlowSecondMenuOnlyHintsAgain() {
        let app = launch(hook: true)
        XCUIRemote.shared.press(.menu)
        sleep(3)
        XCUIRemote.shared.press(.menu)
        sleep(1)
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertFalse(app.staticTexts["returned"].exists, "隔太久不算二次确认")
    }
    func testHomeButtonStillGoesHome() {
        let app = launch(hook: true)
        XCUIRemote.shared.press(.home)
        XCTAssertTrue(left(app), "拦了 suspend 以后，电视键还是要能回桌面")
    }
}
final class SuspenderTests: XCTestCase {
    func testSuspenderControlExits() {
        let app = XCUIApplication(); app.launchEnvironment["PROBE_SUSPENDER"] = "1"; app.launch(); sleep(2)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.wait(for: .runningBackgroundSuspended, timeout: 6) || app.state == .runningBackground, "对照组：应用自己调 suspend 会退到桌面")
    }
    func testSuspenderHooked() {
        let app = XCUIApplication(); app.launchEnvironment["PROBE_SUSPENDER"] = "1"; app.launchEnvironment["PROBE_HOOK"] = "1"; app.launch(); sleep(2)
        XCUIRemote.shared.press(.menu)
        sleep(2)
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertTrue(app.staticTexts["returned"].exists, "应用自己调 suspend：直接回容器")
    }
}
