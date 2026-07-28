import XCTest

final class ProductionLaunchUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testLaunchIgnoresLegacyFixtureEnvironment() {
        let app = XCUIApplication()
        app.launchEnvironment["PXE_STUDIO_DEMO_MODE"] = "1"
        app.launchEnvironment["PXE_STUDIO_SERVICE_MODE"] = "local"
        app.launch()

        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Local preview · no network changes"].exists)
        XCTAssertFalse(app.staticTexts["ASUS Zephyrus"].exists)
        XCTAssertFalse(app.staticTexts["ThinkPad T14"].exists)
    }
}
