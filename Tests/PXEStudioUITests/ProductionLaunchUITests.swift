import XCTest

final class ProductionLaunchUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLaunchIgnoresLegacyFixtureEnvironment() {
        let app = productionApplication()
        app.launchEnvironment["PXE_STUDIO_DEMO_MODE"] = "1"
        app.launchEnvironment["PXE_STUDIO_SERVICE_MODE"] = "local"
        app.launch()

        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Local preview · no network changes"].exists)
        XCTAssertFalse(app.staticTexts["ASUS Zephyrus"].exists)
        XCTAssertFalse(app.staticTexts["ThinkPad T14"].exists)
    }

    @MainActor
    func testOnboardingAccessibility() throws {
        let app = productionApplication(hasCompletedOnboarding: false)
        app.launch()

        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Continue"].waitForExistence(timeout: 5))
        try app.performAccessibilityAudit(for: .all)
    }

    @MainActor
    func testOnboardingPostponeResumesAtLastStep() {
        let app = productionApplication(hasCompletedOnboarding: false, onboardingStep: 0)
        app.launch()

        XCTAssertTrue(element("onboarding.step.0", in: app).waitForExistence(timeout: 10))
        app.buttons["Continue"].click()
        XCTAssertTrue(element("onboarding.step.1", in: app).waitForExistence(timeout: 5))
        element("onboarding.postpone", in: app).click()
        XCTAssertFalse(element("onboarding.step.1", in: app).waitForExistence(timeout: 2))
        app.terminate()

        let relaunched = productionApplication(
            hasCompletedOnboarding: false,
            onboardingStep: nil
        )
        relaunched.launch()
        XCTAssertTrue(element("onboarding.step.1", in: relaunched).waitForExistence(timeout: 10))
    }

    @MainActor
    func testCoreControlRoomAccessibility() throws {
        let app = productionApplication()
        app.launch()

        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))

        let destinations = [
            ("overview", "screen.overview"),
            ("images", "screen.images"),
            ("downloads", "screen.downloads"),
            ("profiles", "screen.profiles"),
            ("devices", "screen.devices"),
            ("network", "screen.network"),
            ("activity", "screen.activity"),
            ("diagnostics", "screen.diagnostics"),
        ]

        for (destination, screen) in destinations {
            let row = element("sidebar.\(destination)", in: app)
            XCTAssertTrue(row.waitForExistence(timeout: 5), "Missing sidebar destination \(destination)")
            row.click()
            XCTAssertTrue(
                element(screen, in: app).waitForExistence(timeout: 5),
                "Missing screen marker \(screen)"
            )
            try app.performAccessibilityAudit(for: .all)
        }

        let operations = element("toolbar.operations", in: app)
        XCTAssertTrue(operations.waitForExistence(timeout: 5))
        operations.click()
        XCTAssertTrue(app.staticTexts["Operations"].waitForExistence(timeout: 5))
        try app.performAccessibilityAudit(for: .all)
    }

    @MainActor
    func testMinimumWindowLayoutAcrossDestinations() throws {
        let app = productionApplication()
        app.launch()

        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        resize(window: window, to: CGSize(width: 900, height: 620))
        XCTAssertLessThanOrEqual(abs(window.frame.width - 900), 24)
        XCTAssertLessThanOrEqual(abs(window.frame.height - 620), 24)
        XCTAssertEqual(app.tabGroups.count, 0, "The main window must not expose a native tab strip")

        let destinations = [
            ("overview", "screen.overview"),
            ("images", "screen.images"),
            ("downloads", "screen.downloads"),
            ("profiles", "screen.profiles"),
            ("devices", "screen.devices"),
            ("network", "screen.network"),
            ("activity", "screen.activity"),
            ("diagnostics", "screen.diagnostics"),
        ]

        for (destination, screen) in destinations {
            let row = element("sidebar.\(destination)", in: app)
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            row.click()
            XCTAssertTrue(element(screen, in: app).waitForExistence(timeout: 5))
            XCTAssertEqual(
                app.buttons.matching(
                    NSPredicate(format: "label MATCHES[c] %@", "(Start|Stop)( PXE)? (server|Server)")
                ).count,
                1,
                "The main workspace must expose one server control on \(destination)"
            )
            try app.performAccessibilityAudit(for: .all)

            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "minimum-window-\(destination)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    @MainActor
    private func productionApplication(
        hasCompletedOnboarding: Bool = true,
        onboardingStep: Int? = 0
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-PXEStudio.hasCompletedOnboarding",
            hasCompletedOnboarding ? "YES" : "NO",
        ]
        if let onboardingStep {
            app.launchArguments += [
                "-PXEStudio.onboardingStep",
                String(onboardingStep),
            ]
        }
        return app
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func resize(window: XCUIElement, to size: CGSize) {
        let initial = window.frame
        if initial.width > size.width + 8 {
            let horizontalTarget = max(0.1, min(0.99, size.width / initial.width))
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.998, dy: 0.5))
                .press(
                    forDuration: 0.1,
                    thenDragTo: window.coordinate(
                        withNormalizedOffset: CGVector(dx: horizontalTarget, dy: 0.5)
                    )
                )
        }

        let afterWidth = window.frame
        if afterWidth.height > size.height + 8 {
            let verticalTarget = max(0.1, min(0.99, size.height / afterWidth.height))
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.998))
                .press(
                    forDuration: 0.1,
                    thenDragTo: window.coordinate(
                        withNormalizedOffset: CGVector(dx: 0.5, dy: verticalTarget)
                    )
                )
        }
    }
}
