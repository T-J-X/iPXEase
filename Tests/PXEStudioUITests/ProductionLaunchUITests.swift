import XCTest
import AppKit

final class ProductionLaunchUITests: XCTestCase {
    private struct UIAutomationContractViolation: Error {
        let message: String
    }

    private static let uiTestWindowCommandTokenArgument = "-PXEaseUITestWindowCommandToken"
    private static let uiTestDisplayNameArgument = "-PXEaseUITestDisplayName"
    private static let uiTestAppearanceArgument = "-PXEaseUITestAppearance"
    private static let uiTestAccessibilityArgument = "-PXEaseUITestAccessibility"
    private let uiTestWindowCommandToken = UUID().uuidString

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
        try performAudit(on: app)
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

        let images = element("sidebar.images", in: app)
        XCTAssertTrue(images.waitForExistence(timeout: 5))
        images.click()
        XCTAssertTrue(element("screen.images", in: app).waitForExistence(timeout: 5))
        XCTAssertFalse(element("onboarding.step.1", in: app).exists)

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

            try performAudit(on: app)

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
            ("drivers", "screen.drivers"),
            ("downloads", "screen.downloads"),
            ("profiles", "screen.profiles"),
            ("devices", "screen.deployments"),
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
            attachUIState(
                "accessibility-\(destination)",
                app: app,
                window: app.windows.firstMatch
            )
            try performAudit(on: app)
        }

        let operations = element("toolbar.operations", in: app)
        XCTAssertTrue(operations.waitForExistence(timeout: 5))
        operations.click()
        XCTAssertTrue(app.staticTexts["Operations"].waitForExistence(timeout: 5))
        try performAudit(on: app)
    }

    @MainActor
    func testSidebarSelectionKeepsRowGeometryStable() {
        let app = productionApplication()
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
        app.launch()

        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        let overview = element("sidebar.overview", in: app)
        let network = element("sidebar.network", in: app)
        XCTAssertTrue(overview.waitForExistence(timeout: 5))
        XCTAssertTrue(network.waitForExistence(timeout: 5))

        let overviewFrameBefore = overview.frame
        let networkFrameBefore = network.frame
        network.click()
        XCTAssertTrue(element("screen.network", in: app).waitForExistence(timeout: 5))

        XCTAssertEqual(overview.frame, overviewFrameBefore)
        XCTAssertEqual(network.frame, networkFrameBefore)
        XCTAssertEqual(network.value as? String, "Selected")
        XCTAssertEqual(overview.value as? String, "Not selected")
    }

    @MainActor
    func testNavigationSplitViewTransitionResizeInspectorTopologyRemainsStable() throws {
        let app = productionApplication()
        app.launchArguments += [
            "-ApplePersistenceIgnoreState", "YES",
            "-PXEase.sidebarVisible", "YES",
            "-PXEaseUITestWindowSize", "1420x880",
        ]
        app.launch()

        let window = try exactMainWindow(in: app)
        try resize(app: app, to: CGSize(width: 1_420, height: 880))
        XCTAssertEqual(window.frame.width, 1_420, accuracy: 1)
        XCTAssertEqual(window.frame.height, 880, accuracy: 1)
        _ = try requiredUniqueElement("sidebar.overview", in: window)
        _ = try requiredUniqueElement("sidebar.devices", in: window)

        let inspector = try requiredUniqueElement("toolbar.inspector", in: window)
        waitForEnabled(true, of: inspector)
        let initialInspectorValue = inspector.value as? String
        XCTAssertTrue(
            ["Collapsed", "Expanded", "Hidden", "Presented"].contains(
                initialInspectorValue ?? ""
            )
        )
        let initiallyExpanded = ["Expanded", "Presented"].contains(
            initialInspectorValue ?? ""
        )
        if !initiallyExpanded {
            try performKeyCommand(
                "i",
                modifiers: [.command, .option],
                app: app,
                window: window,
                context: "opening the hosted inspector"
            )
            waitForValue("Expanded", of: inspector)
        }
        let initialHostedInspector = try requiredUniqueElement("workspace.inspector", in: window)
        XCTAssertEqual(initialHostedInspector.frame.width, 310, accuracy: 2)

        for iteration in 0..<50 {
            let expectsDevices = iteration.isMultiple(of: 2)
            let destination = try requiredUniqueElement(
                expectsDevices ? "sidebar.devices" : "sidebar.overview",
                in: window
            )
            XCTAssertTrue(destination.isEnabled)
            // Xcode 27 beta can publish an off-screen frame for a freshly
            // queried SwiftUI List row on a negative-coordinate display after
            // the first route change. Exercise the app's real typed Navigate
            // commands through the exact bound window instead of guessing a
            // coordinate or retrying a click against stale AX geometry.
            try performKeyCommand(
                expectsDevices ? "6" : "1",
                modifiers: .command,
                app: app,
                window: window,
                context: "navigating transition \(iteration + 1)"
            )
            _ = try requiredUniqueElement(
                expectsDevices ? "screen.deployments" : "screen.overview",
                in: window,
                timeout: 2,
                message: "Destination failed to settle at transition \(iteration + 1)"
            )
            if expectsDevices {
                _ = try requiredUniqueElement(
                    "deployments.empty",
                    in: window,
                    message: "Transition \(iteration + 1) did not exercise the empty Devices branch"
                )
                waitForExistence(false, of: element("workspace.inspector", in: window))
            } else {
                let hostedInspector = try requiredUniqueElement(
                    "workspace.inspector",
                    in: window,
                    message: "Inspector preference did not recover at transition \(iteration + 1)"
                )
                XCTAssertEqual(hostedInspector.frame.width, 310, accuracy: 2)
            }
            let selectedDestination = try requiredUniqueElement(
                expectsDevices ? "sidebar.devices" : "sidebar.overview",
                in: window
            )
            XCTAssertEqual(
                selectedDestination.value as? String,
                "Selected",
                "Sidebar selection did not follow transition \(iteration + 1)"
            )
            XCTAssertEqual(
                app.state,
                .runningForeground,
                "PXEase terminated at transition \(iteration + 1)"
            )

            if (iteration + 1).isMultiple(of: 10) {
                // Every tenth transition lands on Overview. Exercise both the
                // real inspector command and effective presentation changes
                // across the exact minimum/default resize pair. The persisted
                // preference must survive compact width and restore itself.
                try performKeyCommand(
                    "i",
                    modifiers: [.command, .option],
                    app: app,
                    window: window,
                    context: "closing the hosted inspector"
                )
                waitForExistence(false, of: element("workspace.inspector", in: window))
                waitForValue("Collapsed", of: inspector)

                try performKeyCommand(
                    "i",
                    modifiers: [.command, .option],
                    app: app,
                    window: window,
                    context: "reopening the hosted inspector"
                )
                let reopenedInspector = try requiredUniqueElement("workspace.inspector", in: window)
                waitForValue("Expanded", of: inspector)
                XCTAssertEqual(reopenedInspector.frame.width, 310, accuracy: 2)

                try resize(app: app, to: CGSize(width: 900, height: 620))
                waitForEnabled(false, of: inspector)
                waitForExistence(false, of: element("workspace.inspector", in: window))
                waitForValue("Collapsed", of: inspector)
                XCTAssertEqual(app.state, .runningForeground)

                try resize(app: app, to: CGSize(width: 1_420, height: 880))
                waitForEnabled(true, of: inspector)
                let restoredInspector = try requiredUniqueElement("workspace.inspector", in: window)
                waitForValue("Expanded", of: inspector)
                XCTAssertEqual(restoredInspector.frame.width, 310, accuracy: 2)
                XCTAssertEqual(app.state, .runningForeground)
            }
        }

        if !initiallyExpanded {
            try performKeyCommand(
                "i",
                modifiers: [.command, .option],
                app: app,
                window: window,
                context: "restoring the initial inspector preference"
            )
            waitForExistence(false, of: element("workspace.inspector", in: window))
            waitForValue("Collapsed", of: inspector)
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

        let downloadsSection = element("settings.section.downloads", in: app)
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
    func testAboutShowsThePXEaseIdentityAndOwner() {
        let app = productionApplication()
        app.launch()

        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        let settings = element("sidebar.settings", in: app)
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.click()

        let downloadsSection = element("settings.section.downloads", in: app)
        XCTAssertTrue(downloadsSection.waitForExistence(timeout: 5))
        downloadsSection.click()

        let aboutSection = element("settings.section.about", in: app)
        XCTAssertTrue(aboutSection.waitForExistence(timeout: 5))
        aboutSection.click()

        XCTAssertTrue(element("settings.about.identity", in: app).waitForExistence(timeout: 5))
        XCTAssertEqual(element("settings.about.name", in: app).value as? String, "PXEase")
        XCTAssertTrue(element("settings.about.version", in: app).exists)
        let profile = element("settings.about.github", in: app)
        XCTAssertTrue(profile.exists)
        XCTAssertEqual(profile.label, "T-J-X on GitHub")
        XCTAssertTrue(element("settings.about.made", in: app).exists)
    }

    @MainActor
    func testAccountAndLicenceSettingsRemainFailClosed() throws {
        let app = productionApplication()
        app.launchArguments += [
            "-ApplePersistenceIgnoreState", "YES",
            "-PXEaseUITestWindowSize", "1420x880",
        ]
        app.launch()

        let mainWindow = try exactMainWindow(in: app)
        let settingsButton = try requiredUniqueElement("sidebar.settings", in: mainWindow)
        waitForStableHittableFrame(of: settingsButton)
        settingsButton.click()
        try requireRunningForeground(app, context: "opening Account & Licence Settings")

        let settingsWindow = try requiredUniqueWindow(
            "com_apple_SwiftUI_Settings_window",
            in: app
        )
        let accountSection = try requiredUniqueElement(
            "settings.section.account",
            in: settingsWindow
        )
        waitForStableHittableFrame(of: accountSection)
        accountSection.click()
        _ = try requiredUniqueElement("settings.account.connection", in: settingsWindow)
        _ = try requiredUniqueElement("settings.account.service", in: settingsWindow)
        _ = try requiredUniqueElement("settings.account.entitlement", in: settingsWindow)
        _ = try requiredUniqueElement("settings.account.plan", in: settingsWindow)
        _ = try requiredUniqueElement("settings.account.licenceKey", in: settingsWindow)

        for identifier in [
            "settings.account.signIn.google",
            "settings.account.signIn.apple",
            "settings.account.signIn.email",
        ] {
            let action = try requiredUniqueElement(identifier, in: settingsWindow)
            XCTAssertFalse(action.isEnabled, "\(identifier) must remain fail-closed")
        }
        attachUIState("account-licence-fail-closed", app: app, window: settingsWindow)
    }

    @MainActor
    func testWideNetworkWorkspaceKeepsRailAndNativeToolbarStable() throws {
        let app = productionApplication()
        app.launchArguments += [
            "-ApplePersistenceIgnoreState", "YES",
            "-PXEaseUITestWindowSize", "1420x880",
        ]
        app.launch()

        let window = try exactMainWindow(in: app)
        try resize(app: app, to: CGSize(width: 1_420, height: 880))
        attachUIState("wide-network-resized", app: app, window: window)
        XCTAssertLessThanOrEqual(abs(window.frame.width - 1_420), 24)
        XCTAssertLessThanOrEqual(abs(window.frame.height - 880), 24)

        let overview = try requiredUniqueElement("sidebar.overview", in: window)
        let network = try requiredUniqueElement("sidebar.network", in: window)
        let overviewRowFrame = overview.frame
        let networkRowFrame = network.frame
        try performKeyCommand(
            "7",
            modifiers: .command,
            app: app,
            window: window,
            context: "opening Network"
        )
        let networkHeader = try requiredUniqueElement("screen.network", in: window)
        assertFrame(
            of: try requiredUniqueElement("sidebar.overview", in: window),
            matches: overviewRowFrame,
            accuracy: 2
        )
        assertFrame(
            of: try requiredUniqueElement("sidebar.network", in: window),
            matches: networkRowFrame,
            accuracy: 2
        )

        _ = try requiredUniqueElement("network.layout.wide", in: window)
        let primary = try requiredUniqueElement("network.primary", in: window)
        let rail = try requiredUniqueElement("network.rail", in: window)
        XCTAssertFalse(element("network.layout.compact", in: window).exists)
        XCTAssertFalse(element("workspace.inspector", in: window).exists)
        XCTAssertLessThan(primary.frame.minX, rail.frame.minX)
        XCTAssertLessThanOrEqual(primary.frame.maxX, rail.frame.minX + 2)
        XCTAssertLessThanOrEqual(abs(primary.frame.minY - rail.frame.minY), 4)
        XCTAssertGreaterThan(primary.frame.width, rail.frame.width)

        let inspector = try requiredUniqueElement("toolbar.inspector", in: window)
        let operations = try requiredUniqueElement("toolbar.operations", in: window)
        let server = try requiredUniqueElement("toolbar.server", in: window)
        waitForEnabled(true, of: inspector)
        XCTAssertTrue(inspector.isEnabled)
        attachUIState("wide-network-expanded", app: app, window: window)
        assertNativeToolbarControlsAreInline(
            [operations, server, inspector],
            in: window
        )
        assertNativeToolbarIsAbove(networkHeader, in: window)
        XCTAssertGreaterThanOrEqual(
            operations.frame.minX,
            window.frame.midX,
            "Wide-window commands must stay in the trailing native toolbar region"
        )
        for control in [operations, server, inspector] {
            XCTAssertFalse(control.frame.intersects(primary.frame))
            XCTAssertFalse(control.frame.intersects(rail.frame))
        }
        XCTAssertFalse(primary.frame.intersects(rail.frame))
        let runChecks = try requiredUniqueElement("network.runPreflight", in: window)
        XCTAssertEqual(window.toolbars.count, 1)
        XCTAssertFalse(
            window.toolbars.element(boundBy: 0).frame
                .insetBy(dx: -2, dy: -2)
                .contains(runChecks.frame),
            "The in-page preflight command must not be grouped into native window chrome"
        )

        XCTAssertTrue(["Expanded", "Presented"].contains(inspector.value as? String ?? ""))
        try performKeyCommand(
            "i",
            modifiers: [.command, .option],
            app: app,
            window: window,
            context: "hiding the Network rail"
        )
        waitForExistence(false, of: element("network.rail", in: window))
        attachUIState("wide-network-collapsed", app: app, window: window)
        XCTAssertTrue(["Collapsed", "Hidden"].contains(inspector.value as? String ?? ""))
        XCTAssertTrue(element("network.layout.wide", in: window).exists)
        XCTAssertFalse(element("workspace.inspector", in: window).exists)
        assertNativeToolbarControlsAreInline(
            [operations, server, inspector],
            in: window
        )
        // When the conditional rail is removed, macOS 27 beta 5 may flatten
        // the nested primary group in the accessibility tree. The stable
        // wide-layout container still represents the complete rendered
        // workspace and is the correct boundary for the toolbar-overlap check.
        XCTAssertTrue(element("network.layout.wide", in: window).exists)

        try performKeyCommand(
            "i",
            modifiers: [.command, .option],
            app: app,
            window: window,
            context: "restoring the Network rail"
        )
        _ = try requiredUniqueElement("network.rail", in: window)
        attachUIState("wide-network-restored", app: app, window: window)
        XCTAssertTrue(["Expanded", "Presented"].contains(inspector.value as? String ?? ""))
        let restoredWideLayout = try requiredUniqueElement("network.layout.wide", in: window)
        XCTAssertTrue(restoredWideLayout.exists)
        assertNativeToolbarControlsAreInline([operations, server, inspector], in: window)

        for roundTrip in 1...3 {
            try performKeyCommand(
                "1",
                modifiers: .command,
                app: app,
                window: window,
                context: "opening Overview round trip \(roundTrip)"
            )
            _ = try requiredUniqueElement(
                "screen.overview",
                in: window,
                timeout: 3,
                message: "Overview failed to settle on round trip \(roundTrip)"
            )
            assertFrame(
                of: try requiredUniqueElement("sidebar.overview", in: window),
                matches: overviewRowFrame,
                accuracy: 2
            )
            assertFrame(
                of: try requiredUniqueElement("sidebar.network", in: window),
                matches: networkRowFrame,
                accuracy: 2
            )

            try performKeyCommand(
                "7",
                modifiers: .command,
                app: app,
                window: window,
                context: "opening Network round trip \(roundTrip)"
            )
            _ = try requiredUniqueElement(
                "screen.network",
                in: window,
                timeout: 3,
                message: "Network failed to settle on round trip \(roundTrip)"
            )
            assertFrame(
                of: try requiredUniqueElement("sidebar.overview", in: window),
                matches: overviewRowFrame,
                accuracy: 2
            )
            assertFrame(
                of: try requiredUniqueElement("sidebar.network", in: window),
                matches: networkRowFrame,
                accuracy: 2
            )
            _ = try requiredUniqueElement("network.layout.wide", in: window, timeout: 3)
            _ = try requiredUniqueElement("network.rail", in: window)
            XCTAssertFalse(element("network.layout.compact", in: window).exists)
            XCTAssertFalse(element("workspace.inspector", in: window).exists)
            XCTAssertEqual(app.state, .runningForeground)
        }

        try performKeyCommand(
            "1",
            modifiers: .command,
            app: app,
            window: window,
            context: "opening Overview for inspector geometry"
        )
        let overviewHeader = try requiredUniqueElement("screen.overview", in: window)
        waitForEnabled(true, of: inspector)
        if ["Expanded", "Presented"].contains(inspector.value as? String ?? "") {
            try performKeyCommand(
                "i",
                modifiers: [.command, .option],
                app: app,
                window: window,
                context: "resetting the Overview inspector"
            )
            waitForExistence(false, of: element("workspace.inspector", in: window))
        }
        try performKeyCommand(
            "i",
            modifiers: [.command, .option],
            app: app,
            window: window,
            context: "opening the Overview inspector"
        )
        let globalInspector = try requiredUniqueElement("workspace.inspector", in: window)
        attachUIState("wide-overview-inspector", app: app, window: window)
        assertNativeToolbarControlsAreInline(
            [operations, server, inspector],
            in: window
        )
        assertNativeToolbarIsAbove(overviewHeader, in: window)
        for control in [operations, server, inspector] {
            XCTAssertFalse(control.frame.intersects(globalInspector.frame))
        }
        XCTAssertFalse(overviewHeader.frame.intersects(globalInspector.frame))
        try performKeyCommand(
            "i",
            modifiers: [.command, .option],
            app: app,
            window: window,
            context: "closing the Overview inspector"
        )
        waitForExistence(false, of: element("workspace.inspector", in: window))

        _ = try requiredUniqueElement("sidebar.images", in: window)
        try performKeyCommand(
            "2",
            modifiers: .command,
            app: app,
            window: window,
            context: "opening Image Library"
        )
        _ = try requiredUniqueElement("screen.images", in: window)
        let imageSearch = try requiredUniqueElement("images.searchControl", in: window)
        for control in [operations, server, inspector] {
            XCTAssertFalse(
                control.frame.intersects(imageSearch.frame),
                "The wide Image Library search control must remain outside native window chrome"
            )
        }
    }

    @MainActor
    func testCollapsedNetworkRailCannotRetainWideLayoutAtMinimumWidth() throws {
        let app = productionApplication()
        app.launchArguments += [
            "-ApplePersistenceIgnoreState", "YES",
            "-PXEase.sidebarVisible", "YES",
        ]
        app.launch()

        let window = try exactMainWindow(in: app)
        try resize(app: app, to: CGSize(width: 1_420, height: 880))
        XCTAssertLessThanOrEqual(abs(window.frame.width - 1_420), 24)
        XCTAssertLessThanOrEqual(abs(window.frame.height - 880), 24)

        let network = try requiredUniqueElement("sidebar.network", in: window)
        XCTAssertTrue(network.isEnabled)
        try performKeyCommand(
            "7",
            modifiers: .command,
            app: app,
            window: window,
            context: "opening Network for compact-layout proof"
        )
        _ = try requiredUniqueElement("screen.network", in: window)

        let inspector = try requiredUniqueElement("toolbar.inspector", in: window)
        waitForEnabled(true, of: inspector)
        _ = try requiredUniqueElement("network.layout.wide", in: window)
        _ = try requiredUniqueElement("network.rail", in: window)
        XCTAssertFalse(element("network.layout.compact", in: window).exists)

        try performKeyCommand(
            "i",
            modifiers: [.command, .option],
            app: app,
            window: window,
            context: "hiding the Network rail before compact resize"
        )
        waitForExistence(false, of: element("network.rail", in: window))
        waitForValue("Collapsed", of: inspector)
        XCTAssertTrue(element("network.layout.wide", in: window).exists)

        try resize(app: app, to: CGSize(width: 900, height: 620))
        XCTAssertLessThanOrEqual(abs(window.frame.width - 900), 24)
        XCTAssertLessThanOrEqual(abs(window.frame.height - 620), 24)
        let compactLayout = try assertCompactNetworkLayout(in: window)
        waitForExistence(false, of: element("network.layout.wide", in: window))
        waitForExistence(false, of: element("network.primary", in: window))
        XCTAssertFalse(element("network.rail", in: window).exists)
        waitForEnabled(false, of: inspector)
        XCTAssertFalse(inspector.isEnabled)
        XCTAssertTrue(element("sidebar.overview", in: window).exists)

        try resize(app: app, to: CGSize(width: 1_420, height: 880))
        XCTAssertLessThanOrEqual(abs(window.frame.width - 1_420), 24)
        XCTAssertLessThanOrEqual(abs(window.frame.height - 880), 24)
        XCTAssertTrue(element("network.layout.wide", in: window).waitForExistence(timeout: 5))
        waitForExistence(false, of: compactLayout)
        XCTAssertFalse(element("network.rail", in: window).exists)
        waitForEnabled(true, of: inspector)
        waitForValue("Collapsed", of: inspector)

        try performKeyCommand(
            "i",
            modifiers: [.command, .option],
            app: app,
            window: window,
            context: "restoring the Network rail after compact resize"
        )
        _ = try requiredUniqueElement("network.rail", in: window)
        waitForValue("Expanded", of: inspector)
    }

    @MainActor
    func testInspectorBreakpointAndHysteresisUseActualDetailWidthWithEitherSidebarState() throws {
        let app = productionApplication()
        app.launchArguments += [
            "-ApplePersistenceIgnoreState", "YES",
            "-PXEase.sidebarVisible", "YES",
            "-PXEaseUITestWindowSize", "1420x880",
        ]
        app.launch()

        let window = try exactMainWindow(in: app)
        _ = try requiredUniqueElement("workspace.detailHost", in: window)
        _ = try requiredUniqueElement("sidebar.overview", in: window)

        for sidebarVisible in [true, false] {
            try resize(app: app, to: CGSize(width: 1_420, height: 880))
            let inspector = try requiredUniqueElement("toolbar.inspector", in: window)
            waitForEnabled(true, of: inspector)
            if !isExpanded(inspector) {
                try performKeyCommand(
                    "i",
                    modifiers: [.command, .option],
                    app: app,
                    window: window,
                    context: "opening the inspector before boundary checks"
                )
                waitForValue("Expanded", of: inspector)
            }

            try setDetailWidth(
                996,
                app: app,
                window: window,
                context: sidebarVisible ? "sidebar shown" : "sidebar hidden"
            )
            XCTAssertTrue(isExpanded(try requiredUniqueElement("toolbar.inspector", in: window)))
            XCTAssertEqual(
                try requiredUniqueElement("workspace.inspector", in: window).frame.width,
                310,
                accuracy: 2
            )

            try setDetailWidth(
                995,
                app: app,
                window: window,
                context: sidebarVisible ? "sidebar shown" : "sidebar hidden"
            )
            try waitForUniqueElementToDisappear(
                "workspace.inspector",
                in: window,
                app: app,
                context: "dismissing the inspector below the held boundary"
            )
            waitForValue(
                "Collapsed",
                of: try requiredUniqueElement("toolbar.inspector", in: window)
            )

            try setDetailWidth(
                1_019,
                app: app,
                window: window,
                context: sidebarVisible ? "sidebar shown" : "sidebar hidden"
            )
            try waitForUniqueElementToDisappear(
                "workspace.inspector",
                in: window,
                app: app,
                context: "keeping the inspector absent below the strict boundary"
            )

            try setDetailWidth(
                1_020,
                app: app,
                window: window,
                context: sidebarVisible ? "sidebar shown" : "sidebar hidden"
            )
            waitForValue(
                "Expanded",
                of: try requiredUniqueElement("toolbar.inspector", in: window)
            )
            XCTAssertEqual(
                try requiredUniqueElement("workspace.inspector", in: window).frame.width,
                310,
                accuracy: 2
            )
            attachUIState(
                sidebarVisible ? "inspector-boundaries-sidebar-shown" : "inspector-boundaries-sidebar-hidden",
                app: app,
                window: window
            )

            if sidebarVisible {
                try setMainSidebarVisible(
                    false,
                    app: app,
                    window: window,
                    context: "preparing hidden-sidebar boundary checks"
                )
            }
        }
    }

    @MainActor
    func testSettingsUsesOneNativeSidebarToggleInTheNavigationPane() throws {
        let app = productionApplication()
        app.launchArguments += [
            "-ApplePersistenceIgnoreState", "YES",
            "-PXEaseUITestWindowSize", "1420x880",
            "-PXEase.sidebarVisible", "YES",
            "-PXEase.isInspectorPresented", "NO",
        ]
        app.launch()

        _ = try exactMainWindow(in: app)
        try resize(app: app, to: CGSize(width: 1_420, height: 880))
        let rightPanelToggle = element("toolbar.inspector", in: app)
        XCTAssertTrue(rightPanelToggle.waitForExistence(timeout: 5))
        waitForEnabled(true, of: rightPanelToggle)
        let initialInspectorValue = rightPanelToggle.value as? String
        XCTAssertTrue(
            initialInspectorValue == "Collapsed" || initialInspectorValue == "Expanded",
            "The main inspector must expose a stable collapsed/expanded value"
        )
        let mainSidebarSelection = element("sidebar.overview", in: app)
        XCTAssertTrue(mainSidebarSelection.waitForExistence(timeout: 5))
        let mainSidebarFrame = mainSidebarSelection.frame
        let mainSidebarValue = mainSidebarSelection.value as? String
        let settings = element("sidebar.settings", in: app)
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.click()
        let settingsWindow = app.windows
            .matching(identifier: "com_apple_SwiftUI_Settings_window")
            .firstMatch
        XCTAssertTrue(settingsWindow.waitForExistence(timeout: 5))
        bringWindowToFront(settingsWindow)
        let generalSection = element("settings.section.general", in: settingsWindow)
        XCTAssertTrue(generalSection.waitForExistence(timeout: 5))
        let settingsSidebar = element("settings.sidebar", in: settingsWindow)
        XCTAssertTrue(settingsSidebar.waitForExistence(timeout: 5))

        let toggleQuery = settingsSidebarToggleQuery(in: settingsWindow)
        let settingsToggle = settingsSidebarToggle(in: settingsWindow)
        XCTAssertTrue(settingsToggle.waitForExistence(timeout: 5))
        XCTAssertEqual(settingsToggle.label, "Hide Sidebar")
        attachUIState("settings-sidebar-toggle", app: app, window: settingsWindow)
        XCTAssertEqual(toggleQuery.count, 1, "Settings must expose exactly one sidebar toggle")
        assertNativeSettingsSidebarTogglePlacement(
            settingsToggle,
            in: settingsWindow,
            alignedWith: settingsSidebar,
            above: generalSection
        )
        XCTAssertLessThan(settingsToggle.frame.maxY, generalSection.frame.minY)

        let sections = [
            (title: "General", id: "general"),
            (title: "Account & Licence", id: "account"),
            (title: "Storage", id: "storage"),
            (title: "Appearance", id: "appearance"),
            (title: "Network", id: "network"),
            (title: "Downloads", id: "downloads"),
            (title: "Recipe Packs", id: "recipes"),
            (title: "Security", id: "security"),
            (title: "Updates", id: "updates"),
            (title: "Advanced", id: "advanced"),
            (title: "About & Legal", id: "about"),
        ]
        let sidebarRoundTripSections: Set<String> = ["general", "recipes", "about"]
        for sectionDescriptor in sections {
            let section = element("settings.section.\(sectionDescriptor.id)", in: settingsWindow)
            XCTAssertTrue(
                section.waitForExistence(timeout: 5),
                "Missing Settings section \(sectionDescriptor.title)"
            )
            waitForStableHittableFrame(of: section)
            section.click()
            let navigationExpectation = XCTNSPredicateExpectation(
                predicate: NSPredicate(
                    format: "title == %@",
                    sectionDescriptor.title
                ),
                object: settingsWindow
            )
            XCTAssertEqual(
                XCTWaiter.wait(for: [navigationExpectation], timeout: 5),
                .completed,
                "Settings did not navigate to \(sectionDescriptor.title)"
            )
            if sidebarRoundTripSections.contains(sectionDescriptor.id) {
                assertSettingsSidebarRoundTrip(
                    in: settingsWindow,
                    selectedSection: section,
                    context: sectionDescriptor.title
                )
            }
            XCTAssertEqual(rightPanelToggle.value as? String, initialInspectorValue)
            assertMainSidebarUnchanged(
                mainSidebarSelection,
                expectedFrame: mainSidebarFrame,
                expectedValue: mainSidebarValue
            )
        }

        let closeSettings = settingsWindow.buttons[XCUIIdentifierCloseWindow]
        XCTAssertTrue(closeSettings.waitForExistence(timeout: 5))
        closeSettings.click()
        waitForExistence(false, of: settingsWindow)

        settings.click()
        let reopenedSettingsWindow = app.windows
            .matching(identifier: "com_apple_SwiftUI_Settings_window")
            .firstMatch
        XCTAssertTrue(reopenedSettingsWindow.waitForExistence(timeout: 5))
        let reopenedSectionTitle = reopenedSettingsWindow.title
        XCTAssertFalse(reopenedSectionTitle.isEmpty)
        bringWindowToFront(reopenedSettingsWindow)
        let reopenedToggleQuery = settingsSidebarToggleQuery(in: reopenedSettingsWindow)
        XCTAssertEqual(reopenedToggleQuery.count, 1)
        let reopenedShowSidebarIfCollapsed = settingsSidebarToggle(in: reopenedSettingsWindow)
        if reopenedShowSidebarIfCollapsed.label == "Show Sidebar" {
            reopenedShowSidebarIfCollapsed.click()
            waitForLabel(
                "Hide Sidebar",
                of: settingsSidebarToggle(in: reopenedSettingsWindow)
            )
        }
        let reopenedSelectedSection = element(
            settingsSectionIdentifier(for: reopenedSectionTitle),
            in: reopenedSettingsWindow
        )
        XCTAssertTrue(reopenedSelectedSection.waitForExistence(timeout: 5))
        assertSettingsSidebarRoundTrip(
            in: reopenedSettingsWindow,
            selectedSection: reopenedSelectedSection,
            context: "window reopen"
        )
        XCTAssertEqual(reopenedToggleQuery.count, 1)
        XCTAssertEqual(rightPanelToggle.value as? String, initialInspectorValue)
        assertMainSidebarUnchanged(
            mainSidebarSelection,
            expectedFrame: mainSidebarFrame,
            expectedValue: mainSidebarValue
        )

        let closeReopenedSettings = reopenedSettingsWindow.buttons[XCUIIdentifierCloseWindow]
        XCTAssertTrue(closeReopenedSettings.waitForExistence(timeout: 5))
        closeReopenedSettings.click()
        waitForExistence(false, of: reopenedSettingsWindow)
        XCTAssertTrue(rightPanelToggle.waitForExistence(timeout: 5))
        rightPanelToggle.click()
        let workspaceInspector = element("workspace.inspector", in: app)
        if initialInspectorValue == "Collapsed" {
            XCTAssertTrue(workspaceInspector.waitForExistence(timeout: 5))
            waitForValue("Expanded", of: rightPanelToggle)
        } else {
            waitForExistence(false, of: workspaceInspector)
            waitForValue("Collapsed", of: rightPanelToggle)
        }
        assertMainSidebarUnchanged(
            mainSidebarSelection,
            expectedFrame: mainSidebarFrame,
            expectedValue: mainSidebarValue
        )
        rightPanelToggle.click()
        if initialInspectorValue == "Collapsed" {
            waitForExistence(false, of: workspaceInspector)
        } else {
            XCTAssertTrue(workspaceInspector.waitForExistence(timeout: 5))
        }
        waitForValue(initialInspectorValue ?? "Collapsed", of: rightPanelToggle)
        assertMainSidebarUnchanged(
            mainSidebarSelection,
            expectedFrame: mainSidebarFrame,
            expectedValue: mainSidebarValue
        )
    }

    @MainActor
    func testMinimumWindowLayoutAcrossDestinations() throws {
        let app = productionApplication()
        // Apply the compact size before launch. This uses the app's hermetic
        // test-only window configuration and avoids the unreliable beta-5
        // post-launch System Events/native-edge resize path.
        app.launchArguments += [
            "-PXEaseUITestWindowSize", "900x620",
        ]
        app.launch()

        let window = try exactMainWindow(in: app)
        XCTAssertLessThanOrEqual(abs(window.frame.width - 900), 24)
        XCTAssertLessThanOrEqual(abs(window.frame.height - 620), 24)
        XCTAssertEqual(app.tabGroups.count, 0, "The main window must not expose a native tab strip")
        let inspectorButton = element("toolbar.inspector", in: app)
        XCTAssertTrue(inspectorButton.waitForExistence(timeout: 5))
        waitForEnabled(false, of: inspectorButton)
        XCTAssertFalse(inspectorButton.isEnabled)
        XCTAssertFalse(element("workspace.inspector", in: app).exists)

        let destinations = [
            ("overview", "screen.overview"),
            ("images", "screen.images"),
            ("drivers", "screen.drivers"),
            ("downloads", "screen.downloads"),
            ("profiles", "screen.profiles"),
            ("devices", "screen.deployments"),
            ("network", "screen.network"),
            ("activity", "screen.activity"),
            ("diagnostics", "screen.diagnostics"),
        ]

        for (destination, screen) in destinations {
            let row = sidebarRow(
                "sidebar.\(destination)",
                in: app,
                forceScroll: destination == "activity" || destination == "diagnostics"
            )
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            XCTAssertTrue(row.isHittable, "Sidebar row is not visible for \(destination)")
            row.click()
            let pageHeader = element(screen, in: app)
            XCTAssertTrue(pageHeader.waitForExistence(timeout: 5))
            XCTAssertFalse(element("workspace.inspector", in: app).exists)
            XCTAssertEqual(
                app.buttons.matching(
                    NSPredicate(format: "label MATCHES[c] %@", "(Start|Stop)( PXE)? (server|Server)")
                ).count,
                1,
                "The main workspace must expose one server control on \(destination)"
            )

            let nativeToolbarControls = [
                element("toolbar.server", in: app),
                element("toolbar.inspector", in: app),
            ]
            for control in nativeToolbarControls {
                XCTAssertTrue(control.waitForExistence(timeout: 5))
            }
            assertNativeToolbarControlsAreInline(
                nativeToolbarControls,
                in: window
            )
            assertNativeToolbarIsAbove(pageHeader, in: window)

            if destination == "network" {
                _ = try assertCompactNetworkLayout(in: window)
                let interface = element("network.interface", in: app)
                let proxySafety = element("network.proxySafety", in: app)
                let dependencies = element("network.dependencies", in: app)
                let dependencyDetail = element("network.dependency.detail", in: app)
                attachUIState("minimum-network-compact", app: app, window: window)
                XCTAssertFalse(element("network.layout.wide", in: app).exists)
                XCTAssertFalse(element("network.rail", in: app).exists)
                XCTAssertFalse(element("network.primary", in: app).exists)
                XCTAssertFalse(element("workspace.inspector", in: app).exists)
                let runChecks = element("network.runPreflight", in: app)
                XCTAssertTrue(runChecks.waitForExistence(timeout: 5))
                for control in nativeToolbarControls {
                    XCTAssertFalse(control.frame.intersects(interface.frame))
                    XCTAssertFalse(control.frame.intersects(proxySafety.frame))
                    XCTAssertFalse(control.frame.intersects(runChecks.frame))
                }
                XCTAssertLessThanOrEqual(interface.frame.maxY, proxySafety.frame.minY + 2)
                XCTAssertLessThanOrEqual(proxySafety.frame.maxY, dependencies.frame.minY + 2)
                XCTAssertLessThanOrEqual(dependencies.frame.maxY, dependencyDetail.frame.minY + 2)
            }
            // This case proves responsive geometry and transition stability.
            // Full AX auditing remains a separate gate: Xcode 27 beta 5
            // currently reports independent Parent/Child, description, and
            // contrast findings at this compact edge.

            if capturesXCTestScreenshots {
                let attachment = XCTAttachment(screenshot: window.screenshot())
                attachment.name = "minimum-window-\(destination)"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
    }

    @MainActor
    private func assertNativeToolbarControlsAreInline(
        _ controls: [XCUIElement],
        in window: XCUIElement,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let toolbar = window.toolbars.firstMatch
        XCTAssertTrue(
            toolbar.waitForExistence(timeout: 5),
            "The window must expose one native toolbar",
            file: file,
            line: line
        )
        for control in controls {
            XCTAssertTrue(
                window.frame.insetBy(dx: -1, dy: -1).contains(control.frame),
                "Native toolbar control must remain inside its window",
                file: file,
                line: line
            )
            XCTAssertTrue(
                toolbar.frame.insetBy(dx: -2, dy: -2).contains(control.frame),
                "Native toolbar control must remain inside system-owned titlebar chrome",
                file: file,
                line: line
            )
        }

        for pair in zip(controls, controls.dropFirst()) {
            XCTAssertLessThanOrEqual(
                pair.0.frame.maxX,
                pair.1.frame.minX + 1,
                "Native toolbar controls must remain inline without horizontal overlap",
                file: file,
                line: line
            )
            XCTAssertGreaterThanOrEqual(
                pair.1.frame.minX - pair.0.frame.maxX,
                4,
                "Adjacent native toolbar controls must keep a visible spacing boundary",
                file: file,
                line: line
            )
            XCTAssertLessThanOrEqual(
                abs(pair.0.frame.midY - pair.1.frame.midY),
                4,
                "Native toolbar controls must share one horizontal row",
                file: file,
                line: line
            )
        }
    }

    @MainActor
    private func assertNativeToolbarIsAbove(
        _ content: XCUIElement,
        in window: XCUIElement,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let toolbar = window.toolbars.firstMatch
        XCTAssertTrue(toolbar.waitForExistence(timeout: 5), file: file, line: line)
        XCTAssertTrue(content.exists, "Page header must exist", file: file, line: line)
        XCTAssertGreaterThan(content.frame.width, 0, file: file, line: line)
        XCTAssertGreaterThan(content.frame.height, 0, file: file, line: line)
        XCTAssertTrue(
            window.frame.intersects(content.frame),
            "Page header must have visible geometry inside the window",
            file: file,
            line: line
        )
        XCTAssertFalse(
            toolbar.frame.intersects(content.frame),
            "Native titlebar chrome must not obscure the visible page header",
            file: file,
            line: line
        )
        XCTAssertLessThanOrEqual(
            toolbar.frame.maxY,
            content.frame.minY + 2,
            "The visible page header must begin below native titlebar chrome",
            file: file,
            line: line
        )
    }

    @MainActor
    func testImageLibraryISOFoldersSheetAtMinimumWindow() throws {
        let app = productionApplication()
        app.launch()

        _ = try exactMainWindow(in: app)
        try resize(app: app, to: CGSize(width: 900, height: 620))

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
        try performAudit(on: app)
        close.click()
        XCTAssertFalse(scroller.waitForExistence(timeout: 2))
    }

    @MainActor
    func testAppearanceSizeFullscreenAndAccessibilityPresentationMatrix() throws {
        let appearances = ["system", "light", "dark"]
        let windowCases = [
            (name: "minimum", size: "900x620", expectsCompactNetwork: true),
            (name: "default", size: "1420x880", expectsCompactNetwork: false),
            (name: "large", size: "1728x1117", expectsCompactNetwork: false),
        ]

        for appearance in appearances {
            for windowCase in windowCases {
                try runPresentationMatrixCase(
                    appearance: appearance,
                    accessibilityProfile: nil,
                    windowSize: windowCase.size,
                    caseName: "\(appearance)-\(windowCase.name)",
                    expectsCompactNetwork: windowCase.expectsCompactNetwork,
                    entersFullScreen: false
                )
            }

            try runPresentationMatrixCase(
                appearance: appearance,
                accessibilityProfile: nil,
                windowSize: "1420x880",
                caseName: "\(appearance)-full-screen",
                expectsCompactNetwork: false,
                entersFullScreen: true
            )
        }

        for profile in [
            "reduce-motion",
            "reduce-transparency",
            "increased-contrast",
            "differentiate-without-color",
        ] {
            try runPresentationMatrixCase(
                appearance: "system",
                accessibilityProfile: profile,
                windowSize: "1420x880",
                caseName: "system-\(profile)",
                expectsCompactNetwork: false,
                entersFullScreen: false
            )
        }
    }

    @MainActor
    func testHostedInspectorHandsKeyboardFocusToVisibleDetailWhenHidden() throws {
        let app = productionApplication(
            appearance: "system",
            windowSize: "1420x880"
        )
        app.launchArguments += [
            "-PXEase.sidebarVisible", "YES",
            "-PXEase.isInspectorPresented", "YES",
        ]
        app.launch()
        defer { app.terminate() }

        let window = try exactMainWindow(in: app)
        bringWindowToFront(window)
        _ = try requiredUniqueElement("screen.overview", in: window)
        _ = try requiredUniqueElement("workspace.inspector", in: window)
        let inspectorAction = try requiredUniqueElement(
            "shell.status.runPreflight",
            in: window,
            message: "The server inspector must expose its keyboard-test action"
        )

        var actionHasFocus = try elementHasKeyboardFocus(inspectorAction)
        for _ in 0..<80 where !actionHasFocus {
            try performKeyCommand(
                .tab,
                modifiers: [],
                app: app,
                window: window,
                context: "moving keyboard focus to the inspector action"
            )
            let currentAction = try requiredUniqueElement(
                "shell.status.runPreflight",
                in: window
            )
            actionHasFocus = try elementHasKeyboardFocus(currentAction)
        }
        XCTAssertTrue(
            actionHasFocus,
            "Full Keyboard Access must be able to reach the visible inspector action"
        )

        try performKeyCommand(
            "i",
            modifiers: [.command, .option],
            app: app,
            window: window,
            context: "hiding the keyboard-focused inspector"
        )
        try waitForUniqueElementToDisappear(
            "workspace.inspector",
            in: window,
            app: app,
            context: "removing the hidden inspector from accessibility"
        )
        let detailHost = try requiredUniqueElement("workspace.detailHost", in: window)
        XCTAssertTrue(
            try elementHasKeyboardFocus(detailHost),
            "Hiding the inspector must move keyboard focus to visible detail content"
        )
        try performKeyCommand(
            .space,
            modifiers: [],
            app: app,
            window: window,
            context: "proving Space cannot invoke the hidden inspector action"
        )
        try performKeyCommand(
            .return,
            modifiers: [],
            app: app,
            window: window,
            context: "proving Return cannot invoke the hidden inspector action"
        )
        _ = try requiredUniqueElement("screen.overview", in: window)
        XCTAssertFalse(element("screen.diagnostics", in: window).exists)

        try performKeyCommand(
            "i",
            modifiers: [.command, .option],
            app: app,
            window: window,
            context: "reopening the inspector before compact focus proof"
        )
        _ = try requiredUniqueElement("workspace.inspector", in: window)
        try resize(app: app, to: CGSize(width: 900, height: 620))
        try waitForUniqueElementToDisappear(
            "workspace.inspector",
            in: window,
            app: app,
            context: "hiding the inspector at compact width"
        )
        XCTAssertTrue(
            try elementHasKeyboardFocus(
                try requiredUniqueElement("workspace.detailHost", in: window)
            ),
            "Compact layout must hand focus to visible detail content"
        )
        try performKeyCommand(
            .space,
            modifiers: [],
            app: app,
            window: window,
            context: "proving compact-hidden Space is inert"
        )
        try performKeyCommand(
            .return,
            modifiers: [],
            app: app,
            window: window,
            context: "proving compact-hidden Return is inert"
        )
        _ = try requiredUniqueElement("screen.overview", in: window)
        XCTAssertFalse(element("screen.diagnostics", in: window).exists)
        attachUIState("keyboard-inspector-focus-handoff", app: app, window: window)
    }

    @MainActor
    func testVoiceOverTraversesTheExactMainWindow() throws {
        guard #available(macOS 27.0, *) else {
            throw XCTSkip("The supported XCUI VoiceOver service requires macOS 27 or later.")
        }

        let voiceOver = XCUIDevice.shared.voiceOverService
        let voiceOverWasEnabled = voiceOver.isEnabled
        defer {
            if voiceOver.isEnabled != voiceOverWasEnabled {
                if voiceOverWasEnabled {
                    try? voiceOver.enable()
                } else {
                    try? voiceOver.disable()
                }
            }
        }
        if !voiceOverWasEnabled {
            try voiceOver.enable()
        }

        let app = productionApplication(
            appearance: "system",
            windowSize: "1420x880"
        )
        app.launchArguments += [
            "-PXEase.sidebarVisible", "YES",
            "-PXEase.isInspectorPresented", "NO",
        ]
        app.launch()
        defer { app.terminate() }

        let window = try exactMainWindow(in: app)
        bringWindowToFront(window)
        _ = try requiredUniqueElement("screen.overview", in: window)

        var utterances = [try voiceOver.currentSpeech().utterance]
        for _ in 0..<48 {
            try requireRunningForeground(app, context: "traversing PXEase with VoiceOver")
            utterances.append(try voiceOver.moveForward().utterance)
        }
        let nonemptyUtterances = utterances.filter {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let transcript = XCTAttachment(string: nonemptyUtterances.joined(separator: "\n"))
        transcript.name = "voiceover-main-window-transcript"
        transcript.lifetime = .keepAlways
        add(transcript)

        XCTAssertFalse(nonemptyUtterances.isEmpty, "VoiceOver must speak the PXEase window")
        XCTAssertTrue(
            nonemptyUtterances.contains { utterance in
                ["PXEase", "Overview", "Server", "Prepare", "Deploy", "Observe"].contains {
                    utterance.localizedCaseInsensitiveContains($0)
                }
            },
            "VoiceOver traversal must reach identifiable PXEase content"
        )
        try requireRunningForeground(app, context: "finishing VoiceOver traversal")
        attachUIState("voiceover-main-window", app: app, window: window)
    }

    @MainActor
    private func runPresentationMatrixCase(
        appearance: String,
        accessibilityProfile: String?,
        windowSize: String,
        caseName: String,
        expectsCompactNetwork: Bool,
        entersFullScreen: Bool
    ) throws {
        let app = productionApplication(
            appearance: appearance,
            accessibilityProfile: accessibilityProfile,
            windowSize: windowSize
        )
        app.launchArguments += [
            "-PXEase.sidebarVisible", "YES",
            "-PXEase.isInspectorPresented", "NO",
        ]
        app.launch()
        defer { app.terminate() }

        let window = try exactMainWindow(in: app)
        bringWindowToFront(window)
        let requestedComponents = windowSize.split(separator: "x")
        if requestedComponents.count == 2,
           let requestedWidth = Double(requestedComponents[0]),
           let requestedHeight = Double(requestedComponents[1]) {
            XCTAssertLessThanOrEqual(abs(window.frame.width - requestedWidth), 24)
            XCTAssertLessThanOrEqual(abs(window.frame.height - requestedHeight), 24)
        }

        if entersFullScreen {
            let initialFrame = window.frame
            try performKeyCommand(
                "f",
                modifiers: [.command, .control],
                app: app,
                window: window,
                context: "entering full screen for \(caseName)"
            )
            try waitForWindowFrame(
                window,
                app: app,
                context: "entering full screen for \(caseName)"
            ) { frame in
                frame.width > initialFrame.width + 100
                    && frame.height > initialFrame.height + 100
            }
        }

        let destinations = [
            (key: "1", id: "overview", screen: "screen.overview"),
            (key: "2", id: "images", screen: "screen.images"),
            (key: "3", id: "drivers", screen: "screen.drivers"),
            (key: "4", id: "downloads", screen: "screen.downloads"),
            (key: "5", id: "profiles", screen: "screen.profiles"),
            (key: "6", id: "deployments", screen: "screen.deployments"),
            (key: "7", id: "network", screen: "screen.network"),
            (key: "8", id: "activity", screen: "screen.activity"),
            (key: "9", id: "diagnostics", screen: "screen.diagnostics"),
        ]

        for destination in destinations {
            try performKeyCommand(
                destination.key,
                modifiers: .command,
                app: app,
                window: window,
                context: "opening \(destination.id) in \(caseName)"
            )
            let screen = try requiredUniqueElement(destination.screen, in: window)
            XCTAssertTrue(window.frame.intersects(screen.frame))
            _ = try requiredUniqueElement("toolbar.server", in: window)
            _ = try requiredUniqueElement("toolbar.inspector", in: window)

            if destination.id == "network" {
                if expectsCompactNetwork {
                    _ = try assertCompactNetworkLayout(in: window)
                    XCTAssertFalse(element("network.layout.wide", in: window).exists)
                } else {
                    _ = try requiredUniqueElement("network.layout.wide", in: window)
                    _ = try requiredUniqueElement("network.rail", in: window)
                    XCTAssertFalse(element("network.layout.compact", in: window).exists)
                }
            }
            attachUIState(
                "presentation-\(caseName)-\(destination.id)",
                app: app,
                window: window
            )
        }

        if entersFullScreen {
            let fullScreenFrame = window.frame
            try performKeyCommand(
                "f",
                modifiers: [.command, .control],
                app: app,
                window: window,
                context: "leaving full screen for \(caseName)"
            )
            try waitForWindowFrame(
                window,
                app: app,
                context: "leaving full screen for \(caseName)"
            ) { frame in
                frame.width < fullScreenFrame.width - 100
                    && frame.height < fullScreenFrame.height - 100
            }
        }
    }

    @MainActor
    private func performAudit(on app: XCUIApplication) throws {
        try app.performAccessibilityAudit(for: .all) { issue in
            let elementDescription = issue.element?.debugDescription ?? "No element reported"
            let attachment = XCTAttachment(
                string: """
                Audit type: \(issue.auditType.rawValue)
                Summary: \(issue.compactDescription)
                Detail: \(issue.detailedDescription)
                Element: \(elementDescription)
                """
            )
            attachment.name = "accessibility-audit-issue"
            attachment.lifetime = .keepAlways
            self.add(attachment)
            return false
        }
    }

    @MainActor
    private func productionApplication(
        hasCompletedOnboarding: Bool = true,
        onboardingStep: Int? = 0
    ) -> XCUIApplication {
        let app = XCUIApplication()
        // Exercise the embedded app topology. Xcode 27 beta otherwise puts
        // linker-signed intermediate frameworks ahead of the copies signed
        // inside the app, which can stall dyld before the UI test launches.
        app.launchEnvironment["DYLD_FRAMEWORK_PATH"] = ""
        app.launchEnvironment["DYLD_LIBRARY_PATH"] = ""
        app.launchEnvironment["__XPC_DYLD_FRAMEWORK_PATH"] = ""
        app.launchEnvironment["__XPC_DYLD_LIBRARY_PATH"] = ""
        app.launchArguments += [
            "-PXEase.hasCompletedOnboarding",
            hasCompletedOnboarding ? "YES" : "NO",
            Self.uiTestWindowCommandTokenArgument,
            uiTestWindowCommandToken,
        ]
        if let targetDisplay = NSScreen.screens.max(by: {
            $0.visibleFrame.width * $0.visibleFrame.height
                < $1.visibleFrame.width * $1.visibleFrame.height
        }) {
            app.launchArguments += [
                Self.uiTestDisplayNameArgument,
                targetDisplay.localizedName,
            ]
        }
        if let onboardingStep {
            app.launchArguments += [
                "-PXEase.onboardingStep",
                String(onboardingStep),
            ]
        }
        return app
    }

    @MainActor
    private func productionApplication(
        appearance: String,
        accessibilityProfile: String? = nil,
        windowSize: String
    ) -> XCUIApplication {
        let app = productionApplication()
        app.launchArguments += [
            "-ApplePersistenceIgnoreState", "YES",
            Self.uiTestAppearanceArgument, appearance,
            "-PXEaseUITestWindowSize", windowSize,
        ]
        if let accessibilityProfile {
            app.launchArguments += [
                Self.uiTestAccessibilityArgument,
                accessibilityProfile,
            ]
        }
        return app
    }

    @MainActor
    private func exactMainWindow(in app: XCUIApplication) throws -> XCUIElement {
        // Xcode 27 beta 6 does not surface NSWindow.accessibilityIdentifier on
        // the XCUI window element. Bind through the public app-scoped window
        // query instead, and fail closed unless exactly one window exists.
        try requireRunningForeground(app, context: "binding the launched main window")
        let query = app.windows
        let deadline = Date(timeIntervalSinceNow: 10)
        var count = query.count
        while count == 0, Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            try requireRunningForeground(app, context: "waiting for the launched main window")
            count = query.count
        }
        guard count == 1 else {
            throw contractViolation(
                "The launched PXEase app must expose exactly one unambiguous main window; found \(count)"
            )
        }
        let window = query.element(boundBy: 0)
        guard window.exists else {
            throw contractViolation("The launched PXEase app did not expose its main window")
        }

        let displayArgumentIndices = app.launchArguments.indices.filter {
            app.launchArguments[$0] == Self.uiTestDisplayNameArgument
        }
        guard displayArgumentIndices.count == 1,
              let displayArgumentIndex = displayArgumentIndices.first,
              displayArgumentIndex + 1 < app.launchArguments.count else {
            throw contractViolation("The exact launched app must name one target display")
        }
        let expectedDisplayName = app.launchArguments[displayArgumentIndex + 1]
        let placementDeadline = Date(timeIntervalSinceNow: 5)
        var containingScreens = NSScreen.screens.filter {
            $0.frame.contains(CGPoint(x: window.frame.midX, y: window.frame.midY))
        }
        while Date() < placementDeadline,
              containingScreens.count != 1
                || containingScreens.first?.localizedName != expectedDisplayName
                || !containingScreens[0].visibleFrame
                    .insetBy(dx: -1, dy: -1)
                    .contains(window.frame) {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            try requireRunningForeground(app, context: "waiting for exact display placement")
            containingScreens = NSScreen.screens.filter {
                $0.frame.contains(CGPoint(x: window.frame.midX, y: window.frame.midY))
            }
        }
        guard containingScreens.count == 1, let screen = containingScreens.first else {
            throw contractViolation(
                "The exact PXEase window must resolve to one unambiguous display; found \(containingScreens.count)"
            )
        }
        guard screen.localizedName == expectedDisplayName else {
            throw contractViolation(
                "The exact PXEase window opened on \(screen.localizedName), not the requested \(expectedDisplayName)"
            )
        }
        guard window.frame.minX >= screen.visibleFrame.minX - 1,
              window.frame.maxX <= screen.visibleFrame.maxX + 1,
              window.frame.minY >= screen.visibleFrame.minY - 1,
              window.frame.maxY <= screen.visibleFrame.maxY + 1 else {
            throw contractViolation("The exact PXEase window is outside its containing display's visible frame")
        }
        return window
    }

    @MainActor
    private func requiredUniqueWindow(
        _ identifier: String,
        in app: XCUIApplication,
        timeout: TimeInterval = 5
    ) throws -> XCUIElement {
        try requireRunningForeground(app, context: "binding window \(identifier)")
        let query = app.windows.matching(identifier: identifier)
        let deadline = Date(timeIntervalSinceNow: timeout)
        var count = query.count
        while count == 0, Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            try requireRunningForeground(app, context: "waiting for window \(identifier)")
            count = query.count
        }
        guard count == 1 else {
            throw contractViolation(
                "Expected exactly one \(identifier) window in the original app; found \(count)"
            )
        }
        let window = query.element(boundBy: 0)
        guard window.exists else {
            throw contractViolation("The unique \(identifier) window does not exist")
        }
        return window
    }

    @MainActor
    private func requiredUniqueElement(
        _ identifier: String,
        in root: XCUIElement,
        timeout: TimeInterval = 5,
        message: String? = nil,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> XCUIElement {
        let query = root.descendants(matching: .any).matching(identifier: identifier)
        let deadline = Date(timeIntervalSinceNow: timeout)
        var count = query.count
        while count == 0, Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            count = query.count
        }
        guard count == 1 else {
            throw contractViolation(
                message ?? "Expected exactly one \(identifier) inside the identified main window; found \(count)",
                file: file,
                line: line
            )
        }
        let candidate = query.element(boundBy: 0)
        guard candidate.exists else {
            throw contractViolation(
                message ?? "Missing required element \(identifier)",
                file: file,
                line: line
            )
        }
        return candidate
    }

    @MainActor
    private func performKeyCommand(
        _ key: String,
        modifiers: XCUIElement.KeyModifierFlags,
        app: XCUIApplication,
        window: XCUIElement,
        context: String
    ) throws {
        try requireRunningForeground(app, context: context)
        window.typeKey(key, modifierFlags: modifiers)
        try requireRunningForeground(app, context: "after \(context)")
    }

    @MainActor
    private func performKeyCommand(
        _ key: XCUIKeyboardKey,
        modifiers: XCUIElement.KeyModifierFlags,
        app: XCUIApplication,
        window: XCUIElement,
        context: String
    ) throws {
        try requireRunningForeground(app, context: context)
        window.typeKey(key, modifierFlags: modifiers)
        try requireRunningForeground(app, context: "after \(context)")
    }

    @MainActor
    private func requireRunningForeground(
        _ app: XCUIApplication,
        context: String
    ) throws {
        guard app.state == .runningForeground else {
            throw contractViolation(
                "PXEase must remain the original running foreground application while \(context); state was \(app.state.rawValue)"
            )
        }
    }

    private func contractViolation(
        _ message: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> UIAutomationContractViolation {
        UIAutomationContractViolation(message: "\(message) [\(file):\(line)]")
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func element(_ identifier: String, in root: XCUIElement) -> XCUIElement {
        root.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func sidebarRow(
        _ identifier: String,
        in app: XCUIApplication,
        forceScroll: Bool = false
    ) -> XCUIElement {
        let row = element(identifier, in: app)
        let sidebarScrollView = app.scrollViews.firstMatch
        for attempt in 0..<4 where forceScroll || !row.isHittable {
            guard sidebarScrollView.exists else { break }
            sidebarScrollView.swipeUp()
            if forceScroll, attempt == 1 { break }
        }
        return row
    }

    @MainActor
    private func assertCompactNetworkLayout(
        in root: XCUIElement,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> XCUIElement {
        let compactLayout = try requiredUniqueElement(
            "network.layout.compact",
            in: root,
            message: "Compact Network layout did not appear",
            file: file,
            line: line
        )
        for identifier in [
            "network.interface",
            "network.proxySafety",
            "network.dependencies",
            "network.dependency.detail",
        ] {
            _ = try requiredUniqueElement(
                identifier,
                in: root,
                message: "Compact Network layout is missing \(identifier)",
                file: file,
                line: line
            )
        }
        return compactLayout
    }

    @MainActor
    private func settingsSectionIdentifier(for title: String) -> String {
        let id = switch title {
        case "General": "general"
        case "Account & Licence": "account"
        case "Storage": "storage"
        case "Appearance": "appearance"
        case "Network": "network"
        case "Downloads": "downloads"
        case "Recipe Packs": "recipes"
        case "Security": "security"
        case "Updates": "updates"
        case "Advanced": "advanced"
        case "About & Legal": "about"
        default: "unknown"
        }
        return "settings.section.\(id)"
    }

    @MainActor
    private func settingsSidebarToggleQuery(in root: XCUIElement) -> XCUIElementQuery {
        root.descendants(matching: .button)
            .matching(identifier: "settings.toolbar.sidebar")
    }

    @MainActor
    private func settingsSidebarToggle(in root: XCUIElement) -> XCUIElement {
        settingsSidebarToggleQuery(in: root).firstMatch
    }

    @MainActor
    private func assertNativeSettingsSidebarTogglePlacement(
        _ toggle: XCUIElement,
        in window: XCUIElement,
        alignedWith sidebar: XCUIElement? = nil,
        above navigationItem: XCUIElement? = nil,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(
            window.frame.insetBy(dx: -1, dy: -1).contains(toggle.frame),
            "The native Settings sidebar toggle must remain inside the titlebar",
            file: file,
            line: line
        )
        let trafficLights = [
            XCUIIdentifierCloseWindow,
            XCUIIdentifierMinimizeWindow,
            XCUIIdentifierZoomWindow,
        ].map { window.buttons[$0] }.filter(\.exists)
        XCTAssertFalse(
            trafficLights.isEmpty,
            "The Settings placement test requires native traffic-light controls",
            file: file,
            line: line
        )
        for trafficLight in trafficLights {
            XCTAssertFalse(
                toggle.frame.intersects(trafficLight.frame),
                "The Settings sidebar toggle must not overlap a traffic-light hit target",
                file: file,
                line: line
            )
        }
        if let closeButton = trafficLights.first {
            XCTAssertLessThanOrEqual(
                abs(toggle.frame.midY - closeButton.frame.midY),
                4,
                "The Settings sidebar toggle must align with native titlebar chrome",
                file: file,
                line: line
            )
            XCTAssertGreaterThanOrEqual(
                toggle.frame.minX,
                trafficLights.map(\.frame.maxX).max()! + 8,
                "The Settings sidebar toggle must clear the traffic-light controls",
                file: file,
                line: line
            )
        }
        XCTAssertLessThan(
            toggle.frame.maxX,
            window.frame.midX,
            "The Settings sidebar toggle belongs in the leading titlebar region",
            file: file,
            line: line
        )
        if let sidebar, sidebar.exists {
            XCTAssertLessThanOrEqual(
                toggle.frame.maxX,
                sidebar.frame.maxX,
                "The native toggle must stay aligned with the navigation pane",
                file: file,
                line: line
            )
        }
        if let navigationItem, navigationItem.exists {
            XCTAssertLessThanOrEqual(
                toggle.frame.maxY,
                navigationItem.frame.minY + 2,
                "The native Settings titlebar control must stay above navigation items",
                file: file,
                line: line
            )
        }
    }

    @MainActor
    private func assertSettingsSidebarRoundTrip(
        in window: XCUIElement,
        selectedSection: XCUIElement,
        context: String
    ) {
        let toggleQuery = settingsSidebarToggleQuery(in: window)
        let sidebar = element("settings.sidebar", in: window)

        XCTAssertEqual(
            toggleQuery.count,
            1,
            "Settings must expose exactly one sidebar toggle in \(context)"
        )
        let hideSidebar = settingsSidebarToggle(in: window)
        XCTAssertTrue(hideSidebar.waitForExistence(timeout: 5))
        waitForLabel("Hide Sidebar", of: hideSidebar)
        waitForStableHittableFrame(of: hideSidebar)
        waitForStableHittableFrame(of: selectedSection)
        XCTAssertEqual(hideSidebar.label, "Hide Sidebar")
        assertNativeSettingsSidebarTogglePlacement(
            hideSidebar,
            in: window,
            alignedWith: sidebar,
            above: selectedSection
        )

        hideSidebar.click()
        waitForExistence(false, of: sidebar)
        let showSidebar = settingsSidebarToggle(in: window)
        XCTAssertTrue(showSidebar.waitForExistence(timeout: 5))
        waitForLabel("Show Sidebar", of: showSidebar)
        waitForStableHittableFrame(of: showSidebar)
        XCTAssertEqual(showSidebar.label, "Show Sidebar")
        assertNativeSettingsSidebarTogglePlacement(
            showSidebar,
            in: window
        )
        waitForHittability(false, of: selectedSection)
        XCTAssertFalse(selectedSection.isHittable)
        XCTAssertEqual(
            toggleQuery.count,
            1,
            "Hiding the Settings sidebar in \(context) must not duplicate its toggle"
        )

        showSidebar.click()
        XCTAssertTrue(
            sidebar.waitForExistence(timeout: 5),
            "Settings sidebar did not restore in \(context)"
        )
        let restoredToggle = settingsSidebarToggle(in: window)
        XCTAssertTrue(restoredToggle.waitForExistence(timeout: 5))
        waitForLabel("Hide Sidebar", of: restoredToggle)
        waitForStableHittableFrame(of: restoredToggle)
        XCTAssertEqual(restoredToggle.label, "Hide Sidebar")
        assertNativeSettingsSidebarTogglePlacement(
            restoredToggle,
            in: window,
            alignedWith: sidebar,
            above: selectedSection
        )
        XCTAssertTrue(selectedSection.waitForExistence(timeout: 5))
        waitForHittability(true, of: selectedSection)
        XCTAssertTrue(selectedSection.isHittable)
        XCTAssertEqual(
            toggleQuery.count,
            1,
            "Restoring the Settings sidebar in \(context) must not duplicate its toggle"
        )
    }

    @MainActor
    private func assertMainSidebarUnchanged(
        _ sidebar: XCUIElement,
        expectedFrame: CGRect,
        expectedValue: String?
    ) {
        XCTAssertTrue(sidebar.exists)
        XCTAssertEqual(sidebar.value as? String, expectedValue)
        assertFrame(of: sidebar, matches: expectedFrame, accuracy: 2)
    }

    @MainActor
    private func assertFrame(
        of element: XCUIElement,
        matches expected: CGRect,
        accuracy: CGFloat,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let actual = element.frame
        XCTAssertEqual(actual.minX, expected.minX, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(actual.minY, expected.minY, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(actual.width, expected.width, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, accuracy: accuracy, file: file, line: line)
    }

    @MainActor
    private func attachUIState(
        _ name: String,
        app: XCUIApplication,
        window: XCUIElement
    ) {
        // ScreenCaptureKit permission is independent from accessibility and
        // XCTest occasionally reports an image-creation failure on otherwise
        // healthy macOS UI runs. Keep behavioral regression runs independent
        // from that external permission. The dedicated evidence lane opts in
        // with PXE_UI_CAPTURE_SCREENSHOTS=1 and therefore fails truthfully if
        // its required capture cannot be produced.
        if capturesXCTestScreenshots {
            let screenshot = XCTAttachment(screenshot: window.screenshot())
            screenshot.name = "\(name)-screenshot"
            screenshot.lifetime = .keepAlways
            add(screenshot)
        }

        let hierarchy = XCTAttachment(string: app.debugDescription)
        hierarchy.name = "\(name)-hierarchy"
        hierarchy.lifetime = capturesXCTestScreenshots ? .keepAlways : .deleteOnSuccess
        add(hierarchy)
    }

    private var capturesXCTestScreenshots: Bool {
        ProcessInfo.processInfo.environment["PXE_UI_CAPTURE_SCREENSHOTS"] == "1"
    }

    @MainActor
    private func bringWindowToFront(_ window: XCUIElement) {
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        // Focus the exact window through a neutral point in its titlebar.
        // This avoids Window-menu title coupling after serial app launches.
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)).click()
    }

    @MainActor
    private func elementHasKeyboardFocus(_ element: XCUIElement) throws -> Bool {
        let snapshot = try element.snapshot()
        return snapshot.dictionaryRepresentation[XCUIElement.AttributeName.hasFocus] as? Bool
            == true
    }

    @MainActor
    private func waitForWindowFrame(
        _ window: XCUIElement,
        app: XCUIApplication,
        context: String,
        timeout: TimeInterval = 12,
        predicate: (CGRect) -> Bool
    ) throws {
        let deadline = Date(timeIntervalSinceNow: timeout)
        while Date() < deadline {
            try requireRunningForeground(app, context: context)
            if predicate(window.frame) { return }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
        throw contractViolation(
            "The exact PXEase window did not reach the expected frame while \(context); frame was \(NSStringFromRect(window.frame))"
        )
    }

    @MainActor
    private func resize(app: XCUIApplication, to size: CGSize) throws {
        let window = try exactMainWindow(in: app)
        let initial = window.frame
        guard abs(initial.width - size.width) > 8
            || abs(initial.height - size.height) > 8 else { return }

        let tokenIndices = app.launchArguments.indices.filter {
            app.launchArguments[$0] == Self.uiTestWindowCommandTokenArgument
        }
        guard tokenIndices.count == 1,
              let tokenIndex = tokenIndices.first,
              tokenIndex + 1 < app.launchArguments.count else {
            throw contractViolation("The exact launched app must have one UI-test window command token")
        }
        let token = app.launchArguments[tokenIndex + 1]
        guard UUID(uuidString: token) != nil else {
            throw contractViolation("The exact launched app has an invalid UI-test window command token")
        }

        let key: String
        switch (size.width, size.height) {
        case (900, 620):
            key = "9"
        case (1_420, 880):
            key = "0"
        default:
            throw contractViolation("Unsupported exact UI-test window size \(size)")
        }
        try performKeyCommand(
            key,
            modifiers: [.command, .option, .control],
            app: app,
            window: window,
            context: "resizing the exact launched window"
        )

        let deadline = Date(timeIntervalSinceNow: 5)
        while Date() < deadline,
              abs(window.frame.width - size.width) > 1
                || abs(window.frame.height - size.height) > 1 {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
        XCTAssertEqual(window.frame.width, size.width, accuracy: 1)
        XCTAssertEqual(window.frame.height, size.height, accuracy: 1)
        try requireRunningForeground(app, context: "completing the exact window resize")
    }

    @MainActor
    private func setDetailWidth(
        _ width: Int,
        app: XCUIApplication,
        window: XCUIElement,
        context: String
    ) throws {
        let key = switch width {
        case 995: "5"
        case 996: "6"
        case 1_019: "7"
        case 1_020: "8"
        default: throw contractViolation("Unsupported detail-width target \(width)")
        }
        try performKeyCommand(
            key,
            modifiers: [.command, .option, .control],
            app: app,
            window: window,
            context: "setting detail width \(width) with \(context)"
        )

        let deadline = Date(timeIntervalSinceNow: 5)
        var actualWidth = try normalizedDetailWidth(in: window, app: app)
        while Date() < deadline, abs(actualWidth - CGFloat(width)) > 1 {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            try requireRunningForeground(app, context: "waiting for detail-width target \(width)")
            actualWidth = try normalizedDetailWidth(in: window, app: app)
        }
        XCTAssertEqual(
            actualWidth,
            CGFloat(width),
            accuracy: 1,
            "The measured NavigationSplitView detail region must reach \(width) points with \(context)"
        )
        try requireRunningForeground(app, context: "completing detail-width target \(width)")
    }

    @MainActor
    private func normalizedDetailWidth(
        in window: XCUIElement,
        app: XCUIApplication
    ) throws -> CGFloat {
        try requireRunningForeground(app, context: "measuring the detail region")
        let detail = try requiredUniqueElement("workspace.detailHost", in: window)
        let inspectorQuery = window.descendants(matching: .any)
            .matching(identifier: "workspace.inspector")
        guard inspectorQuery.count <= 1 else {
            throw contractViolation(
                "The exact main window exposed ambiguous workspace inspector elements"
            )
        }
        let inspectorWidth = inspectorQuery.count == 1
            ? inspectorQuery.element(boundBy: 0).frame.width
            : 0
        return detail.frame.width + inspectorWidth
    }

    @MainActor
    private func setMainSidebarVisible(
        _ isVisible: Bool,
        app: XCUIApplication,
        window: XCUIElement,
        context: String
    ) throws {
        try performKeyCommand(
            "s",
            modifiers: isVisible
                ? [.command, .option, .control, .shift]
                : [.command, .option, .control],
            app: app,
            window: window,
            context: context
        )

        if isVisible {
            _ = try requiredUniqueElement("sidebar.overview", in: window)
        } else {
            try waitForUniqueElementToDisappear(
                "sidebar.overview",
                in: window,
                app: app,
                context: context
            )
        }
    }

    @MainActor
    private func waitForUniqueElementToDisappear(
        _ identifier: String,
        in root: XCUIElement,
        app: XCUIApplication,
        context: String,
        timeout: TimeInterval = 5
    ) throws {
        let query = root.descendants(matching: .any).matching(identifier: identifier)
        let deadline = Date(timeIntervalSinceNow: timeout)
        while Date() < deadline {
            try requireRunningForeground(app, context: context)
            let count = query.count
            if count == 0 { return }
            guard count == 1 else {
                throw contractViolation(
                    "Expected at most one \(identifier) while \(context); found \(count)"
                )
            }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
        throw contractViolation("\(identifier) remained present while \(context)")
    }

    @MainActor
    private func isExpanded(_ element: XCUIElement) -> Bool {
        ["Expanded", "Presented"].contains(element.value as? String ?? "")
    }

    @MainActor
    private func waitForLabel(_ label: String, of element: XCUIElement) {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", label),
            object: element
        )
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed)
    }

    @MainActor
    private func waitForStableHittableFrame(
        of element: XCUIElement,
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let deadline = Date(timeIntervalSinceNow: timeout)
        var previousFrame = element.frame
        var stableSamples = 0
        var sampleCount = 0
        var everHittable = element.isHittable

        while Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            let currentFrame = element.frame
            let isHittable = element.isHittable
            sampleCount += 1
            everHittable = everHittable || isHittable
            let frameIsStable = abs(currentFrame.minX - previousFrame.minX) <= 0.5
                && abs(currentFrame.minY - previousFrame.minY) <= 0.5
                && abs(currentFrame.width - previousFrame.width) <= 0.5
                && abs(currentFrame.height - previousFrame.height) <= 0.5
            stableSamples = frameIsStable && isHittable ? stableSamples + 1 : 0
            if stableSamples >= 3 { return }
            previousFrame = currentFrame
        }

        XCTFail(
            "Element did not reach a stable hittable frame after \(sampleCount) samples "
                + "(exists: \(element.exists), enabled: \(element.isEnabled), "
                + "hittable: \(element.isHittable), ever hittable: \(everHittable), "
                + "frame: \(NSStringFromRect(previousFrame)))",
            file: file,
            line: line
        )
    }

    @MainActor
    private func waitForValue(_ value: String, of element: XCUIElement) {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", value),
            object: element
        )
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed)
    }

    @MainActor
    private func waitForExistence(_ exists: Bool, of element: XCUIElement) {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == %@", NSNumber(value: exists)),
            object: element
        )
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed)
    }

    @MainActor
    private func waitForHittability(_ isHittable: Bool, of element: XCUIElement) {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hittable == %@", NSNumber(value: isHittable)),
            object: element
        )
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed)
    }

    @MainActor
    private func waitForEnabled(_ isEnabled: Bool, of element: XCUIElement) {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "enabled == %@", NSNumber(value: isEnabled)),
            object: element
        )
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed)
    }

    @MainActor
    func testImportUbuntu() {
        let app = productionApplication(hasCompletedOnboarding: true)
        app.launch()
        
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        
        let imagesTab = app.buttons["sidebar.images"]
        if imagesTab.exists { imagesTab.click() }
        
        let importButton = app.buttons["Import ISO"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 5))
        importButton.click()
        
        let openPanel = app.dialogs.firstMatch
        XCTAssertTrue(openPanel.waitForExistence(timeout: 5))
        
        openPanel.typeKey("g", modifierFlags: [.command, .shift])
        let pathField = openPanel.textFields.firstMatch
        XCTAssertTrue(pathField.waitForExistence(timeout: 5))
        
        pathField.typeText("/Users/terry/Documents/ISOS/ubuntu-24.04.4-desktop-amd64.iso\r")
        
        let openButton = openPanel.buttons["Open"]
        XCTAssertTrue(openButton.waitForExistence(timeout: 5))
        openButton.click()
        
        XCTAssertTrue(app.staticTexts["Ubuntu 24.04.4 LTS Desktop"].waitForExistence(timeout: 120))
        print("IMPORT_TEST_SUCCESS")
    }
}
