import XCTest

final class LaunchTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testAppLaunchesAndScreenshot() throws {
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30),
                      "لم يقلع التطبيق في المحاكي")
        // مهلة رسم الواجهة الأولى قبل الصورة.
        Thread.sleep(forTimeInterval: 4)
        XCTAssertEqual(app.state, .runningForeground,
                       "أقلع التطبيق ثم خرج أو انهار")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "AlBayan-launch-iPad"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
