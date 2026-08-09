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
    func testEveryOnboardingStepKeepsOneScrollableViewportAndFixedFooter() throws {
        let app = productionApplication(hasCompletedOnboarding: false, onboardingStep: 8)
        app.launch()

        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))

        for step in stride(from: 8, through: 0, by: -1) {
            let stepContainer = element("onboarding.step.\(step)", in: app)
            XCTAssertTrue(stepContainer.waitForExistence(timeout: 5))
            let progress = element("onboarding.progress", in: app)
            let content = element("onboarding.content", in: app)
            let footer = element("onboarding.footer", in: app)

            XCTAssertTrue(progress.exists)
            XCTAssertTrue(content.exists)
            XCTAssertTrue(footer.exists)
            XCTAssertEqual(stepContainer.descendants(matching: .scrollView).count, 1)
            XCTAssertLessThanOrEqual(progress.frame.maxY, content.frame.minY + 2)
            XCTAssertLessThanOrEqual(content.frame.maxY, footer.frame.minY + 2)

            if step == 4 {
                XCTAssertTrue(element("onboarding.addSourceFolder", in: app).exists)
                XCTAssertTrue(element("onboarding.librarySources.optionality", in: app).exists)
                let footerFrame = footer.frame
                stepContainer.descendants(matching: .scrollView).firstMatch.swipeUp()
                XCTAssertLessThanOrEqual(abs(footer.frame.minY - footerFrame.minY), 2)
            }

            try app.performAccessibilityAudit(for: .all)

            if step > 0 {
                let back = element("onboarding.back", in: app)
                XCTAssertTrue(back.isHittable)
                back.click()
            }
        }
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
    func testDirectOverviewDevicesTransitionRemainsStable() {
        let app = productionApplication()
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
        app.launch()

        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        XCTAssertGreaterThanOrEqual(window.frame.width, 900)
        XCTAssertGreaterThanOrEqual(window.frame.height, 620)
        let overview = element("sidebar.overview", in: app)
        let devices = element("sidebar.devices", in: app)
        XCTAssertTrue(overview.waitForExistence(timeout: 5))
        XCTAssertTrue(devices.waitForExistence(timeout: 5))

        for iteration in 0..<50 {
            let expectsDevices = iteration.isMultiple(of: 2)
            (expectsDevices ? devices : overview).click()
            XCTAssertTrue(
                element(expectsDevices ? "screen.devices" : "screen.overview", in: app)
                    .waitForExistence(timeout: 2),
                "Destination failed to settle at transition \(iteration + 1)"
            )
            if expectsDevices {
                XCTAssertTrue(
                    element("devices.emptyState", in: app).exists,
                    "Transition \(iteration + 1) did not exercise the empty Devices branch"
                )
            }
            XCTAssertEqual(
                app.state,
                .runningForeground,
                "PXE Studio terminated at transition \(iteration + 1)"
            )
        }
    }

    @MainActor
    func testDownloadsSettingsReusesTheExistingMainWindow() {
        let app = productionApplication()
        app.launch()

        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        let initialWindowCount = app.windows.count
        let settings = element("sidebar.settings", in: app)
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.click()

        let downloadsSection = element("settings.section.Downloads", in: app)
        XCTAssertTrue(downloadsSection.waitForExistence(timeout: 5))
        let settingsWindowCount = app.windows.count
        XCTAssertEqual(settingsWindowCount, initialWindowCount + 1)
        downloadsSection.click()

        let openDownloads = element("settings.openDownloads", in: app)
        XCTAssertTrue(openDownloads.waitForExistence(timeout: 5))
        openDownloads.click()
        XCTAssertTrue(element("screen.downloads", in: app).waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(
            app.windows.count,
            settingsWindowCount,
            "Opening Downloads from Settings must not create a duplicate main window"
        )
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
        let inspectorButton = element("toolbar.inspector", in: app)
        XCTAssertTrue(inspectorButton.waitForExistence(timeout: 5))
        XCTAssertFalse(inspectorButton.isEnabled)
        XCTAssertFalse(element("workspace.inspector", in: app).exists)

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
            XCTAssertFalse(element("workspace.inspector", in: app).exists)
            XCTAssertEqual(
                app.buttons.matching(
                    NSPredicate(format: "label MATCHES[c] %@", "(Start|Stop)( PXE)? (server|Server)")
                ).count,
                1,
                "The main workspace must expose one server control on \(destination)"
            )
            try app.performAccessibilityAudit(for: .all)

            let attachment = XCTAttachment(screenshot: window.screenshot())
            attachment.name = "minimum-window-\(destination)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    @MainActor
    func testImageLibraryISOFoldersSheetAtMinimumWindow() throws {
        let app = productionApplication()
        app.launch()

        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        resize(window: window, to: CGSize(width: 900, height: 620))

        element("sidebar.images", in: app).click()
        XCTAssertTrue(element("screen.images", in: app).waitForExistence(timeout: 5))
        let manageSources = element("images.manageSources", in: app)
        XCTAssertTrue(manageSources.waitForExistence(timeout: 5))
        XCTAssertTrue(manageSources.isHittable)
        manageSources.click()

        let scroller = element("images.isoFolders.scroller", in: app)
        XCTAssertTrue(scroller.waitForExistence(timeout: 5))
        XCTAssertEqual(app.scrollViews.matching(identifier: "images.isoFolders.scroller").count, 1)
        XCTAssertTrue(element("images.isoFolders.addFolder", in: app).exists)
        let close = element("images.isoFolders.close", in: app)
        XCTAssertTrue(close.isHittable)
        try app.performAccessibilityAudit(for: .all)
        close.click()
        XCTAssertFalse(scroller.waitForExistence(timeout: 2))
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
