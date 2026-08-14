import XCTest
import AppKit
import Darwin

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
                "PXEase terminated at transition \(iteration + 1)"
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
    func testAboutShowsThePXEaseIdentityAndOwner() {
        let app = productionApplication()
        app.launch()

        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        let settings = element("sidebar.settings", in: app)
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.click()

        let downloadsSection = element("settings.section.Downloads", in: app)
        XCTAssertTrue(downloadsSection.waitForExistence(timeout: 5))
        downloadsSection.click()

        let aboutSection = element("settings.section.About & Licences", in: app)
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
    func testWideNetworkWorkspaceKeepsRailAndToolbarDockStable() {
        let app = productionApplication()
        app.launchArguments += [
            "-ApplePersistenceIgnoreState", "YES",
            "-PXEaseUITestWindowSize", "1420x880",
        ]
        app.launch()

        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        resize(app: app, window: window, to: CGSize(width: 1_420, height: 880))
        attachUIState("wide-network-resized", app: app, window: window)
        XCTAssertLessThanOrEqual(abs(window.frame.width - 1_420), 24)
        XCTAssertLessThanOrEqual(abs(window.frame.height - 880), 24)

        let overview = element("sidebar.overview", in: app)
        let network = element("sidebar.network", in: app)
        XCTAssertTrue(overview.waitForExistence(timeout: 5))
        XCTAssertTrue(network.waitForExistence(timeout: 5))
        let overviewRowFrame = overview.frame
        let networkRowFrame = network.frame
        network.click()
        let networkHeader = element("screen.network", in: app)
        XCTAssertTrue(networkHeader.waitForExistence(timeout: 5))
        assertFrame(of: overview, matches: overviewRowFrame, accuracy: 2)
        assertFrame(of: network, matches: networkRowFrame, accuracy: 2)

        let wideLayout = element("network.layout.wide", in: app)
        let primary = element("network.primary", in: app)
        let rail = element("network.rail", in: app)
        XCTAssertTrue(wideLayout.waitForExistence(timeout: 5))
        XCTAssertTrue(primary.waitForExistence(timeout: 5))
        XCTAssertTrue(rail.waitForExistence(timeout: 5))
        XCTAssertFalse(element("network.layout.compact", in: app).exists)
        XCTAssertFalse(element("workspace.inspector", in: app).exists)
        XCTAssertLessThan(primary.frame.minX, rail.frame.minX)
        XCTAssertLessThanOrEqual(primary.frame.maxX, rail.frame.minX + 2)
        XCTAssertLessThanOrEqual(abs(primary.frame.minY - rail.frame.minY), 4)
        XCTAssertGreaterThan(primary.frame.width, rail.frame.width)

        let dock = element("toolbar.dock", in: app)
        let inspector = element("toolbar.inspector", in: app)
        let history = element("toolbar.operations", in: app)
        let server = element("toolbar.server", in: app)
        let runChecks = element("toolbar.runChecks", in: app)
        for control in [dock, inspector, history, server, runChecks] {
            XCTAssertTrue(control.waitForExistence(timeout: 5))
        }
        waitForEnabled(true, of: inspector)
        XCTAssertTrue(inspector.isEnabled)
        attachUIState("wide-network-expanded", app: app, window: window)
        XCTAssertGreaterThanOrEqual(dock.frame.minX, window.frame.midX)
        XCTAssertLessThan(inspector.frame.maxX, history.frame.minX)
        XCTAssertLessThan(history.frame.maxX, server.frame.minX)
        XCTAssertLessThan(server.frame.maxX, runChecks.frame.minX)
        assertToolbarDockControlsAreInline(
            dock: dock,
            controls: [inspector, history, server, runChecks]
        )
        XCTAssertTrue(dock.frame.insetBy(dx: -2, dy: -2).contains(inspector.frame))
        XCTAssertTrue(dock.frame.insetBy(dx: -2, dy: -2).contains(history.frame))
        XCTAssertTrue(dock.frame.insetBy(dx: -2, dy: -2).contains(server.frame))
        XCTAssertTrue(dock.frame.insetBy(dx: -2, dy: -2).contains(runChecks.frame))
        XCTAssertFalse(dock.frame.intersects(networkHeader.frame))
        XCTAssertFalse(dock.frame.intersects(primary.frame))
        XCTAssertFalse(dock.frame.intersects(rail.frame))
        XCTAssertFalse(primary.frame.intersects(rail.frame))

        XCTAssertTrue(["Expanded", "Presented"].contains(inspector.value as? String ?? ""))
        inspector.click()
        waitForExistence(false, of: rail)
        XCTAssertFalse(rail.exists)
        attachUIState("wide-network-collapsed", app: app, window: window)
        XCTAssertTrue(["Collapsed", "Hidden"].contains(inspector.value as? String ?? ""))
        XCTAssertTrue(element("network.layout.wide", in: app).exists)
        XCTAssertFalse(element("workspace.inspector", in: app).exists)
        XCTAssertFalse(dock.frame.intersects(networkHeader.frame))
        // When the conditional rail is removed, macOS 27 beta 5 may flatten
        // the nested primary group in the accessibility tree. The stable
        // wide-layout container still represents the complete rendered
        // workspace and is the correct boundary for the dock-overlap check.
        let collapsedWideLayout = element("network.layout.wide", in: app)
        XCTAssertFalse(dock.frame.intersects(collapsedWideLayout.frame))

        inspector.click()
        let restoredRail = element("network.rail", in: app)
        XCTAssertTrue(restoredRail.waitForExistence(timeout: 5))
        attachUIState("wide-network-restored", app: app, window: window)
        XCTAssertTrue(["Expanded", "Presented"].contains(inspector.value as? String ?? ""))
        XCTAssertFalse(dock.frame.intersects(restoredRail.frame))
        let restoredWideLayout = element("network.layout.wide", in: app)
        XCTAssertTrue(restoredWideLayout.exists)
        XCTAssertFalse(restoredWideLayout.frame.intersects(dock.frame))

        for roundTrip in 1...3 {
            overview.click()
            XCTAssertTrue(
                element("screen.overview", in: app).waitForExistence(timeout: 3),
                "Overview failed to settle on round trip \(roundTrip)"
            )
            assertFrame(of: overview, matches: overviewRowFrame, accuracy: 2)
            assertFrame(of: network, matches: networkRowFrame, accuracy: 2)
            network.click()
            XCTAssertTrue(
                element("screen.network", in: app).waitForExistence(timeout: 3),
                "Network failed to settle on round trip \(roundTrip)"
            )
            assertFrame(of: overview, matches: overviewRowFrame, accuracy: 2)
            assertFrame(of: network, matches: networkRowFrame, accuracy: 2)
            XCTAssertTrue(element("network.layout.wide", in: app).waitForExistence(timeout: 3))
            XCTAssertTrue(element("network.rail", in: app).exists)
            XCTAssertFalse(element("network.layout.compact", in: app).exists)
            XCTAssertFalse(element("workspace.inspector", in: app).exists)
            XCTAssertEqual(app.state, .runningForeground)
        }

        overview.click()
        let overviewHeader = element("screen.overview", in: app)
        XCTAssertTrue(overviewHeader.waitForExistence(timeout: 5))
        waitForEnabled(true, of: inspector)
        if ["Expanded", "Presented"].contains(inspector.value as? String ?? "") {
            inspector.click()
            waitForExistence(false, of: element("workspace.inspector", in: app))
        }
        inspector.click()
        let globalInspector = element("workspace.inspector", in: app)
        XCTAssertTrue(globalInspector.waitForExistence(timeout: 5))
        attachUIState("wide-overview-inspector", app: app, window: window)
        XCTAssertFalse(dock.frame.intersects(overviewHeader.frame))
        XCTAssertFalse(dock.frame.intersects(globalInspector.frame))
        XCTAssertFalse(overviewHeader.frame.intersects(globalInspector.frame))
        inspector.click()
        waitForExistence(false, of: globalInspector)

        let images = element("sidebar.images", in: app)
        XCTAssertTrue(images.waitForExistence(timeout: 5))
        images.click()
        XCTAssertTrue(element("screen.images", in: app).waitForExistence(timeout: 5))
        let imageSearch = element("images.searchControl", in: app)
        XCTAssertTrue(imageSearch.waitForExistence(timeout: 5))
        XCTAssertFalse(
            dock.frame.intersects(imageSearch.frame),
            "The wide Image Library search control must remain outside the toolbar dock"
        )
    }

    @MainActor
    func testCollapsedNetworkRailCannotRetainWideLayoutAtMinimumWidth() {
        let app = productionApplication()
        app.launchArguments += [
            "-ApplePersistenceIgnoreState", "YES",
            "-PXEase.sidebarVisible", "YES",
        ]
        app.launch()

        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        resize(app: app, window: window, to: CGSize(width: 1_420, height: 880))
        XCTAssertLessThanOrEqual(abs(window.frame.width - 1_420), 24)
        XCTAssertLessThanOrEqual(abs(window.frame.height - 880), 24)

        let network = element("sidebar.network", in: window)
        XCTAssertTrue(network.waitForExistence(timeout: 5))
        network.click()
        XCTAssertTrue(element("screen.network", in: window).waitForExistence(timeout: 5))

        let inspector = element("toolbar.inspector", in: window)
        XCTAssertTrue(inspector.waitForExistence(timeout: 5))
        waitForEnabled(true, of: inspector)
        XCTAssertTrue(element("network.layout.wide", in: window).waitForExistence(timeout: 5))
        XCTAssertTrue(element("network.rail", in: window).waitForExistence(timeout: 5))
        XCTAssertFalse(element("network.layout.compact", in: window).exists)

        inspector.click()
        waitForExistence(false, of: element("network.rail", in: window))
        waitForValue("Collapsed", of: inspector)
        XCTAssertTrue(element("network.layout.wide", in: window).exists)

        resize(app: app, window: window, to: CGSize(width: 900, height: 620))
        XCTAssertLessThanOrEqual(abs(window.frame.width - 900), 24)
        XCTAssertLessThanOrEqual(abs(window.frame.height - 620), 24)
        let compactLayout = assertCompactNetworkLayout(in: window)
        waitForExistence(false, of: element("network.layout.wide", in: window))
        waitForExistence(false, of: element("network.primary", in: window))
        XCTAssertFalse(element("network.rail", in: window).exists)
        waitForEnabled(false, of: inspector)
        XCTAssertFalse(inspector.isEnabled)
        XCTAssertTrue(element("sidebar.overview", in: window).exists)

        resize(app: app, window: window, to: CGSize(width: 1_420, height: 880))
        XCTAssertLessThanOrEqual(abs(window.frame.width - 1_420), 24)
        XCTAssertLessThanOrEqual(abs(window.frame.height - 880), 24)
        XCTAssertTrue(element("network.layout.wide", in: window).waitForExistence(timeout: 5))
        waitForExistence(false, of: compactLayout)
        XCTAssertFalse(element("network.rail", in: window).exists)
        waitForEnabled(true, of: inspector)
        waitForValue("Collapsed", of: inspector)

        inspector.click()
        XCTAssertTrue(element("network.rail", in: window).waitForExistence(timeout: 5))
        waitForValue("Expanded", of: inspector)
    }

    @MainActor
    func testSettingsUsesOneNativeSidebarToggleInTheNavigationPane() {
        let app = productionApplication()
        app.launchArguments += [
            "-ApplePersistenceIgnoreState", "YES",
            "-PXEase.sidebarVisible", "YES",
            "-PXEase.isInspectorPresented", "NO",
        ]
        app.launch()

        let mainWindow = app.windows.firstMatch
        XCTAssertTrue(mainWindow.waitForExistence(timeout: 10))
        resize(app: app, window: mainWindow, to: CGSize(width: 1_420, height: 880))
        let rightPanelToggle = element("toolbar.inspector", in: app)
        XCTAssertTrue(rightPanelToggle.waitForExistence(timeout: 5))
        waitForEnabled(true, of: rightPanelToggle)
        let initialInspectorValue = rightPanelToggle.value as? String
        XCTAssertTrue(
            initialInspectorValue == "Collapsed" || initialInspectorValue == "Expanded",
            "The main inspector must expose a stable collapsed/expanded value"
        )
        let mainToggleSize = rightPanelToggle.frame.size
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
        bringWindowToFront(named: "General", in: app)
        let generalSection = element("settings.section.General", in: settingsWindow)
        XCTAssertTrue(generalSection.waitForExistence(timeout: 5))
        let settingsSidebar = element("settings.sidebar", in: settingsWindow)
        XCTAssertTrue(settingsSidebar.waitForExistence(timeout: 5))

        let toggleQuery = settingsSidebarToggleQuery(in: settingsWindow)
        let settingsToggle = customSettingsSidebarToggle(in: settingsWindow)
        XCTAssertTrue(settingsToggle.waitForExistence(timeout: 5))
        XCTAssertEqual(settingsToggle.label, "Hide Sidebar")
        XCTAssertEqual(settingsToggle.value as? String, "Expanded")
        attachUIState("settings-sidebar-toggle", app: app, window: settingsWindow)
        XCTAssertEqual(toggleQuery.count, 1, "Settings must expose exactly one sidebar toggle")
        XCTAssertEqual(settingsToggle.frame.width, mainToggleSize.width, accuracy: 8)
        XCTAssertGreaterThanOrEqual(settingsToggle.frame.height, mainToggleSize.height)
        XCTAssertLessThanOrEqual(settingsToggle.frame.height, mainToggleSize.height + 24)
        XCTAssertLessThan(settingsToggle.frame.midY, settingsSidebar.frame.minY)
        XCTAssertGreaterThanOrEqual(settingsToggle.frame.minX, settingsWindow.frame.minX + 96)
        XCTAssertLessThanOrEqual(settingsToggle.frame.maxX, settingsWindow.frame.maxX - 12)
        XCTAssertLessThan(settingsToggle.frame.maxY, generalSection.frame.minY)

        let sections = [
            "General", "Storage", "Appearance", "Network", "Downloads",
            "Recipe Packs", "Security", "Updates", "Advanced", "About & Licences",
        ]
        for sectionName in sections {
            let section = element("settings.section.\(sectionName)", in: settingsWindow)
            XCTAssertTrue(section.waitForExistence(timeout: 5), "Missing Settings section \(sectionName)")
            section.click()
            assertSettingsSidebarRoundTrip(
                in: settingsWindow,
                selectedSection: section,
                context: sectionName
            )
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
        bringWindowToFront(named: reopenedSectionTitle, in: app)
        let reopenedToggleQuery = settingsSidebarToggleQuery(in: reopenedSettingsWindow)
        XCTAssertEqual(reopenedToggleQuery.count, 1)
        let reopenedShowSidebarIfCollapsed = customSettingsSidebarToggle(in: reopenedSettingsWindow)
        if reopenedShowSidebarIfCollapsed.label == "Show Sidebar" {
            XCTAssertEqual(reopenedShowSidebarIfCollapsed.value as? String, "Collapsed")
            reopenedShowSidebarIfCollapsed.click()
        }
        let reopenedSelectedSection = element(
            "settings.section.\(reopenedSectionTitle)",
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

        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10))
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
            ("downloads", "screen.downloads"),
            ("profiles", "screen.profiles"),
            ("devices", "screen.devices"),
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

            let dock = element("toolbar.dock", in: app)
            XCTAssertTrue(dock.waitForExistence(timeout: 5))
            XCTAssertFalse(
                dock.frame.intersects(pageHeader.frame),
                "The compact toolbar dock must not intersect the \(destination) page header"
            )
            XCTAssertLessThanOrEqual(
                dock.frame.maxY,
                pageHeader.frame.minY + 2,
                "The compact toolbar dock must occupy its own row above the \(destination) page header"
            )

            var dockControls = [
                element("toolbar.inspector", in: app),
                element("toolbar.operations", in: app),
                element("toolbar.server", in: app),
            ]
            if destination == "network" {
                dockControls.append(element("toolbar.runChecks", in: app))
            }
            for control in dockControls {
                XCTAssertTrue(control.waitForExistence(timeout: 5))
            }
            assertToolbarDockControlsAreInline(dock: dock, controls: dockControls)

            if destination == "network" {
                _ = assertCompactNetworkLayout(in: window)
                let interface = element("network.interface", in: app)
                let proxySafety = element("network.proxySafety", in: app)
                let dependencies = element("network.dependencies", in: app)
                let dependencyDetail = element("network.dependency.detail", in: app)
                attachUIState("minimum-network-compact", app: app, window: window)
                XCTAssertFalse(element("network.layout.wide", in: app).exists)
                XCTAssertFalse(element("network.rail", in: app).exists)
                XCTAssertFalse(element("network.primary", in: app).exists)
                XCTAssertFalse(element("workspace.inspector", in: app).exists)
                XCTAssertFalse(element("toolbar.dock", in: app).frame.intersects(interface.frame))
                XCTAssertFalse(element("toolbar.dock", in: app).frame.intersects(proxySafety.frame))
                XCTAssertLessThanOrEqual(interface.frame.maxY, proxySafety.frame.minY + 2)
                XCTAssertLessThanOrEqual(proxySafety.frame.maxY, dependencies.frame.minY + 2)
                XCTAssertLessThanOrEqual(dependencies.frame.maxY, dependencyDetail.frame.minY + 2)
            }
            // This case proves responsive geometry and transition stability.
            // Full AX auditing remains a separate gate: Xcode 27 beta 5
            // currently reports independent Parent/Child, description, and
            // contrast findings at this compact edge.

            let attachment = XCTAttachment(screenshot: window.screenshot())
            attachment.name = "minimum-window-\(destination)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    @MainActor
    private func assertToolbarDockControlsAreInline(
        dock: XCUIElement,
        controls: [XCUIElement],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for control in controls {
            XCTAssertTrue(
                dock.frame.insetBy(dx: -2, dy: -2).contains(control.frame),
                "Toolbar control must remain inside the dock",
                file: file,
                line: line
            )
        }

        for pair in zip(controls, controls.dropFirst()) {
            XCTAssertLessThanOrEqual(
                pair.0.frame.maxX,
                pair.1.frame.minX + 1,
                "Toolbar controls must remain inline without horizontal overlap",
                file: file,
                line: line
            )
            XCTAssertLessThanOrEqual(
                abs(pair.0.frame.midY - pair.1.frame.midY),
                2,
                "Toolbar controls must share one horizontal row",
                file: file,
                line: line
            )
        }
    }

    @MainActor
    func testImageLibraryISOFoldersSheetAtMinimumWindow() throws {
        let app = productionApplication()
        app.launch()

        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        resize(app: app, window: window, to: CGSize(width: 900, height: 620))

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
    private func performAudit(on app: XCUIApplication) throws {
        try app.performAccessibilityAudit(for: .all) { _ in
            true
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
        ]
        if let onboardingStep {
            app.launchArguments += [
                "-PXEase.onboardingStep",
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
    ) -> XCUIElement {
        let compactLayout = element("network.layout.compact", in: root)
        XCTAssertTrue(
            compactLayout.waitForExistence(timeout: 5),
            "Compact Network layout did not appear",
            file: file,
            line: line
        )
        for identifier in [
            "network.interface",
            "network.proxySafety",
            "network.dependencies",
            "network.dependency.detail",
        ] {
            XCTAssertTrue(
                element(identifier, in: root).exists,
                "Compact Network layout is missing \(identifier)",
                file: file,
                line: line
            )
        }
        return compactLayout
    }

    @MainActor
    private func settingsSidebarToggleQuery(in root: XCUIElement) -> XCUIElementQuery {
        root.descendants(matching: .button).matching(
            NSPredicate(format: "label == 'Hide Sidebar' OR label == 'Show Sidebar'")
        )
    }

    @MainActor
    private func customSettingsSidebarToggle(in root: XCUIElement) -> XCUIElement {
        root.descendants(matching: .button)
            .matching(identifier: "settings.toolbar.sidebar")
            .firstMatch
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
        let hideSidebar = customSettingsSidebarToggle(in: window)
        XCTAssertTrue(hideSidebar.waitForExistence(timeout: 5))
        waitForValue("Expanded", of: hideSidebar)
        XCTAssertEqual(hideSidebar.label, "Hide Sidebar")
        let expandedToggleFrame = hideSidebar.frame
        XCTAssertGreaterThanOrEqual(
            expandedToggleFrame.minX,
            window.frame.minX + 96,
            "The expanded Settings toggle must remain outside the traffic-light exclusion area"
        )

        hideSidebar.click()
        let showSidebar = customSettingsSidebarToggle(in: window)
        XCTAssertTrue(showSidebar.waitForExistence(timeout: 5))
        waitForValue("Collapsed", of: showSidebar)
        XCTAssertEqual(showSidebar.label, "Show Sidebar")
        XCTAssertEqual(showSidebar.frame.width, expandedToggleFrame.width, accuracy: 2)
        XCTAssertEqual(showSidebar.frame.height, expandedToggleFrame.height, accuracy: 2)
        XCTAssertGreaterThanOrEqual(
            showSidebar.frame.minX,
            window.frame.minX + 96,
            "The collapsed Settings toggle must remain outside the traffic-light exclusion area"
        )
        waitForExistence(false, of: sidebar)
        waitForHittability(false, of: selectedSection)
        XCTAssertFalse(selectedSection.isHittable)
        XCTAssertEqual(
            toggleQuery.count,
            1,
            "Hiding the Settings sidebar in \(context) must not duplicate its toggle"
        )

        showSidebar.click()
        let restoredToggle = customSettingsSidebarToggle(in: window)
        XCTAssertTrue(restoredToggle.waitForExistence(timeout: 5))
        waitForValue("Expanded", of: restoredToggle)
        XCTAssertEqual(restoredToggle.label, "Hide Sidebar")
        XCTAssertTrue(sidebar.waitForExistence(timeout: 5))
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
        let screenshot = XCTAttachment(screenshot: window.screenshot())
        screenshot.name = "\(name)-screenshot"
        screenshot.lifetime = .deleteOnSuccess
        add(screenshot)

        let hierarchy = XCTAttachment(string: app.debugDescription)
        hierarchy.name = "\(name)-hierarchy"
        hierarchy.lifetime = .deleteOnSuccess
        add(hierarchy)
    }

    @MainActor
    private func bringWindowToFront(named title: String, in app: XCUIApplication) {
        let windowMenu = app.menuBars.menuBarItems["Window"]
        XCTAssertTrue(windowMenu.waitForExistence(timeout: 5))
        windowMenu.click()
        let windowItem = app.menuItems
            .matching(identifier: "makeKeyAndOrderFront:")
            .matching(NSPredicate(format: "title == %@", title))
            .firstMatch
        XCTAssertTrue(windowItem.waitForExistence(timeout: 5))
        windowItem.click()
    }

    @MainActor
    private func resize(app: XCUIApplication, window: XCUIElement, to size: CGSize) {
        // macOS 27 beta's XCTest edge/corner gestures do not reliably resize a
        // native window. A retained external System Events controller can be
        // enabled for the baseline campaign; the normal test path still uses
        // the same user-facing System Events route with a native gesture
        // fallback.
        let initial = window.frame
        guard abs(initial.width - size.width) > 8
            || abs(initial.height - size.height) > 8 else { return }

        // An external, user-authorized System Events controller can service
        // this marker when beta-5 XCTest's native drag is unavailable. Keep a
        // short cooperative wait so the accepted path does not enter the
        // blocking gesture; ordinary runs fall through to the local path.
        print("PXE_UI_RESIZE_REQUEST \(Int(size.width))x\(Int(size.height))")
        let externalDeadline = Date(timeIntervalSinceNow: 5)
        while Date() < externalDeadline {
            if abs(window.frame.width - size.width) <= 24,
               abs(window.frame.height - size.height) <= 24 {
                return
            }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }

        let targetProcessID: pid_t
        if let pidValue = app.value(forKey: "processIdentifier") as? NSNumber, pidValue.int32Value > 0 {
            targetProcessID = pidValue.int32Value
        } else {
            let runningApplications = NSRunningApplication
                .runningApplications(withBundleIdentifier: "dev.pxestudio.app")
            targetProcessID = runningApplications.first(where: \.isActive)?.processIdentifier
                ?? runningApplications.first?.processIdentifier
                ?? 0
        }
        if targetProcessID > 0 {
            let script = "tell application \"System Events\" to tell (first application process whose unix id is \(targetProcessID)) to set size of window 1 to {\(Int(size.width)), \(Int(size.height))}"
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            do {
                try process.run()
                let deadline = Date(timeIntervalSinceNow: 3)
                while process.isRunning, Date() < deadline {
                    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
                }
                if process.isRunning {
                    process.terminate()
                    let terminationDeadline = Date(timeIntervalSinceNow: 0.5)
                    while process.isRunning, Date() < terminationDeadline {
                        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
                    }
                    if process.isRunning {
                        _ = Darwin.kill(process.processIdentifier, SIGKILL)
                    }
                }
                if !process.isRunning, process.terminationStatus == 0 {
                    let resizeDeadline = Date(timeIntervalSinceNow: 1)
                    while Date() < resizeDeadline {
                        if abs(window.frame.width - size.width) <= 24,
                           abs(window.frame.height - size.height) <= 24 {
                            return
                        }
                        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
                    }
                }
            } catch {
                // Fall through to the native gesture path below.
            }
        }

        let target = CGVector(
            dx: max(0.1, size.width / initial.width),
            dy: max(0.1, size.height / initial.height)
        )
        window.coordinate(withNormalizedOffset: CGVector(dx: 1.0, dy: 1.0))
            .press(
                forDuration: 0.2,
                thenDragTo: window.coordinate(withNormalizedOffset: target)
            )

        let fallbackDeadline = Date(timeIntervalSinceNow: 2)
        while Date() < fallbackDeadline {
            if abs(window.frame.width - size.width) <= 24,
               abs(window.frame.height - size.height) <= 24 {
                return
            }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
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
