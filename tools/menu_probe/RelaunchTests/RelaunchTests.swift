import XCTest
final class RelaunchTests: XCTestCase {
    func run(_ method: String) {
        let app = XCUIApplication()
        app.launchEnvironment["PROBE_RELAUNCH"] = method
        app.launchEnvironment["PROBE_RESET"] = "1"
        app.launch()
        XCTAssertTrue(app.staticTexts["launch 1"].waitForExistence(timeout: 5))
        sleep(9)
        let back = app.state == .runningForeground && app.staticTexts["launch 2"].exists
        print("PROBE \(method): state=\(app.state.rawValue) relaunched=\(back)")
    }
    func test1_a800() { run("suspend_nowait_800") }
    func test2_b800() { run("suspend_nowait_800") }
    func test3_c800() { run("suspend_nowait_800") }
    func test4_d300() { run("suspend_nowait_300") }
    func test5_e300() { run("suspend_nowait_300") }
    func test6_f100() { run("suspend_nowait_100") }
}
