import Synchronization
import XCTest
import AppKit
import ApplicationServices

final class ProductionLaunchUITests: XCTestCase {
    private struct UIAutomationContractViolation: Error {
        let message: String
    }

    private struct DisposableSourceFolderFixture {
        let root: URL
        let appDataRoot: URL
        let sourceFolder: URL
        let isoURL: URL
    }

    private struct DiskImageAssociation {
        let imagePath: String
        let wholeDiskDeviceEntry: String
    }

    private struct XcodeScrollEdgeContrastContract {
        let identifier: String
        let value: String
        let surface: String
        let attachmentName: String
    }

    private struct XcodeUnattributedContrastContract {
        let text: String
        let markerIdentifier: String
        let surface: String
        let attachmentName: String
    }

    private struct XcodeUnattributedContrastObservation {
        let contract: XcodeUnattributedContrastContract
        let surfaceFrame: CGRect
        let witnessFrame: CGRect
        let witnessLabel: String
        let witnessValue: String
        let markerFrame: CGRect
        let surfaceHierarchy: String
        let screenshot: XCUIScreenshot
    }

    private static let uiTestWindowCommandTokenArgument = "-PXEaseUITestWindowCommandToken"
    private static let uiTestDisplayIDArgument = "-PXEaseUITestDisplayID"
    private static let mainWindowIdentifier = "dev.pxestudio.main"
    private static let mainWorkspaceIdentifier = "workspace.root"
    private static let uiTestWindowCommandNotificationPrefix =
        "dev.pxestudio.ui-test.window-command."
    private static let uiTestAppearanceArgument = "-PXEaseUITestAppearance"
    private static let appIconVariants = ["aurora", "glacier", "prism", "midnight", "pearl", "ember"]
    private static let appIconChoiceIdentifierPrefix = "settings.appearance.appIcon."
    private static let uiTestAccessibilityArgument = "-PXEaseUITestAccessibility"
    private static let uiTestInspectorPresentedArgument = "-PXEaseUITestInspectorPresented"
    private static let uiTestAllowsOnboardingArgument = "-PXEaseUITestAllowsOnboarding"
    private static let sourceActionableAuditTypes: XCUIAccessibilityAuditType = [
        .contrast,
        .elementDetection,
        .hitRegion,
        .action,
    ]
    private static let xcodeScrollEdgeContrastContracts = [
        XcodeScrollEdgeContrastContract(
            identifier: "overview.testBoot",
            value: "Local test client",
            surface: "Overview",
            attachmentName: "accessibility-audit-xcode27-overview-scroll-edge-contrast-open"
        ),
        XcodeScrollEdgeContrastContract(
            identifier: "downloads.recipeHint.org.pxestudio.debian.stable",
            value: "Recipe hint: org.pxestudio.debian.stable",
            surface: "Downloads",
            attachmentName: "accessibility-audit-xcode27-downloads-scroll-edge-contrast-open"
        ),
        XcodeScrollEdgeContrastContract(
            identifier: "profiles.activeClientMenu.title",
            value: "Active client menu",
            surface: "Boot Profiles",
            attachmentName: "accessibility-audit-xcode27-profiles-scroll-edge-contrast-open"
        ),
    ]
    private static let operationsUnattributedContrastContract =
        XcodeUnattributedContrastContract(
            text: "Durable imports, downloads, catalog operations, and app requests appear here.",
            markerIdentifier: "operations.done",
            surface: "Operations sheet",
            attachmentName: "accessibility-audit-xcode27-operations-unattributed-contrast-open"
        )
    private let uiTestWindowCommandToken = UUID().uuidString
    private var uiTestDisplayID: CGDirectDisplayID = 0

    override func setUpWithError() throws {
        try super.setUpWithError()
        continueAfterFailure = false
        uiTestDisplayID = try Self.uniqueActiveBuiltInDisplayID()
    }

    private static func uniqueActiveBuiltInDisplayID() throws -> CGDirectDisplayID {
        var displayCount: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &displayCount) == .success,
              displayCount > 0 else {
            throw UIAutomationContractViolation(
                message: "CoreGraphics did not expose an active display before UI launch"
            )
        }
        var displayIDs = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        guard CGGetActiveDisplayList(displayCount, &displayIDs, &displayCount) == .success else {
            throw UIAutomationContractViolation(
                message: "CoreGraphics could not enumerate active displays before UI launch"
            )
        }
        let builtInDisplayIDs = displayIDs.prefix(Int(displayCount)).filter {
            CGDisplayIsBuiltin($0) != 0
        }
        guard builtInDisplayIDs.count == 1, let displayID = builtInDisplayIDs.first else {
            throw UIAutomationContractViolation(
                message: "UI automation requires exactly one active built-in display; found \(builtInDisplayIDs.count)"
            )
        }
        return displayID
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
        defer { app.terminate() }

        let window = try exactMainWindow(in: app)
        let sheet = try requiredUniqueOnboardingSheet(step: 0, in: window)
        let step = try requiredUniqueElement("onboarding.step.0", in: sheet)
        XCTAssertTrue(sheet.frame.contains(step.frame))
        _ = try requiredUniqueElement("onboarding.continue", in: sheet)
        // AX Parent/Child and sufficient-description remain separately OPEN
        // platform audits. Keep this lane source-actionable and sheet-scoped.
        try performAudit(
            on: app,
            types: Self.sourceActionableAuditTypes,
            visibleFrame: sheet.frame,
            activeRoot: sheet
        )
    }

    @MainActor
    func testOnboardingPostponeResumesAtLastStep() throws {
        let app = productionApplication(hasCompletedOnboarding: false, onboardingStep: 0)
        app.launch()

        let window = try exactMainWindow(in: app)
        let initialSheet = try requiredUniqueOnboardingSheet(step: 0, in: window)
        _ = try requiredUniqueElement("onboarding.step.0", in: initialSheet)
        let continueButton = try requiredUniqueElement("onboarding.continue", in: initialSheet)
        try waitForStableHittableFrame(of: continueButton)
        try requireRunningForeground(app, context: "advancing onboarding to step 1")
        continueButton.click()
        try requireRunningForeground(app, context: "after advancing onboarding to step 1")
        let stepOneSheet = try requiredUniqueOnboardingSheet(step: 1, in: window)
        _ = try requiredUniqueElement("onboarding.step.1", in: stepOneSheet)
        let postpone = try requiredUniqueElement("onboarding.postpone", in: stepOneSheet)
        try waitForStableHittableFrame(of: postpone)
        postpone.click()
        guard stepOneSheet.waitForNonExistence(timeout: 2) else {
            throw contractViolation("Onboarding remained visible after Postpone")
        }

        let images = try requiredUniqueElement("sidebar.images", in: window)
        try waitForStableHittableFrame(of: images)
        try requireRunningForeground(app, context: "opening Images after postponing onboarding")
        images.click()
        try requireRunningForeground(app, context: "after opening Images")
        _ = try requiredUniqueElement("screen.images", in: window)
        XCTAssertFalse(element("onboarding.step.1", in: window).exists)

        app.terminate()

        let relaunched = productionApplication(
            hasCompletedOnboarding: false,
            onboardingStep: nil
        )
        relaunched.launch()
        defer { relaunched.terminate() }
        let relaunchedWindow = try exactMainWindow(in: relaunched)
        let resumedSheet = try requiredUniqueOnboardingSheet(step: 1, in: relaunchedWindow)
        _ = try requiredUniqueElement(
            "onboarding.step.1",
            in: resumedSheet
        )
    }

    @MainActor
    func testEveryOnboardingStepKeepsOneScrollableViewportAndFixedFooter() throws {
        let app = productionApplication(hasCompletedOnboarding: false, onboardingStep: 8)
        app.launch()
        defer { app.terminate() }

        let window = try exactMainWindow(in: app)

        for step in stride(from: 8, through: 0, by: -1) {
            let sheet = try requiredUniqueOnboardingSheet(step: step, in: window)
            let stepContainer = try requiredUniqueElement(
                "onboarding.step.\(step)",
                in: sheet
            )
            let progress = try requiredUniqueElement("onboarding.progress", in: stepContainer)
            let content = try requiredUniqueElement("onboarding.content", in: stepContainer)
            let footer = try requiredUniqueElement("onboarding.footer", in: stepContainer)
            let scrollViews = stepContainer.descendants(matching: .scrollView)

            XCTAssertEqual(scrollViews.count, 1)
            XCTAssertLessThanOrEqual(progress.frame.maxY, content.frame.minY + 2)
            XCTAssertLessThanOrEqual(content.frame.maxY, footer.frame.minY + 2)

            if step == 4 {
                _ = try requiredUniqueElement("onboarding.addSourceFolder", in: stepContainer)
                _ = try requiredUniqueElement(
                    "onboarding.librarySources.optionality",
                    in: stepContainer
                )
                let footerFrame = footer.frame
                scrollViews.element(boundBy: 0).swipeUp()
                XCTAssertLessThanOrEqual(abs(footer.frame.minY - footerFrame.minY), 2)
            }

            try performAudit(
                on: app,
                types: Self.sourceActionableAuditTypes,
                visibleFrame: sheet.frame,
                activeRoot: sheet
            )

            if step > 0 {
                let back = try requiredUniqueElement("onboarding.back", in: sheet)
                try waitForStableHittableFrame(of: back)
                try requireRunningForeground(app, context: "moving onboarding back from step \(step)")
                back.click()
                try requireRunningForeground(app, context: "after moving onboarding back from step \(step)")
            }
        }
    }

    @MainActor
    func testCoreControlRoomAccessibility() throws {
        let app = productionApplication()
        app.launch()
        defer { app.terminate() }

        let window = try exactMainWindow(in: app)
        try bringWindowToFront(window, app: app, context: "focusing the main window")
        // macOS 27 currently reports an app-wide Parent/Child mismatch without
        // identifying any element, while sufficientElementDescription audits
        // the unlabeled outer NavigationSplitView column that SwiftUI does not
        // expose for source-level labeling. Preserve both as separate OPEN
        // diagnostic bundles; cover the source-actionable public categories on
        // every IPXease route instead.
        let destinations = [
            ("overview", "sidebar.overview", "screen.overview"),
            ("images", "sidebar.images", "screen.images"),
            ("drivers", "sidebar.drivers", "screen.drivers"),
            ("downloads", "sidebar.downloads", "screen.downloads"),
            ("profiles", "sidebar.profiles", "screen.profiles"),
            ("deployments", "sidebar.devices", "screen.deployments"),
            ("network", "sidebar.network", "screen.network"),
            ("activity", "sidebar.activity", "screen.activity"),
            ("diagnostics", "sidebar.diagnostics", "screen.diagnostics"),
        ]

        for (destination, sidebar, screen) in destinations {
            var provenNativeMenuButtonIdentifiers: Set<String> = []
            var provenNativePopUpButtonIdentifiers: Set<String> = []
            var disabledNativePopUpButtonIdentifiers: Set<String> = []
            try clickSidebarDestination(
                sidebar,
                app: app,
                window: window,
                context: "opening \(destination) for the accessibility audit",
                scrollIfNeeded: true
            )
            _ = try requiredUniqueElement(
                screen,
                in: window,
                message: "Missing unique screen marker \(screen)"
            )
            attachUIState(
                "accessibility-\(destination)",
                app: app,
                window: window
            )
            if destination == "images" {
                try proveCompactPopover(
                    "images.view.compact",
                    exposes: "images.view.compact.popover",
                    app: app,
                    window: window
                )
                try proveCompactPopover(
                    "images.manage.compact",
                    exposes: "images.manage.compact.popover",
                    app: app,
                    window: window
                )
            }
            if destination == "profiles" {
                provenNativeMenuButtonIdentifiers = try proveProfileMenuButtonActions(
                    app: app,
                    window: window
                )
            }
            if destination == "network" {
                let interfacePicker = try requiredUniqueElement(
                    "network.interface.picker",
                    in: window
                )
                if interfacePicker.isEnabled {
                    try proveNativeMenuControlAction(
                        "network.interface.picker",
                        expectedType: .popUpButton,
                        app: app,
                        window: window
                    )
                    provenNativePopUpButtonIdentifiers.insert("network.interface.picker")
                } else {
                    disabledNativePopUpButtonIdentifiers.insert("network.interface.picker")
                }
            }
            try performAudit(
                on: app,
                types: Self.sourceActionableAuditTypes,
                visibleFrame: window.frame,
                provenNativeMenuButtonIdentifiers: provenNativeMenuButtonIdentifiers,
                provenNativePopUpButtonIdentifiers: provenNativePopUpButtonIdentifiers,
                disabledNativePopUpButtonIdentifiers: disabledNativePopUpButtonIdentifiers
            )
        }

        let operations = try requiredUniqueElement("toolbar.operations", in: window)
        try waitForStableHittableFrame(of: operations)
        operations.click()
        let operationsSheets = window.descendants(matching: .sheet)
        guard operationsSheets.count == 1 else {
            throw contractViolation(
                "Expected exactly one Operations sheet in the exact main window; found \(operationsSheets.count)"
            )
        }
        let operationsSheet = operationsSheets.element(boundBy: 0)
        _ = try requiredUniqueElement("operations.done", in: operationsSheet)
        let operationsContrastObservation = try observeUnattributedContrastContract(
            Self.operationsUnattributedContrastContract,
            in: operationsSheet
        )
        try performAudit(
            on: app,
            types: Self.sourceActionableAuditTypes,
            visibleFrame: operationsSheet.frame,
            activeRoot: operationsSheet,
            unattributedContrastObservation: operationsContrastObservation
        )
        try requiredUniqueElement("operations.done", in: window).click()
        try requireRunningForeground(app, context: "closing Operations after the accessibility audit")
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
            // Drive the app's typed Navigate commands through the exact bound
            // window. A pointer selection can trigger a macOS 27 beta
            // NavigationSplitView focus/layout blanking path when the hosted
            // inspector is open; each transition still receives exactly one
            // user-equivalent command with no retry.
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
                "IPXease terminated at transition \(iteration + 1)"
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
                waitForEnabled(true, of: inspector)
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
    func testAboutShowsTheIPXeaseIdentityAndOwner() {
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
        XCTAssertEqual(element("settings.about.name", in: app).value as? String, "IPXease")
        XCTAssertTrue(element("settings.about.version", in: app).exists)
        let profile = element("settings.about.github", in: app)
        XCTAssertTrue(profile.exists)
        XCTAssertEqual(profile.label, "T-J-X on GitHub")
        XCTAssertTrue(element("settings.about.made", in: app).exists)
    }

    @MainActor
    func testAccountSettingsExposeLocalWorkspaceWithoutDeadEndActions() throws {
        let app = productionApplication()
        app.launchArguments += [
            "-ApplePersistenceIgnoreState", "YES",
            "-PXEaseUITestWindowSize", "1420x880",
        ]
        app.launch()

        let mainWindow = try exactMainWindow(in: app)
        let settingsButton = try requiredUniqueElement("sidebar.settings", in: mainWindow)
        try waitForStableHittableFrame(of: settingsButton)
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
        try waitForStableHittableFrame(of: accountSection)
        accountSection.click()
        _ = try requiredUniqueElement("settings.account.connection", in: settingsWindow)
        _ = try requiredUniqueElement("settings.account.service", in: settingsWindow)
        _ = try requiredUniqueElement("settings.account.localWorkspace", in: settingsWindow)
        for identifier in ["settings.account.openLibrarySettings", "settings.account.openNetworkSettings"] {
            let action = try requiredUniqueElement(identifier, in: settingsWindow)
            XCTAssertTrue(action.isEnabled)
        }
        for suffix in ["signIn.google", "signIn.apple", "signIn.email", "purchase.recognize",
                       "entitlement.refresh", "licence.activate", "plans.view", "plan.change",
                       "subscription.manage", "subscription.cancel"] {
            XCTAssertFalse(element("settings.account.\(suffix)", in: settingsWindow).exists)
        }
        let librarySettings = try requiredUniqueElement("settings.account.openLibrarySettings", in: settingsWindow)
        try waitForStableHittableFrame(of: librarySettings)
        librarySettings.click()
        XCTAssertTrue(settingsWindow.staticTexts["Managed library"].waitForExistence(timeout: 5))
        attachUIState("account-local-workspace", app: app, window: settingsWindow)
    }

    @MainActor
    func testSettingsSetupAssistantReusesExistingMainWindow() throws {
        let app = revampControlApplication(windowSize: "900x620")
        // Exercise the real onboarding presenter in the private test lane,
        // without changing the normal launch baseline or adding fixture data.
        app.launchArguments += [Self.uiTestAllowsOnboardingArgument, "true"]
        let preferenceDomain = "dev.pxestudio.app"
        let preferences = try XCTUnwrap(UserDefaults(suiteName: preferenceDomain))
        let onboardingKeys = [
            "PXEase.hasCompletedOnboarding", "PXEase.onboardingStep",
            "PXEStudio.hasCompletedOnboarding", "PXEStudio.onboardingStep",
        ]
        let savedDomain = preferences.persistentDomain(forName: preferenceDomain) ?? [:]
        defer {
            app.terminate()
            // Settings restarts onboarding through AppStorage. Restore only
            // those exact keys, including absent values, after the app exits.
            for key in onboardingKeys {
                if let value = savedDomain[key] { preferences.set(value, forKey: key) }
                else { preferences.removeObject(forKey: key) }
            }
            XCTAssertTrue(preferences.synchronize(), "Could not restore the onboarding preference baseline")
        }
        preferences.set(true, forKey: "PXEase.hasCompletedOnboarding")
        preferences.set(0, forKey: "PXEase.onboardingStep")
        guard preferences.synchronize() else {
            throw contractViolation("Could not establish the completed onboarding baseline")
        }
        app.launch()
        let pid = try pass11ControlPID(app)
        let originalWindow = try exactMainWindow(in: app)
        let originalFrame = originalWindow.frame

        // Repeat the Settings handoff: it must focus the existing workspace,
        // even when SwiftUI has rewritten its native window identifier.
        for attempt in 0..<2 {
            let window = try exactMainWindow(in: app)
            try pass11ControlClick("sidebar.settings", in: window, app: app, pid: pid)
            let settings = try requiredUniqueWindow("com_apple_SwiftUI_Settings_window", in: app)
            try pass11ControlClick("settings.section.aiFeatures", in: settings, app: app, pid: pid)
            try pass11ControlClick("settings.aiFeatures.openSetupAssistant", in: settings, app: app, pid: pid)
            try pass11Wait(app, pid: pid, context: "opening the assistant in the existing workspace") {
                self.element("setupAssistant.cancel", in: app).exists
            }
            XCTAssertEqual(app.windows.containing(.any, identifier: Self.mainWorkspaceIdentifier).count, 1,
                           "Settings must reuse the workspace rather than create another WindowGroup window")
            let reusedWindow = try exactMainWindow(in: app)
            XCTAssertEqual(reusedWindow.frame, originalFrame)
            let assistant = try pass11Sheet(containing: "setupAssistant.cancel", in: reusedWindow,
                                            app: app, pid: pid)
            XCTAssertEqual(reusedWindow.descendants(matching: .sheet).count, 1)
            attachUIState("settings-assistant-reuses-workspace-\(attempt)", app: app, window: reusedWindow)
            try pass11ControlClick("setupAssistant.cancel", in: assistant, app: app, pid: pid)
            try pass11Wait(app, pid: pid, context: "cancelling the Settings assistant handoff") { !assistant.exists }
        }

        let settings = try pass11OpenSettings(app, main: originalWindow, pid: pid)
        try pass11ControlClick("settings.section.advanced", in: settings, app: app, pid: pid)
        XCTAssertFalse(element("settings.advancedMode", in: settings).exists,
                       "Advanced Settings must expose functional controls rather than a preference with no behavior")
        try pass11ControlClick(XCUIIdentifierCloseWindow, in: originalWindow, app: app, pid: pid)
        try pass11Wait(app, pid: pid, context: "leaving Settings open without a main workspace") {
            app.windows.containing(.any, identifier: Self.mainWorkspaceIdentifier).count == 0
                && settings.exists
        }
        try pass11ControlClick("settings.onboarding.show", in: settings, app: app, pid: pid)
        try pass11Wait(app, pid: pid, context: "opening onboarding after the main workspace closed") {
            app.windows.containing(.any, identifier: Self.mainWorkspaceIdentifier).count == 1
                && self.element("onboarding.postpone", in: app).exists
        }
        let reopenedWorkspace = try exactMainWindow(in: app)
        let onboarding = try pass11Sheet(containing: "onboarding.postpone", in: reopenedWorkspace,
                                         app: app, pid: pid)
        XCTAssertEqual(reopenedWorkspace.descendants(matching: .sheet).count, 1)
        XCTAssertTrue(settings.exists, "Opening onboarding must preserve the Settings window")
        attachUIState("settings-onboarding-reopens-closed-workspace", app: app, window: reopenedWorkspace)
        try pass11ControlClick("onboarding.postpone", in: onboarding, app: app, pid: pid)
        try pass11Wait(app, pid: pid, context: "postponing the Settings onboarding handoff") { !onboarding.exists }
        XCTAssertEqual(app.windows.containing(.any, identifier: Self.mainWorkspaceIdentifier).count, 1)
    }

    @MainActor
    func testAIFeaturesSettingsExposesOneAccessibleOnDeviceAdvisoryToggle() throws {
        let app = productionApplication()
        app.launchArguments += [
            "-ApplePersistenceIgnoreState", "YES",
            "-PXEaseUITestWindowSize", "1420x880",
        ]
        app.launch()

        let mainWindow = try exactMainWindow(in: app)
        let settingsButton = try requiredUniqueElement("sidebar.settings", in: mainWindow)
        try waitForStableHittableFrame(of: settingsButton)
        settingsButton.click()
        let settingsWindow = try requiredUniqueWindow(
            "com_apple_SwiftUI_Settings_window",
            in: app
        )
        let aiFeaturesSection = try requiredUniqueElement(
            "settings.section.aiFeatures",
            in: settingsWindow
        )
        try waitForStableHittableFrame(of: aiFeaturesSection)
        aiFeaturesSection.click()

        let toggle = try requiredUniqueElement(
            "settings.aiFeatures.gemmaAssistance",
            in: settingsWindow
        )
        XCTAssertEqual(toggle.label, "AI-assisted media recognition")
        let initialRawToggleValue = toggle.value
        guard let initialToggleState = nativeToggleState(from: initialRawToggleValue) else {
            throw contractViolation(
                "The Gemma preference exposed a non-native accessibility value: "
                    + "\(String(describing: initialRawToggleValue))"
            )
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        let settledRawToggleValue = toggle.value
        guard let settledToggleState = nativeToggleState(from: settledRawToggleValue) else {
            throw contractViolation(
                "The settled Gemma preference exposed a non-native accessibility value: "
                    + "\(String(describing: settledRawToggleValue))"
            )
        }
        XCTAssertEqual(
            settledToggleState,
            initialToggleState,
            "The Gemma preference accessibility value must remain stable without interaction"
        )
        XCTAssertEqual(
            settingsWindow.descendants(matching: .any)
                .matching(identifier: "settings.aiFeatures.gemmaAssistance").count,
            1,
            "AI features must contain exactly one Gemma preference toggle"
        )

        let status = try requiredUniqueElement(
            "settings.aiFeatures.modelStatus",
            in: settingsWindow
        )
        let allowedModelStatuses = [
            "Turning on…",
            "Turning off…",
            "Available · On-device",
            "Available · Off",
            "Model unavailable",
            "Model incompatible",
            "Status unavailable",
            "Service status unavailable",
            "Preference not confirmed",
            "Off not confirmed",
            "On not confirmed",
            "Off · Model not checked",
            "On · Model not checked",
        ]
        let modelStatusPrefix = "Local model status: "
        guard status.label.hasPrefix(modelStatusPrefix),
              allowedModelStatuses.contains(String(status.label.dropFirst(modelStatusPrefix.count)))
        else {
            attachUIState("ai-features-model-status-ax", app: app, window: settingsWindow)
            throw contractViolation(
                "The model status must be explicit rather than implying availability; "
                    + "observed label \(status.label); element: \(status.debugDescription)"
            )
        }
        _ = try requiredUniqueElement(
            "settings.aiFeatures.modelStatusDetail",
            in: settingsWindow
        )
        XCTAssertTrue(settingsWindow.staticTexts["Private, on-device suggestions"].exists)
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
        server.hover()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.35))
        attachUIState("wide-network-server-native-glass-hover", app: app, window: window)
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
            try clickSidebarDestination(
                "sidebar.overview",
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

            try clickSidebarDestination(
                "sidebar.network",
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

        try clickSidebarDestination(
            "sidebar.overview",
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

        try clickSidebarDestination(
            "sidebar.images",
            app: app,
            window: window,
            context: "opening Image Library"
        )
        attachUIState("wide-image-library-after-selection", app: app, window: window)
        _ = try requiredUniqueElement("screen.images", in: window)
        let imageSearch = try requiredUniqueElement("images.searchControl", in: window)
        for control in [operations, server, inspector] {
            XCTAssertFalse(
                control.frame.intersects(imageSearch.frame),
                "The wide Image Library search control must remain outside native window chrome"
            )
        }

        let compactView = try requiredUniqueElement("images.view.compact", in: window)
        try waitForStableHittableFrame(of: compactView)
        try requireRunningForeground(app, context: "opening Image Library view options")
        compactView.click()
        try requireRunningForeground(app, context: "after opening Image Library view options")
        let viewPopover = try requiredUniqueElement(
            "images.view.compact.popover",
            in: app
        )
        // SwiftUI exposes the popover marker and its Picker as sibling AX
        // nodes on macOS 27. Bind both through the exact launched app and
        // require uniqueness instead of inventing a parent/child relation.
        let layoutControl = try requiredUniqueElement("images.layout", in: app)
        let gridOptionQuery = layoutControl.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@", "Grid")
        )
        let gridOptionDeadline = Date(timeIntervalSinceNow: 2)
        var gridOptionCount = gridOptionQuery.count
        while gridOptionCount == 0, Date() < gridOptionDeadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            try requireRunningForeground(app, context: "waiting for the Grid layout option")
            gridOptionCount = gridOptionQuery.count
        }
        guard gridOptionCount == 1 else {
            throw contractViolation(
                "Image Library view options must expose exactly one Grid choice; found \(gridOptionCount)"
            )
        }
        let gridOption = gridOptionQuery.element(boundBy: 0)
        try waitForStableHittableFrame(of: gridOption)
        let settledGridOptionCount = gridOptionQuery.count
        guard settledGridOptionCount == 1 else {
            throw contractViolation(
                "The Grid layout choice became ambiguous before input; found \(settledGridOptionCount)"
            )
        }
        gridOptionQuery.element(boundBy: 0).click()
        try requireRunningForeground(app, context: "after choosing the Image Library grid")

        // Changing between the native Table and grid rebuilds the compact
        // header, which dismisses its anchor popover. Prove that exact
        // transition instead of sending a second, now-invalid input.
        guard viewPopover.waitForNonExistence(timeout: 2) else {
            throw contractViolation(
                "Image Library view options remained open after the Grid selection rebuilt its compact header"
            )
        }

        let cardPrefix = "images.gridCard."
        let cardQuery = window.descendants(matching: .button).matching(
            NSPredicate(format: "identifier BEGINSWITH %@", cardPrefix)
        )
        let cardDeadline = Date(timeIntervalSinceNow: 5)
        var cardCount = cardQuery.count
        while cardCount != 2, Date() < cardDeadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            try requireRunningForeground(app, context: "waiting for the two-card Image Library grid")
            cardCount = cardQuery.count
        }
        guard cardCount == 2 else {
            throw contractViolation(
                "The wide Image Library grid must expose exactly two cards for the two retained images; found \(cardCount)"
            )
        }
        let cards = cardQuery.allElementsBoundByIndex.sorted { $0.frame.minX < $1.frame.minX }
        let collection = try requiredUniqueElement("images.collection", in: window)
        guard cards.allSatisfy({ collection.frame.contains($0.frame) }) else {
            throw contractViolation("Every Image Library grid card must remain inside the exact collection")
        }
        XCTAssertEqual(cards[0].frame.minY, cards[1].frame.minY, accuracy: 2)
        XCTAssertEqual(cards[0].frame.width, cards[1].frame.width, accuracy: 2)
        XCTAssertLessThanOrEqual(
            cards[0].frame.width,
            422,
            "Sparse Image Library cards must stay at a readable desktop width"
        )
        XCTAssertEqual(
            cards[0].frame.minX - collection.frame.minX,
            collection.frame.maxX - cards[1].frame.maxX,
            accuracy: 2,
            "A sparse Image Library row must have balanced outer gutters"
        )
        XCTAssertEqual(
            cards[1].frame.minX - cards[0].frame.maxX,
            12,
            accuracy: 2,
            "Image Library cards must preserve the design-system grid gap"
        )
        try waitForStableHittableFrame(of: cards[0])
        try requireRunningForeground(app, context: "selecting an Image Library grid card")
        cards[0].click()
        try requireRunningForeground(app, context: "after selecting an Image Library grid card")
        _ = try requiredUniqueElement("images.view.compact", in: window)
        _ = try requiredUniqueElement("images.manage.compact", in: window)
        XCTAssertFalse(
            element("images.manageSources", in: window).exists,
            "Image selection must not change the compact management branch at 1,420 points"
        )
        try resize(app: app, to: CGSize(width: 1_728, height: 1_117))
        _ = try requiredUniqueElement("images.manageSources", in: window)
        XCTAssertFalse(
            element("images.manage.compact", in: window).exists,
            "The complete selected-image action set must fit the large workspace"
        )
        try resize(app: app, to: CGSize(width: 1_420, height: 880))
        _ = try requiredUniqueElement("images.view.compact", in: window)
        _ = try requiredUniqueElement("images.manage.compact", in: window)
        XCTAssertFalse(
            element("images.manageSources", in: window).exists,
            "Returning to 1,420 points must restore the compact branch without changing selection"
        )
        attachUIState("wide-image-library-grid-balanced-width", app: app, window: window)
    }

    @MainActor
    func testCollapsedNetworkRailCannotRetainWideLayoutAtMinimumWidth() throws {
        let app = productionApplication()
        app.launchArguments += [
            "-ApplePersistenceIgnoreState", "YES",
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
            Self.uiTestInspectorPresentedArgument, "false",
        ]
        app.launch()

        let window = try exactMainWindow(in: app)
        try resize(app: app, to: CGSize(width: 1_420, height: 880))
        let rightPanelToggle = try requiredUniqueElement("toolbar.inspector", in: window)
        waitForEnabled(true, of: rightPanelToggle)
        let initialInspectorValue = rightPanelToggle.value as? String
        XCTAssertTrue(
            initialInspectorValue == "Collapsed" || initialInspectorValue == "Expanded",
            "The main inspector must expose a stable collapsed/expanded value"
        )
        let mainSidebarSelection = try requiredUniqueElement("sidebar.overview", in: window)
        let mainSidebarFrame = mainSidebarSelection.frame
        let mainSidebarValue = mainSidebarSelection.value as? String
        let settings = try requiredUniqueElement("sidebar.settings", in: window)
        try waitForStableHittableFrame(of: settings)
        try requireRunningForeground(app, context: "opening Settings")
        settings.click()
        try requireRunningForeground(app, context: "after opening Settings")
        let settingsWindow = try requiredUniqueWindow(
            "com_apple_SwiftUI_Settings_window",
            in: app
        )
        try bringWindowToFront(settingsWindow, app: app, context: "focusing Settings")
        let generalSection = try requiredUniqueElement(
            "settings.section.general",
            in: settingsWindow
        )
        let settingsSidebar = try requiredUniqueElement("settings.sidebar", in: settingsWindow)

        let toggleQuery = settingsSidebarToggleQuery(in: settingsWindow)
        let settingsToggle = try settingsSidebarToggle(in: settingsWindow)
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
            (title: "AI features", id: "aiFeatures"),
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
            let section = try requiredUniqueElement(
                "settings.section.\(sectionDescriptor.id)",
                in: settingsWindow,
                message: "Missing Settings section \(sectionDescriptor.title)"
            )
            try waitForStableHittableFrame(of: section)
            try requireRunningForeground(
                app,
                context: "opening Settings section \(sectionDescriptor.title)"
            )
            section.click()
            try requireRunningForeground(
                app,
                context: "after opening Settings section \(sectionDescriptor.title)"
            )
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
                try assertSettingsSidebarRoundTrip(
                    in: settingsWindow,
                    app: app,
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

        let closeSettings = try requiredUniqueElement(
            XCUIIdentifierCloseWindow,
            in: settingsWindow
        )
        try waitForStableHittableFrame(of: closeSettings)
        try requireRunningForeground(app, context: "closing Settings")
        closeSettings.click()
        try requireRunningForeground(app, context: "after closing Settings")
        waitForExistence(false, of: settingsWindow)

        let reopenedSettings = try requiredUniqueElement("sidebar.settings", in: window)
        try waitForStableHittableFrame(of: reopenedSettings)
        try requireRunningForeground(app, context: "reopening Settings")
        reopenedSettings.click()
        try requireRunningForeground(app, context: "after reopening Settings")
        let reopenedSettingsWindow = try requiredUniqueWindow(
            "com_apple_SwiftUI_Settings_window",
            in: app
        )
        let reopenedSectionTitle = reopenedSettingsWindow.title
        XCTAssertFalse(reopenedSectionTitle.isEmpty)
        try bringWindowToFront(
            reopenedSettingsWindow,
            app: app,
            context: "focusing reopened Settings"
        )
        let reopenedToggleQuery = settingsSidebarToggleQuery(in: reopenedSettingsWindow)
        XCTAssertEqual(reopenedToggleQuery.count, 1)
        let reopenedShowSidebarIfCollapsed = try settingsSidebarToggle(
            in: reopenedSettingsWindow
        )
        if reopenedShowSidebarIfCollapsed.label == "Show Sidebar" {
            try waitForStableHittableFrame(of: reopenedShowSidebarIfCollapsed)
            try requireRunningForeground(app, context: "restoring the reopened Settings sidebar")
            reopenedShowSidebarIfCollapsed.click()
            try requireRunningForeground(app, context: "after restoring the reopened Settings sidebar")
            waitForLabel(
                "Hide Sidebar",
                of: try settingsSidebarToggle(in: reopenedSettingsWindow)
            )
        }
        let reopenedSelectedSection = try requiredUniqueElement(
            settingsSectionIdentifier(for: reopenedSectionTitle),
            in: reopenedSettingsWindow
        )
        try assertSettingsSidebarRoundTrip(
            in: reopenedSettingsWindow,
            app: app,
            selectedSection: reopenedSelectedSection,
            context: "window reopen"
        )
        XCTAssertEqual(reopenedToggleQuery.count, 1)
        let inspectorToggleAfterReopen = try requiredUniqueElement(
            "toolbar.inspector",
            in: window
        )
        XCTAssertEqual(inspectorToggleAfterReopen.value as? String, initialInspectorValue)
        assertMainSidebarUnchanged(
            mainSidebarSelection,
            expectedFrame: mainSidebarFrame,
            expectedValue: mainSidebarValue
        )

        let closeReopenedSettings = try requiredUniqueElement(
            XCUIIdentifierCloseWindow,
            in: reopenedSettingsWindow
        )
        try waitForStableHittableFrame(of: closeReopenedSettings)
        try requireRunningForeground(app, context: "closing reopened Settings")
        closeReopenedSettings.click()
        try requireRunningForeground(app, context: "after closing reopened Settings")
        waitForExistence(false, of: reopenedSettingsWindow)
        let firstInspectorToggle = try requiredUniqueElement("toolbar.inspector", in: window)
        try waitForStableHittableFrame(of: firstInspectorToggle)
        try requireRunningForeground(app, context: "toggling the inspector after Settings")
        firstInspectorToggle.click()
        try requireRunningForeground(app, context: "after toggling the inspector after Settings")
        let workspaceInspector = element("workspace.inspector", in: window)
        if initialInspectorValue == "Collapsed" {
            _ = try requiredUniqueElement("workspace.inspector", in: window)
            waitForValue(
                "Expanded",
                of: try requiredUniqueElement("toolbar.inspector", in: window)
            )
        } else {
            waitForExistence(false, of: workspaceInspector)
            waitForValue(
                "Collapsed",
                of: try requiredUniqueElement("toolbar.inspector", in: window)
            )
        }
        assertMainSidebarUnchanged(
            mainSidebarSelection,
            expectedFrame: mainSidebarFrame,
            expectedValue: mainSidebarValue
        )
        let secondInspectorToggle = try requiredUniqueElement("toolbar.inspector", in: window)
        try waitForStableHittableFrame(of: secondInspectorToggle)
        try requireRunningForeground(app, context: "restoring the inspector after Settings")
        secondInspectorToggle.click()
        try requireRunningForeground(app, context: "after restoring the inspector after Settings")
        if initialInspectorValue == "Collapsed" {
            waitForExistence(false, of: workspaceInspector)
        } else {
            _ = try requiredUniqueElement("workspace.inspector", in: window)
        }
        waitForValue(
            initialInspectorValue ?? "Collapsed",
            of: try requiredUniqueElement("toolbar.inspector", in: window)
        )
        assertMainSidebarUnchanged(
            mainSidebarSelection,
            expectedFrame: mainSidebarFrame,
            expectedValue: mainSidebarValue
        )
    }

    @MainActor
    func testCompactInspectorKeepsDetailsAccessibleWithoutWideningWorkspace() throws {
        let app = productionApplication()
        app.launchArguments += [
            "-ApplePersistenceIgnoreState", "YES",
            "-PXEaseUITestWindowSize", "900x620",
            Self.uiTestInspectorPresentedArgument, "false",
        ]
        app.launch()
        defer { app.terminate() }

        let window = try exactMainWindow(in: app)
        let initialFrame = window.frame
        let inspector = try requiredUniqueElement("toolbar.inspector", in: window)
        waitForEnabled(true, of: inspector)
        XCTAssertFalse(element("workspace.inspector", in: window).exists)
        try performKeyCommand(
            "i", modifiers: [.command, .option], app: app, window: window,
            context: "opening details in a compact window"
        )
        let sheet = try requiredUniqueElement("inspector.compact.sheet", in: window)
        let done = try requiredUniqueElement("inspector.compact.done", in: sheet)
        XCTAssertTrue(done.isEnabled)
        XCTAssertEqual(window.frame.width, initialFrame.width, accuracy: 2)
        XCTAssertFalse(element("workspace.inspector", in: window).exists)
        attachUIState("compact-inspector-details", app: app, window: window)
        try waitForStableHittableFrame(of: done)
        done.click()
        waitForExistence(false, of: sheet)
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertEqual(window.frame.width, initialFrame.width, accuracy: 2)

        try performKeyCommand(
            "i", modifiers: [.command, .option], app: app, window: window,
            context: "reopening compact details before following a workflow action"
        )
        let reopenedSheet = try requiredUniqueElement("inspector.compact.sheet", in: window)
        let diagnostics = try requiredUniqueElement("shell.status.openDiagnostics", in: reopenedSheet)
        try waitForStableHittableFrame(of: diagnostics)
        diagnostics.click()
        waitForExistence(false, of: reopenedSheet)
        _ = try requiredUniqueElement("screen.diagnostics", in: window)

        try resize(app: app, to: CGSize(width: 1_420, height: 880))
        XCTAssertFalse(element("workspace.inspector", in: window).exists,
                       "Opening compact details must not change the persisted inline inspector preference")
    }

    @MainActor
    func testMinimumWindowLayoutAcrossDestinations() throws {
        let app = productionApplication()
        // Apply the compact size before launch. This uses the app's hermetic
        // test-only window configuration and avoids the unreliable beta-5
        // post-launch System Events/native-edge resize path.
        app.launchArguments += [
            "-ApplePersistenceIgnoreState", "YES",
            "-PXEaseUITestWindowSize", "900x620",
        ]
        app.launch()

        let window = try exactMainWindow(in: app)
        XCTAssertLessThanOrEqual(abs(window.frame.width - 900), 24)
        XCTAssertLessThanOrEqual(abs(window.frame.height - 620), 24)
        XCTAssertEqual(app.tabGroups.count, 0, "The main window must not expose a native tab strip")
        let inspectorButton = try requiredUniqueElement("toolbar.inspector", in: window)
        waitForEnabled(true, of: inspectorButton)
        XCTAssertTrue(inspectorButton.isEnabled)
        XCTAssertFalse(element("workspace.inspector", in: window).exists)

        let destinations: [(XCUIKeyboardKey, String, String)] = [
            (XCUIKeyboardKey(rawValue: "1"), "overview", "screen.overview"),
            (XCUIKeyboardKey(rawValue: "2"), "images", "screen.images"),
            (XCUIKeyboardKey(rawValue: "3"), "drivers", "screen.drivers"),
            (XCUIKeyboardKey(rawValue: "4"), "downloads", "screen.downloads"),
            (XCUIKeyboardKey(rawValue: "5"), "profiles", "screen.profiles"),
            (XCUIKeyboardKey(rawValue: "6"), "devices", "screen.deployments"),
            (XCUIKeyboardKey(rawValue: "7"), "network", "screen.network"),
            (XCUIKeyboardKey(rawValue: "8"), "activity", "screen.activity"),
            (XCUIKeyboardKey(rawValue: "9"), "diagnostics", "screen.diagnostics"),
        ]

        for (shortcut, destination, screen) in destinations {
            // Prove the matching native sidebar row exists uniquely, then use
            // the app's typed Navigate command for the transition. Pointer
            // selection can blank NavigationSplitView's detail on macOS 27
            // beta while the process remains alive; the command performs one
            // equivalent transition without retrying input.
            let sidebarDestination = try requiredUniqueElement(
                "sidebar.\(destination)",
                in: window
            )
            try performKeyCommand(
                shortcut,
                modifiers: .command,
                app: app,
                window: window,
                context: "opening \(destination) at minimum size"
            )
            if destination == "devices" {
                attachUIState("minimum-deployments", app: app, window: window)
                XCTAssertGreaterThanOrEqual(
                    sidebarDestination.frame.width,
                    210,
                    "The minimum-width sidebar must retain enough row width to show Deployments & Clients without truncation"
                )
            }
            let pageHeader = try requiredUniqueElement(screen, in: window)
            XCTAssertFalse(element("workspace.inspector", in: window).exists)

            let nativeToolbarControls = [
                try requiredUniqueElement("toolbar.server", in: window),
                try requiredUniqueElement("toolbar.inspector", in: window),
            ]
            assertNativeToolbarControlsAreInline(
                nativeToolbarControls,
                in: window
            )
            if destination == "images" {
                attachUIState("minimum-image-library", app: app, window: window)
            }
            assertNativeToolbarIsAbove(pageHeader, in: window)

            if destination == "network" {
                _ = try assertCompactNetworkLayout(in: window)
                let interface = try requiredUniqueElement("network.interface", in: window)
                let proxySafety = try requiredUniqueElement("network.proxySafety", in: window)
                let dependencies = try requiredUniqueElement("network.dependencies", in: window)
                let dependencyDetail = try requiredUniqueElement("network.dependency.detail", in: window)
                let interfaceFrame = interface.frame
                let proxySafetyFrame = proxySafety.frame
                let dependenciesFrame = dependencies.frame
                let dependencyDetailFrame = dependencyDetail.frame
                attachUIState("minimum-network-compact", app: app, window: window)
                XCTAssertFalse(element("network.layout.wide", in: window).exists)
                XCTAssertFalse(element("network.rail", in: window).exists)
                XCTAssertFalse(element("network.primary", in: window).exists)
                XCTAssertFalse(element("workspace.inspector", in: window).exists)
                let detailScrollQuery = window.scrollViews.matching(
                    identifier: "workspace.detailHost"
                )
                guard detailScrollQuery.count == 1 else {
                    throw contractViolation(
                        "Expected one compact Network detail scroll view; found \(detailScrollQuery.count)"
                    )
                }
                let detailScroll = detailScrollQuery.element(boundBy: 0)
                let runChecksQuery = window.descendants(matching: .any).matching(
                    identifier: "network.runPreflight"
                )
                // The preflight action follows the complete dependency chain
                // in compact reading order. Scroll the exact bound detail
                // viewport by at most four pages until AX materializes it;
                // this never retries a click or mutation.
                for _ in 0..<4 where runChecksQuery.count == 0 {
                    detailScroll.swipeUp()
                    try requireRunningForeground(app, context: "revealing compact Network preflight")
                }
                let runChecks = try requiredUniqueElement("network.runPreflight", in: window)
                for control in nativeToolbarControls {
                    XCTAssertFalse(control.frame.intersects(interfaceFrame))
                    XCTAssertFalse(control.frame.intersects(proxySafetyFrame))
                    XCTAssertFalse(control.frame.intersects(runChecks.frame))
                }
                XCTAssertLessThanOrEqual(interfaceFrame.maxY, proxySafetyFrame.minY + 2)
                XCTAssertLessThanOrEqual(proxySafetyFrame.maxY, dependenciesFrame.minY + 2)
                XCTAssertLessThanOrEqual(dependenciesFrame.maxY, dependencyDetailFrame.minY + 2)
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
        let geometryDescription = "header=\(content.frame), toolbar=\(toolbar.frame), window=\(window.frame)"
        XCTAssertTrue(
            window.frame.intersects(content.frame),
            "Page header must have visible geometry inside the window (\(geometryDescription))",
            file: file,
            line: line
        )
        XCTAssertFalse(
            toolbar.frame.intersects(content.frame),
            "Native titlebar chrome must not obscure the visible page header (\(geometryDescription))",
            file: file,
            line: line
        )
        XCTAssertLessThanOrEqual(
            toolbar.frame.maxY,
            content.frame.minY + 2,
            "The visible page header must begin below native titlebar chrome (\(geometryDescription))",
            file: file,
            line: line
        )
    }

    @MainActor
    func testImageLibraryNavigationAndPresentationKeepsCurrentLibraryProcess() throws {
        let app = productionApplication()
        app.launchArguments += [
            "-ApplePersistenceIgnoreState", "YES",
            "-PXEaseUITestWindowSize", "1420x880",
            Self.uiTestInspectorPresentedArgument, "false",
        ]
        app.launch()
        defer { app.terminate() }
        let window = try exactMainWindow(in: app)
        let pid = try imageLibraryRegressionPID(app: app)
        var transitions: [String] = []
        defer { attachImageLibraryTransitions(transitions, pid: pid, name: "current-library") }

        try clickSidebarDestination(
            "sidebar.images", app: app, window: window,
            context: "cold-launch entry to the current Image Library"
        )
        _ = try requiredUniqueElement("screen.images", in: window)
        guard !element("images.emptyState", in: window).exists else {
            throw XCTSkip("The current library is empty; populated-library coverage requires retained user images")
        }
        try selectImageLibraryGridCard(app: app, window: window)
        try exerciseImageLibraryTransitions(
            app: app, window: window, pid: pid, empty: false,
            inspectorIntent: false, state: "current-populated-intent-off",
            transitions: &transitions
        )

        // The accepted hosted-column implementation preserves user intent at
        // compact width. It supersedes the old native-inspector dismissal latch.
        try performKeyCommand(
            "i", modifiers: [.command, .option], app: app, window: window,
            context: "explicitly presenting the selected image inspector at wide width"
        )
        try recordImageLibraryTransition(
            "explicit-inspector-on", app: app, window: window, pid: pid,
            destination: "images", empty: false, inspector: true, transitions: &transitions
        )
        try resize(app: app, to: CGSize(width: 900, height: 620))
        try recordImageLibraryTransition(
            "compact-hides-inspector-retaining-intent", app: app, window: window, pid: pid,
            destination: "images", empty: false, inspector: false, transitions: &transitions
        )
        try resize(app: app, to: CGSize(width: 1_420, height: 880))
        try recordImageLibraryTransition(
            "default-restores-inspector-intent", app: app, window: window, pid: pid,
            destination: "images", empty: false, inspector: true, transitions: &transitions
        )
        for (destination, key) in [("overview", "1"), ("images", "2")] {
            try performKeyCommand(
                key, modifiers: .command, app: app, window: window,
                context: "entering \(destination) with inspector intent on"
            )
            try recordImageLibraryTransition(
                "intent-on-route-\(destination)", app: app, window: window, pid: pid,
                destination: destination, empty: false, inspector: true, transitions: &transitions
            )
        }
        try performKeyCommand(
            "i", modifiers: [.command, .option], app: app, window: window,
            context: "explicitly dismissing the selected image inspector"
        )
        try recordImageLibraryTransition(
            "explicit-inspector-off", app: app, window: window, pid: pid,
            destination: "images", empty: false, inspector: false, transitions: &transitions
        )
        XCTAssertEqual(transitions.count, 29)
        attachUIState("image-library-current-regression-complete", app: app, window: window)
    }

    @MainActor
    func testImageLibraryDisposableFastAddVerificationAndRefreshRegression() throws {
        let fixture = try Self.makeDisposableSourceFolderFixture()
        let originalISO = try Data(contentsOf: fixture.isoURL)
        let app = productionApplication()
        app.launchEnvironment["PXEASE_IN_PROCESS_ROOT"] = fixture.appDataRoot.path
        app.launchArguments += [
            "-ApplePersistenceIgnoreState", "YES",
            "-PXEaseUITestWindowSize", "1420x880",
            Self.uiTestInspectorPresentedArgument, "true",
        ]
        defer {
            if app.state != .notRunning { app.terminate() }
            do {
                XCTAssertEqual(try Data(contentsOf: fixture.isoURL), originalISO)
                try Self.cleanupDisposableSourceFolderFixture(fixture)
            } catch {
                let attachment = XCTAttachment(string: "Fixture retained at \(fixture.root.path): \(error)")
                attachment.name = "image-library-regression-cleanup-failure"
                attachment.lifetime = .keepAlways
                add(attachment)
                XCTFail("Disposable Image Library cleanup failed; exact fixture retained")
            }
        }
        app.launch()
        let window = try exactMainWindow(in: app)
        let pid = try imageLibraryRegressionPID(app: app)
        var transitions: [String] = []
        defer { attachImageLibraryTransitions(transitions, pid: pid, name: "disposable-library") }
        try clickSidebarDestination(
            "sidebar.images", app: app, window: window,
            context: "cold-launch entry to the isolated empty Image Library"
        )
        _ = try requiredUniqueElement("images.emptyState", in: window)
        try exerciseImageLibraryTransitions(
            app: app, window: window, pid: pid, empty: true,
            inspectorIntent: true, state: "empty", transitions: &transitions
        )

        try resize(app: app, to: CGSize(width: 1_420, height: 880))
        let folders = try openISOFoldersFromCurrentImageState(
            app: app, window: window, context: "isolated Fast Add regression"
        )
        try addImageLibraryRegressionSource(fixture, app: app, window: window, folders: folders)
        let fastAdd = try imageLibraryObservationAction("fastAddReference", in: folders, app: app)
        try clickImageLibrarySheetAction(fastAdd, in: folders, app: app, context: "Fast Add disposable ISO")
        try waitForImageLibraryIdentity("Added · verification pending", in: folders, app: app)
        attachUIState("image-library-fast-add-pending", app: app, window: window)
        try closeImageLibraryRegressionFolders(folders, app: app)
        let pendingCard = try selectImageLibraryGridCard(app: app, window: window, expectedCount: 1)
        let pendingCardIdentifier = pendingCard.identifier
        guard pendingCard.label.hasSuffix(", Action required") else {
            throw contractViolation("The actual pending card must announce Action required; label was \(pendingCard.label)")
        }
        let pendingEvidence = XCTAttachment(string: "identifier=\(pendingCardIdentifier)\nAX label=\(pendingCard.label)")
        pendingEvidence.name = "image-library-pending-card-identity-and-readiness"
        pendingEvidence.lifetime = .keepAlways
        add(pendingEvidence)
        try exerciseImageLibraryTransitions(
            app: app, window: window, pid: pid, empty: false,
            inspectorIntent: true, state: "pending-after-fast-add", transitions: &transitions
        )

        try resize(app: app, to: CGSize(width: 1_420, height: 880))
        let pendingFolders = try openISOFoldersFromCurrentImageState(
            app: app, window: window, context: "verifying the pending reference"
        )
        try waitForImageLibraryIdentity("Added · verification pending", in: pendingFolders, app: app)
        let verify = try imageLibraryObservationAction("verifyIdentity", in: pendingFolders, app: app)
        XCTAssertEqual(verify.label, "Verify Again")
        try clickImageLibrarySheetAction(
            verify, in: pendingFolders, app: app, context: "Verify Again on the exact pending reference"
        )
        try waitForImageLibraryIdentity("Linked to canonical image", in: pendingFolders, app: app)
        attachUIState("image-library-verified-attached", app: app, window: window)
        try closeImageLibraryRegressionFolders(pendingFolders, app: app)
        let attachedCard = try selectImageLibraryGridCard(app: app, window: window, expectedCount: 1)
        XCTAssertEqual(attachedCard.identifier, pendingCardIdentifier, "Exact-byte verification must upgrade the isolated pending card in place")
        try exerciseImageLibraryTransitions(
            app: app, window: window, pid: pid, empty: false,
            inspectorIntent: true, state: "attached-after-verify", transitions: &transitions
        )

        try resize(app: app, to: CGSize(width: 1_420, height: 880))
        let refreshedFolders = try openISOFoldersFromCurrentImageState(
            app: app, window: window, context: "refreshing the verified source listing"
        )
        let scans = refreshedFolders.descendants(matching: .button).matching(
            NSPredicate(format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", "librarySource.", ".scan")
        )
        guard scans.count == 1 else {
            throw contractViolation("The isolated library must expose exactly one Scan now action")
        }
        let scroller = try requiredUniqueElement("images.isoFolders.scroller", in: refreshedFolders)
        let scan = scans.element(boundBy: 0)
        let sourceIdentifier = String(scan.identifier.dropFirst("librarySource.".count).dropLast(".scan".count))
        guard let sourceID = UUID(uuidString: sourceIdentifier) else {
            throw contractViolation("The exact Scan now action did not contain a valid source UUID")
        }
        let lastSuccessfulScan = try Self.imageLibrarySuccessfulScanTime(fixture, sourceID: sourceID)
        for _ in 0..<4 where !scan.isHittable {
            scroller.swipeDown()
            try requireRunningForeground(app, context: "revealing the exact source scan")
        }
        try waitForStableHittableFrame(of: scan)
        try requireRunningForeground(app, context: "starting the exact source refresh")
        scan.click()
        try requireRunningForeground(app, context: "after starting the exact source refresh")
        // Scan completion may be faster than one AX snapshot. Record that
        // boundary honestly; an observed busy-close warning is handled once.
        try closeImageLibraryRegressionFolders(refreshedFolders, app: app, allowBusyClose: true)
        for (destination, key) in [("overview", "1"), ("images", "2")] {
            try performKeyCommand(
                key, modifiers: .command, app: app, window: window,
                context: "navigating after source refresh request to \(destination)"
            )
            try recordImageLibraryTransition(
                "source-refresh-route-\(destination)", app: app, window: window, pid: pid,
                destination: destination, empty: false, inspector: true, transitions: &transitions
            )
        }
        let completedFolders = try openISOFoldersFromCurrentImageState(
            app: app, window: window, context: "checking source refresh completion"
        )
        let scanDeadline = Date(timeIntervalSinceNow: 20)
        var completedScan = try Self.imageLibrarySuccessfulScanTime(fixture, sourceID: sourceID)
        while completedScan <= lastSuccessfulScan, Date() < scanDeadline {
            try requireRunningForeground(app, context: "waiting for the exact source scan commit")
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
            completedScan = try Self.imageLibrarySuccessfulScanTime(fixture, sourceID: sourceID)
        }
        guard completedScan > lastSuccessfulScan else {
            throw contractViolation("Scan now did not advance the exact source's durable successful-scan timestamp")
        }
        let scanEvidence = XCTAttachment(string: "source=\(sourceID.uuidString.lowercased()) before=\(lastSuccessfulScan) after=\(completedScan); read-only query of the isolated fixture catalog")
        scanEvidence.name = "image-library-source-refresh-durable-completion"
        scanEvidence.lifetime = .keepAlways
        add(scanEvidence)
        try waitForImageLibraryIdentity("Linked to canonical image", in: completedFolders, app: app)
        try closeImageLibraryRegressionFolders(completedFolders, app: app)
        XCTAssertTrue(try Self.diskImageAssociations(for: fixture.isoURL).isEmpty)
        XCTAssertEqual(transitions.count, 68)
        attachUIState("image-library-disposable-regression-complete", app: app, window: window)
    }

    @MainActor
    private func imageLibraryRegressionPID(app: XCUIApplication) throws -> pid_t {
        try requireRunningForeground(app, context: "binding the Image Library regression process")
        let applications = NSRunningApplication.runningApplications(withBundleIdentifier: "dev.pxestudio.app")
        guard applications.count == 1, let application = applications.first,
              !application.isTerminated,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == application.processIdentifier else {
            throw contractViolation("Image Library regression requires one exact foreground IPXease process")
        }
        return application.processIdentifier
    }

    @MainActor
    private func attachImageLibraryTransitions(_ transitions: [String], pid: pid_t, name: String) {
        let attachment = XCTAttachment(string: """
        initial_pid=\(pid)
        completed_transition_count=\(transitions.count)
        count_scope=numbered route/sidebar/resize/grid/presentation stability steps; fixture setup, source-sheet actions and baseline-size resets are outside this count
        inspector_contract=hosted column; compact width preserves intent; explicit user dismissal clears intent
        Logs and crash-report queries are separate campaign evidence; this attachment proves observed process/layout continuity only.
        \(transitions.joined(separator: "\n"))
        """
        )
        attachment.name = "image-library-\(name)-transition-timeline"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func exerciseImageLibraryTransitions(
        app: XCUIApplication, window: XCUIElement, pid: pid_t,
        empty: Bool, inspectorIntent: Bool, state: String, transitions: inout [String]
    ) throws {
        let startingCount = transitions.count
        let sizes: [(String, CGSize)] = [
            ("default", CGSize(width: 1_420, height: 880)),
            ("narrow", CGSize(width: 900, height: 620)),
            ("wide", CGSize(width: 1_728, height: 1_117)),
        ]
        for (index, size) in sizes.enumerated() {
            if index > 0 {
                try resize(app: app, to: size.1)
                try recordImageLibraryTransition(
                    "\(state)-resize-\(size.0)", app: app, window: window, pid: pid,
                    destination: "images", empty: empty,
                    inspector: inspectorIntent && !empty && size.0 != "narrow", transitions: &transitions
                )
            }
            for usesKeyboard in [true, false] {
                for (destination, key) in [("overview", "1"), ("images", "2")] {
                    let context = "\(state)-\(size.0)-\(usesKeyboard ? "keyboard" : "sidebar")-\(destination)"
                    if usesKeyboard {
                        try performKeyCommand(key, modifiers: .command, app: app, window: window, context: context)
                    } else {
                        try clickSidebarDestination("sidebar.\(destination)", app: app, window: window, context: context)
                    }
                    try recordImageLibraryTransition(
                        context, app: app, window: window, pid: pid, destination: destination,
                        empty: empty, inspector: inspectorIntent && size.0 != "narrow"
                            && (destination == "overview" || !empty), transitions: &transitions
                    )
                }
            }
            if !empty {
                // Route replacement recreates the Image Library's local Table
                // layout state. Select Grid here so the following sidebar and
                // resize transitions actually measure card geometry.
                try selectImageLibraryGridCard(app: app, window: window)
                try recordImageLibraryTransition(
                    "\(state)-\(size.0)-grid-selection", app: app, window: window, pid: pid,
                    destination: "images", empty: false,
                    inspector: inspectorIntent && size.0 != "narrow", transitions: &transitions
                )
            }
            for visible in [false, true] {
                try setMainSidebarVisible(
                    visible, app: app, window: window,
                    context: "\(state)-\(size.0)-sidebar-\(visible ? "shown" : "hidden")"
                )
                try recordImageLibraryTransition(
                    "\(state)-\(size.0)-sidebar-\(visible ? "shown" : "hidden")",
                    app: app, window: window, pid: pid, destination: "images", empty: empty,
                    inspector: inspectorIntent && !empty && size.0 != "narrow", transitions: &transitions
                )
            }
            attachUIState("image-library-\(state)-\(size.0)", app: app, window: window)
        }
        XCTAssertEqual(transitions.count - startingCount, empty ? 20 : 23)
    }

    @MainActor
    private func recordImageLibraryTransition(
        _ name: String, app: XCUIApplication, window: XCUIElement, pid: pid_t,
        destination: String, empty: Bool, inspector: Bool, transitions: inout [String]
    ) throws {
        _ = try requiredUniqueElement("screen.\(destination)", in: window)
        let inspectorToggle = try requiredUniqueElement("toolbar.inspector", in: window)
        waitForValue(inspector ? "Expanded" : "Collapsed", of: inspectorToggle)
        if inspector {
            let column = try requiredUniqueElement("workspace.inspector", in: window)
            XCTAssertEqual(column.frame.width, 310, accuracy: 2)
        } else {
            try waitForUniqueElementToDisappear(
                "workspace.inspector", in: window, app: app, context: "settling \(name)"
            )
        }
        if destination == "images" {
            XCTAssertEqual(element("images.emptyState", in: window).exists, empty)
        }
        var previous: [CGRect] = []
        var stableSamples = 0
        let deadline = Date(timeIntervalSinceNow: 5)
        while stableSamples < 3, Date() < deadline {
            guard try imageLibraryRegressionPID(app: app) == pid else {
                throw contractViolation("The Image Library app PID changed during \(name); no relaunch is permitted")
            }
            var frames = [window.frame, try requiredUniqueElement("workspace.detailHost", in: window).frame]
            if destination == "images" {
                frames.append(try requiredUniqueElement("images.collection", in: window).frame)
                if !empty {
                    frames.append(try requiredUniqueElement("images.searchControl", in: window).frame)
                }
                let cards = window.descendants(matching: .button).matching(
                    NSPredicate(format: "identifier BEGINSWITH %@", "images.gridCard.")
                ).allElementsBoundByIndex.sorted { $0.identifier < $1.identifier }
                frames += cards.map(\.frame)
            }
            let currentInspector = element("workspace.inspector", in: window)
            guard currentInspector.exists == inspector else {
                throw contractViolation("Inspector presentation oscillated during \(name)")
            }
            if inspector { frames.append(currentInspector.frame) }
            let unchanged = frames.count == previous.count && zip(frames, previous).allSatisfy {
                abs($0.minX - $1.minX) <= 2 && abs($0.minY - $1.minY) <= 2
                    && abs($0.width - $1.width) <= 2 && abs($0.height - $1.height) <= 2
            }
            stableSamples = unchanged ? stableSamples + 1 : 0
            previous = frames
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        }
        guard stableSamples == 3 else {
            throw contractViolation("Image Library geometry did not settle during \(name)")
        }
        transitions.append(
            "\(transitions.count + 1) \(ISO8601DateFormatter().string(from: Date())) \(name) pid=\(pid) inspector=\(inspector) frames=\(previous.map(NSStringFromRect))"
        )
    }

    @discardableResult
    @MainActor
    private func selectImageLibraryGridCard(
        app: XCUIApplication, window: XCUIElement, expectedCount: Int? = nil
    ) throws -> XCUIElement {
        let cards = window.descendants(matching: .button).matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "images.gridCard.")
        )
        if cards.count == 0 {
            let compact = element("images.view.compact", in: window)
            if compact.exists {
                try waitForStableHittableFrame(of: compact)
                try requireRunningForeground(app, context: "opening image layout options")
                compact.click()
                try requireRunningForeground(app, context: "after opening image layout options")
                _ = try requiredUniqueElement("images.view.compact.popover", in: app)
            }
            let picker = try requiredUniqueElement("images.layout", in: app)
            let grid = picker.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Grid"))
            guard grid.count == 1 else { throw contractViolation("Expected one exact Image Library Grid choice") }
            try waitForStableHittableFrame(of: grid.element(boundBy: 0))
            try requireRunningForeground(app, context: "choosing the Image Library grid")
            grid.element(boundBy: 0).click()
            try requireRunningForeground(app, context: "after choosing the Image Library grid")
            try waitForUniqueElementToDisappear(
                "images.view.compact.popover", in: app, app: app, context: "closing layout options"
            )
        }
        guard cards.firstMatch.waitForExistence(timeout: 5), cards.count > 0 else {
            throw contractViolation("The populated Image Library did not expose any grid cards")
        }
        if let expectedCount { XCTAssertEqual(cards.count, expectedCount) }
        guard let identifier = cards.allElementsBoundByIndex.filter(\.isHittable)
            .map(\.identifier).sorted().first else {
            throw contractViolation("The Image Library did not expose a visible selectable grid card")
        }
        let card = try requiredUniqueElement(identifier, in: window)
        try waitForStableHittableFrame(of: card)
        try requireRunningForeground(app, context: "selecting the exact image card")
        card.click()
        try requireRunningForeground(app, context: "after selecting the exact image card")
        return try requiredUniqueElement(identifier, in: window)
    }

    @MainActor
    private func addImageLibraryRegressionSource(
        _ fixture: DisposableSourceFolderFixture, app: XCUIApplication,
        window: XCUIElement, folders: XCUIElement
    ) throws {
        let addFolder = try requiredUniqueElement("images.isoFolders.addFolder", in: folders)
        try waitForStableHittableFrame(of: addFolder)
        try requireRunningForeground(app, context: "opening the isolated source picker")
        addFolder.click()
        let panel = try requiredUniqueOpenPanel(in: app, window: window)
        try performKeyCommand(
            "g", modifiers: [.command, .shift], app: app, window: panel,
            context: "entering the exact disposable source folder"
        )
        let path = try requiredUniqueTextField(in: panel, context: "binding the disposable folder path")
        try requireRunningForeground(app, context: "typing the exact disposable folder path")
        path.typeText(fixture.sourceFolder.path)
        try requireRunningForeground(app, context: "after typing the exact disposable folder path")
        try requireRunningForeground(app, context: "confirming the exact disposable folder path")
        path.typeKey(.return, modifierFlags: [])
        try requireRunningForeground(app, context: "after confirming the exact disposable folder path")
        let choose = try requiredUniqueOpenPanelAction(in: panel)
        try waitForStableHittableFrame(of: choose)
        try requireRunningForeground(app, context: "saving the isolated source folder")
        choose.click()
        try requireRunningForeground(app, context: "after saving the isolated source folder")
        guard panel.waitForNonExistence(timeout: 5) else {
            throw contractViolation("The exact disposable source picker remained open")
        }
    }

    @MainActor
    private func imageLibraryObservationAction(
        _ suffix: String, in folders: XCUIElement, app: XCUIApplication
    ) throws -> XCUIElement {
        let query = folders.descendants(matching: .button).matching(
            NSPredicate(format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", "images.discovered.", ".\(suffix)")
        )
        let deadline = Date(timeIntervalSinceNow: 20)
        while query.count == 0, Date() < deadline {
            try requireRunningForeground(app, context: "waiting for the exact discovered ISO action")
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        }
        guard query.count == 1 else {
            throw contractViolation("The isolated library must expose one \(suffix) action; found \(query.count)")
        }
        return query.element(boundBy: 0)
    }

    @MainActor
    private func clickImageLibrarySheetAction(
        _ action: XCUIElement, in folders: XCUIElement, app: XCUIApplication, context: String
    ) throws {
        let scroller = try requiredUniqueElement("images.isoFolders.scroller", in: folders)
        for _ in 0..<4 where !action.isHittable {
            scroller.swipeUp()
            try requireRunningForeground(app, context: "revealing \(context)")
        }
        try waitForStableHittableFrame(of: action)
        try requireRunningForeground(app, context: context)
        action.click()
        try requireRunningForeground(app, context: "after \(context)")
    }

    @MainActor
    private func waitForImageLibraryIdentity(
        _ label: String, in folders: XCUIElement, app: XCUIApplication
    ) throws {
        let query = folders.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@ OR value == %@", label, label)
        )
        let deadline = Date(timeIntervalSinceNow: 120)
        while query.count == 0, Date() < deadline {
            try requireRunningForeground(app, context: "waiting for ISO identity \(label)")
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        }
        guard query.count == 1 else {
            throw contractViolation("The exact isolated ISO did not reach one identity state: \(label)")
        }
    }

    @MainActor
    private func closeImageLibraryRegressionFolders(
        _ folders: XCUIElement, app: XCUIApplication, allowBusyClose: Bool = false
    ) throws {
        if !allowBusyClose {
            let scans = folders.descendants(matching: .button).matching(
                NSPredicate(format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", "librarySource.", ".scan")
            )
            guard scans.count == 1 else {
                throw contractViolation("The isolated ISO Folders sheet lost its exact source Scan now control")
            }
            waitForEnabled(true, of: scans.element(boundBy: 0))
        }
        let close = try requiredUniqueElement("images.isoFolders.close", in: folders)
        try waitForStableHittableFrame(of: close)
        try requireRunningForeground(app, context: "closing the isolated ISO Folders sheet")
        close.click()
        try requireRunningForeground(app, context: "after requesting ISO Folders close")
        if allowBusyClose, !folders.waitForNonExistence(timeout: 1) {
            let closeAnyway = try requiredUniqueElement("isoFolders.closeAnyway", in: app)
            let observation = XCTAttachment(string: "Source refresh was still busy when Close was requested; Close Anyway preserves the saved scan request.")
            observation.name = "image-library-source-refresh-busy-close-observed"
            observation.lifetime = .keepAlways
            add(observation)
            try waitForStableHittableFrame(of: closeAnyway)
            try requireRunningForeground(app, context: "closing while the saved source scan completes")
            closeAnyway.click()
        }
        guard folders.waitForNonExistence(timeout: 5) else {
            throw contractViolation("The exact isolated ISO Folders sheet did not close")
        }
        try requireRunningForeground(app, context: "after closing the isolated ISO Folders sheet")
    }

    private static func imageLibrarySuccessfulScanTime(
        _ fixture: DisposableSourceFolderFixture, sourceID: UUID
    ) throws -> TimeInterval {
        let database = fixture.appDataRoot.appendingPathComponent("Library/catalog.sqlite3")
        guard FileManager.default.fileExists(atPath: database.path) else {
            throw UIAutomationContractViolation(message: "The isolated source catalog is missing")
        }
        let query = "SELECT last_scan_succeeded_at FROM library_source WHERE lower(id) = '\(sourceID.uuidString.lowercased())';"
        let result = try runProcess(
            executableURL: URL(fileURLWithPath: "/usr/bin/sqlite3"),
            arguments: ["-readonly", database.path, query]
        )
        guard result.status == 0,
              let output = String(data: result.standardOutput, encoding: .utf8),
              let timestamp = TimeInterval(output.trimmingCharacters(in: .whitespacesAndNewlines)),
              timestamp > 0 else {
            throw UIAutomationContractViolation(message: "Read-only fixture query did not bind one successful source-scan timestamp")
        }
        return timestamp
    }

    @MainActor
    func testImageLibraryISOFoldersSheetAtMinimumWindow() throws {
        let app = productionApplication()
        app.launch()

        let window = try exactMainWindow(in: app)
        try resize(app: app, to: CGSize(width: 900, height: 620))

        try clickSidebarDestination(
            "sidebar.images",
            app: app,
            window: window,
            context: "opening Image Library for ISO Folders"
        )
        _ = try requiredUniqueElement("screen.images", in: window)
        let isoFoldersSheet = try openISOFoldersFromCurrentImageState(
            app: app,
            window: window,
            context: "minimum-window ISO Folders"
        )
        let scroller = try requiredUniqueElement("images.isoFolders.scroller", in: isoFoldersSheet)
        _ = try requiredUniqueElement("images.isoFolders.addFolder", in: isoFoldersSheet)
        let close = try requiredUniqueElement("images.isoFolders.close", in: isoFoldersSheet)
        try waitForStableHittableFrame(of: close)
        try performAudit(
            on: app,
            types: Self.sourceActionableAuditTypes,
            visibleFrame: isoFoldersSheet.frame,
            activeRoot: isoFoldersSheet
        )
        try requireRunningForeground(app, context: "closing ISO Folders")
        close.click()
        try requireRunningForeground(app, context: "after closing ISO Folders")
        XCTAssertFalse(scroller.waitForExistence(timeout: 2))
    }

    @MainActor
    func testSourceFolderAddAndVerifyUsesDisposableReadOnlyStateWithoutCrashing() throws {
        let fixture = try Self.makeDisposableSourceFolderFixture()
        let app = productionApplication()
        app.launchEnvironment["PXEASE_IN_PROCESS_ROOT"] = fixture.appDataRoot.path
        app.launchArguments += [
            "-ApplePersistenceIgnoreState", "YES",
            "-PXEaseUITestWindowSize", "1420x880",
            Self.uiTestInspectorPresentedArgument, "false",
        ]
        defer {
            if app.state != .notRunning {
                app.terminate()
            }
            do {
                try Self.cleanupDisposableSourceFolderFixture(fixture)
            } catch {
                let attachment = XCTAttachment(
                    string: """
                    Disposable Source Folder cleanup failed closed.
                    Fixture preserved at: \(fixture.root.path)
                    Error: \(error)
                    """
                )
                attachment.name = "source-folder-fixture-cleanup-failure"
                attachment.lifetime = .keepAlways
                add(attachment)
                XCTFail(
                    "Disposable Source Folder cleanup failed; fixture and mount ledger were preserved"
                )
            }
        }

        app.launch()
        let window = try exactMainWindow(in: app)
        XCTAssertLessThanOrEqual(abs(window.frame.width - 1420), 24)
        XCTAssertLessThanOrEqual(abs(window.frame.height - 880), 24)
        try clickSidebarDestination(
            "sidebar.images",
            app: app,
            window: window,
            context: "opening Image Library for disposable Source Folder verification"
        )
        _ = try requiredUniqueElement("screen.images", in: window)
        let isoFoldersSheet = try openISOFoldersFromCurrentImageState(
            app: app,
            window: window,
            context: "disposable Source Folder verification"
        )

        let sourceFoldersScroller = try requiredUniqueElement(
            "images.isoFolders.scroller",
            in: isoFoldersSheet
        )
        let addFolder = try requiredUniqueElement("images.isoFolders.addFolder", in: isoFoldersSheet)
        try waitForStableHittableFrame(of: addFolder)
        try requireRunningForeground(app, context: "opening the Source Folder picker")
        addFolder.click()
        try requireRunningForeground(app, context: "after opening the Source Folder picker")

        let openPanel = try requiredUniqueOpenPanel(in: app, window: window)
        try performKeyCommand(
            "g",
            modifiers: [.command, .shift],
            app: app,
            window: openPanel,
            context: "opening Go to Folder in the exact Source Folder picker"
        )
        let pathField = try requiredUniqueTextField(
            in: openPanel,
            context: "binding the Source Folder path field"
        )
        try requireRunningForeground(app, context: "entering the disposable Source Folder path")
        pathField.typeText(fixture.sourceFolder.path)
        pathField.typeKey(.return, modifierFlags: [])
        try requireRunningForeground(app, context: "after entering the disposable Source Folder path")

        let chooseFolder = try requiredUniqueOpenPanelAction(in: openPanel)
        try waitForStableHittableFrame(of: chooseFolder)
        try requireRunningForeground(app, context: "choosing the disposable Source Folder")
        chooseFolder.click()
        try requireRunningForeground(app, context: "after choosing the disposable Source Folder")
        guard openPanel.waitForNonExistence(timeout: 5) else {
            throw contractViolation("The exact Source Folder picker did not close after selection")
        }

        let verifyQuery = window.descendants(matching: .button).matching(
            NSPredicate(
                format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@",
                "images.discovered.",
                ".verifyIdentity"
            )
        )
        let discoveryDeadline = Date(timeIntervalSinceNow: 20)
        var verifyCount = verifyQuery.count
        while verifyCount == 0, Date() < discoveryDeadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            try requireRunningForeground(app, context: "waiting for disposable ISO discovery")
            verifyCount = verifyQuery.count
        }
        guard verifyCount == 1 else {
            throw contractViolation(
                "Disposable Source Folder must expose one exact Verify Identity action; found \(verifyCount)"
            )
        }
        let verify = verifyQuery.element(boundBy: 0)
        // Discovery can place the action below the native sheet viewport.
        // Reveal the one already-bound action with bounded scrolling; never
        // retry the mutation itself.
        for _ in 0..<4 where !verify.isHittable {
            sourceFoldersScroller.swipeUp()
            try requireRunningForeground(app, context: "revealing disposable ISO verification")
        }
        try waitForStableHittableFrame(of: verify)
        try requireRunningForeground(app, context: "verifying the disposable read-only ISO")
        verify.click()
        try requireRunningForeground(app, context: "after starting disposable ISO verification")

        let terminalIdentityLabels = [
            "Verified · no existing match",
            "Linked to canonical image",
        ]
        let terminalPredicate = NSPredicate(
            format: "label IN %@ OR value IN %@",
            terminalIdentityLabels,
            terminalIdentityLabels
        )
        let verificationDeadline = Date(timeIntervalSinceNow: 120)
        var terminalCount = 0
        while terminalCount == 0, Date() < verificationDeadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
            try requireRunningForeground(app, context: "waiting for disposable ISO verification")
            // macOS 27 does not materialize the SwiftUI discovered-row
            // container as a stable AX element. Bind the typed terminal state
            // to the one exact active ISO Folders sheet and the one exact
            // request-derived Verify action instead of inventing a parent.
            terminalCount = isoFoldersSheet.descendants(matching: .any)
                .matching(terminalPredicate).count
        }
        guard terminalCount == 1 else {
            attachUIState("source-folder-verify-timeout", app: app, window: window)
            throw contractViolation(
                "Disposable ISO verification did not reach one authoritative terminal identity state"
            )
        }
        guard verifyQuery.count == 1,
              verifyQuery.element(boundBy: 0).label == "Verify Again" else {
            throw contractViolation(
                "Terminal Source Folder verification must expose one Verify Again action"
            )
        }

        let cleanupDeadline = Date(timeIntervalSinceNow: 10)
        var mountAssociations = try Self.diskImageAssociations(for: fixture.isoURL)
        guard mountAssociations.count <= 1 else {
            throw contractViolation(
                "Disposable ISO resolved to \(mountAssociations.count) mount associations"
            )
        }
        while mountAssociations.count == 1, Date() < cleanupDeadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
            try requireRunningForeground(app, context: "waiting for verification mount cleanup")
            mountAssociations = try Self.diskImageAssociations(for: fixture.isoURL)
            guard mountAssociations.count <= 1 else {
                throw contractViolation(
                    "Disposable ISO became ambiguously mounted during verification cleanup"
                )
            }
        }
        guard mountAssociations.isEmpty else {
            throw contractViolation("Disposable ISO remained mounted after Verify Identity completed")
        }
        attachUIState("source-folder-verify-complete", app: app, window: window)

        let close = try requiredUniqueElement("images.isoFolders.close", in: isoFoldersSheet)
        try waitForStableHittableFrame(of: close)
        try requireRunningForeground(app, context: "closing verified disposable ISO Folders")
        close.click()
        try requireRunningForeground(app, context: "after closing verified disposable ISO Folders")
        app.terminate()
        XCTAssertEqual(app.state, .notRunning)
    }

    @MainActor
    private func openISOFoldersFromCurrentImageState(
        app: XCUIApplication,
        window: XCUIElement,
        context: String
    ) throws -> XCUIElement {
        // Sources is an ordinary library control in both populated and empty
        // states. A compact Manage button may coexist; it no longer owns this
        // route and must not be mistaken for a prerequisite.
        let manageSources = try requiredUniqueElement("images.manageSources", in: window)
        try waitForStableHittableFrame(of: manageSources)
        try requireRunningForeground(app, context: "opening ISO Folders for \(context)")
        manageSources.click()
        try requireRunningForeground(app, context: "after opening ISO Folders for \(context)")

        let sheets = window.descendants(matching: .sheet)
        guard sheets.count == 1 else {
            throw contractViolation(
                "Expected one exact ISO Folders sheet for \(context); found \(sheets.count)"
            )
        }
        return sheets.element(boundBy: 0)
    }

    @MainActor
    func testPresentationMatrixSystemMinimum() throws {
        try runCapturedPresentationMatrixCase(
            appearance: "system",
            accessibilityProfile: nil,
            windowSize: "900x620",
            caseName: "system-minimum",
            expectsCompactNetwork: true,
            entersFullScreen: false
        )
    }

    @MainActor
    func testPresentationMatrixSystemDefault() throws {
        try runCapturedPresentationMatrixCase(
            appearance: "system",
            accessibilityProfile: nil,
            windowSize: "1420x880",
            caseName: "system-default",
            expectsCompactNetwork: false,
            entersFullScreen: false
        )
    }

    @MainActor
    func testPresentationMatrixSystemLarge() throws {
        try runCapturedPresentationMatrixCase(
            appearance: "system",
            accessibilityProfile: nil,
            windowSize: "1728x1117",
            caseName: "system-large",
            expectsCompactNetwork: false,
            entersFullScreen: false
        )
    }

    @MainActor
    func testPresentationMatrixSystemFullScreen() throws {
        try runCapturedPresentationMatrixCase(
            appearance: "system",
            accessibilityProfile: nil,
            windowSize: "1420x880",
            caseName: "system-full-screen",
            expectsCompactNetwork: false,
            entersFullScreen: true
        )
    }

    @MainActor
    func testPresentationMatrixLightMinimum() throws {
        try runCapturedPresentationMatrixCase(
            appearance: "light",
            accessibilityProfile: nil,
            windowSize: "900x620",
            caseName: "light-minimum",
            expectsCompactNetwork: true,
            entersFullScreen: false
        )
    }

    @MainActor
    func testPresentationMatrixLightDefault() throws {
        try runCapturedPresentationMatrixCase(
            appearance: "light",
            accessibilityProfile: nil,
            windowSize: "1420x880",
            caseName: "light-default",
            expectsCompactNetwork: false,
            entersFullScreen: false
        )
    }

    @MainActor
    func testPresentationMatrixLightLarge() throws {
        try runCapturedPresentationMatrixCase(
            appearance: "light",
            accessibilityProfile: nil,
            windowSize: "1728x1117",
            caseName: "light-large",
            expectsCompactNetwork: false,
            entersFullScreen: false
        )
    }

    @MainActor
    func testPresentationMatrixLightFullScreen() throws {
        try runCapturedPresentationMatrixCase(
            appearance: "light",
            accessibilityProfile: nil,
            windowSize: "1420x880",
            caseName: "light-full-screen",
            expectsCompactNetwork: false,
            entersFullScreen: true
        )
    }

    @MainActor
    func testPresentationMatrixDarkMinimum() throws {
        try runCapturedPresentationMatrixCase(
            appearance: "dark",
            accessibilityProfile: nil,
            windowSize: "900x620",
            caseName: "dark-minimum",
            expectsCompactNetwork: true,
            entersFullScreen: false
        )
    }

    @MainActor
    func testPresentationMatrixDarkDefault() throws {
        try runCapturedPresentationMatrixCase(
            appearance: "dark",
            accessibilityProfile: nil,
            windowSize: "1420x880",
            caseName: "dark-default",
            expectsCompactNetwork: false,
            entersFullScreen: false
        )
    }

    @MainActor
    func testPresentationMatrixDarkLarge() throws {
        try runCapturedPresentationMatrixCase(
            appearance: "dark",
            accessibilityProfile: nil,
            windowSize: "1728x1117",
            caseName: "dark-large",
            expectsCompactNetwork: false,
            entersFullScreen: false
        )
    }

    @MainActor
    func testPresentationMatrixDarkFullScreen() throws {
        try runCapturedPresentationMatrixCase(
            appearance: "dark",
            accessibilityProfile: nil,
            windowSize: "1420x880",
            caseName: "dark-full-screen",
            expectsCompactNetwork: false,
            entersFullScreen: true
        )
    }

    @MainActor
    func testPresentationMatrixSystemReduceMotion() throws {
        try runCapturedPresentationMatrixCase(
            appearance: "system",
            accessibilityProfile: "reduce-motion",
            windowSize: "1420x880",
            caseName: "system-reduce-motion",
            expectsCompactNetwork: false,
            entersFullScreen: false
        )
    }

    @MainActor
    func testPresentationMatrixSystemReduceTransparency() throws {
        try runCapturedPresentationMatrixCase(
            appearance: "system",
            accessibilityProfile: "reduce-transparency",
            windowSize: "1420x880",
            caseName: "system-reduce-transparency",
            expectsCompactNetwork: false,
            entersFullScreen: false
        )
    }

    @MainActor
    func testPresentationMatrixSystemIncreasedContrast() throws {
        try runCapturedPresentationMatrixCase(
            appearance: "system",
            accessibilityProfile: "increased-contrast",
            windowSize: "1420x880",
            caseName: "system-increased-contrast",
            expectsCompactNetwork: false,
            entersFullScreen: false
        )
    }

    @MainActor
    func testPresentationMatrixSystemDifferentiateWithoutColor() throws {
        try runCapturedPresentationMatrixCase(
            appearance: "system",
            accessibilityProfile: "differentiate-without-color",
            windowSize: "1420x880",
            caseName: "system-differentiate-without-color",
            expectsCompactNetwork: false,
            entersFullScreen: false
        )
    }

    @MainActor
    private func runCapturedPresentationMatrixCase(
        appearance: String,
        accessibilityProfile: String?,
        windowSize: String,
        caseName: String,
        expectsCompactNetwork: Bool,
        entersFullScreen: Bool
    ) throws {
        let runner = ProcessInfo.processInfo
        let screenshotSetting = runner.environment["PXE_UI_CAPTURE_SCREENSHOTS"] ?? "<absent>"
        let environmentEvidence = XCTAttachment(
            string: """
            Matrix case: \(caseName)
            Runner process: \(runner.processName)
            Runner PID: \(runner.processIdentifier)
            PXE_UI_CAPTURE_SCREENSHOTS: \(screenshotSetting)
            Named screenshots required: true
            """
        )
        environmentEvidence.name = "presentation-\(caseName)-runner-environment"
        environmentEvidence.lifetime = .keepAlways
        add(environmentEvidence)

        guard capturesXCTestScreenshots else {
            throw contractViolation(
                "Presentation matrix case \(caseName) requires named screenshots, but the XCTest "
                    + "runner received PXE_UI_CAPTURE_SCREENSHOTS=\(screenshotSetting). Set "
                    + "PXE_UI_CAPTURE_SCREENSHOTS=1 in the test target's .xctestrun "
                    + "EnvironmentVariables; a shell or app-launch variable alone is insufficient."
            )
        }

        try runPresentationMatrixCase(
            appearance: appearance,
            accessibilityProfile: accessibilityProfile,
            windowSize: windowSize,
            caseName: caseName,
            expectsCompactNetwork: expectsCompactNetwork,
            entersFullScreen: entersFullScreen
        )
    }

    @MainActor
    func testFullScreenTopologyRebindsTheExactAppWindow() throws {
        let app = productionApplication(
            appearance: "system",
            windowSize: "1420x880"
        )
        app.launchArguments += [
            Self.uiTestInspectorPresentedArgument, "false",
        ]
        app.launch()
        defer { app.terminate() }

        var window = try exactMainWindow(in: app)
        try bringWindowToFront(window, app: app, context: "focusing the fullscreen topology window")
        let restoredFrame = window.frame
        window = try setFullScreen(
            true,
            app: app,
            window: window,
            context: "entering focused fullscreen topology proof",
            expectedRestoredFrame: nil
        )
        _ = try requiredUniqueElement("screen.overview", in: window)
        window = try setFullScreen(
            false,
            app: app,
            window: window,
            context: "leaving focused fullscreen topology proof",
            expectedRestoredFrame: restoredFrame
        )
        _ = try requiredUniqueElement("screen.overview", in: window)
    }

    @MainActor
    func testHostedInspectorHandsKeyboardFocusToVisibleDetailWhenHidden() throws {
        let app = productionApplication(
            appearance: "system",
            windowSize: "1420x880"
        )
        app.launchArguments += [
            Self.uiTestInspectorPresentedArgument, "true",
        ]
        app.launch()
        defer { app.terminate() }

        let window = try exactMainWindow(in: app)
        try bringWindowToFront(window, app: app, context: "focusing the hover-evidence window")
        _ = try requiredUniqueElement("screen.overview", in: window)
        let inspector = try requiredUniqueElement("workspace.inspector", in: window)
        let openDiagnostics = try requiredUniqueElement(
            "shell.status.openDiagnostics",
            in: window,
            timeout: 30,
            message: "The helper did not settle to the offline recovery-action state within 30 seconds"
        )
        let secondaryRecoveryAction = try requiredUniqueElement(
            oneOf: [
                "shell.status.runPreflight",
                "shell.status.retryDiagnostics",
            ],
            in: window,
            timeout: 30,
            message: "The server inspector did not expose exactly one truthful preflight recovery control"
        )
        for control in [openDiagnostics, secondaryRecoveryAction.element] {
            XCTAssertTrue(control.isEnabled)
            XCTAssertTrue(
                inspector.frame.contains(control.frame),
                "Inspector recovery control must be fully visible before hover evidence"
            )
            XCTAssertTrue(
                window.frame.contains(control.frame),
                "Inspector recovery control must remain inside the exact app window"
            )
        }
        openDiagnostics.coordinate(
            withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)
        ).hover()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.35))
        attachUIState(
            "inspector-open-diagnostics-liquid-glass-hover",
            app: app,
            window: window
        )
        secondaryRecoveryAction.element.coordinate(
            withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)
        ).hover()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.35))
        attachUIState(
            secondaryRecoveryAction.identifier == "shell.status.runPreflight"
                ? "inspector-run-preflight-liquid-glass-hover"
                : "inspector-retry-diagnostics-liquid-glass-hover",
            app: app,
            window: window
        )
        _ = try moveKeyboardFocus(
            to: "shell.status.openDiagnostics",
            in: window,
            app: app,
            context: "moving keyboard focus to the visible inspector action"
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
        _ = try waitForUITestKeyboardFocus(
            "workspace.detailHost",
            in: window,
            app: app,
            context: "handing keyboard focus to detail after the inspector closes"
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
        _ = try moveKeyboardFocus(
            to: "shell.status.openDiagnostics",
            in: window,
            app: app,
            context: "refocusing the inspector action before compact collapse"
        )
        try resize(app: app, to: CGSize(width: 900, height: 620))
        try waitForUniqueElementToDisappear(
            "workspace.inspector",
            in: window,
            app: app,
            context: "hiding the inspector at compact width"
        )
        _ = try waitForUITestKeyboardFocus(
            "workspace.detailHost",
            in: window,
            app: app,
            context: "handing keyboard focus to compact detail"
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
    private func moveKeyboardFocus(
        to identifier: String,
        in window: XCUIElement,
        app: XCUIApplication,
        context: String,
        maximumMoves: Int = 80
    ) throws -> XCUIElement {
        var target = try requiredUniqueElement(
            identifier,
            in: window,
            message: "The keyboard-focus target \(identifier) must be uniquely exposed"
        )
        guard target.isEnabled else {
            throw contractViolation(
                "The keyboard-focus sentinel \(identifier) was disabled while \(context)"
            )
        }
        if reportsUITestKeyboardFocus(target) { return target }

        for _ in 0..<maximumMoves {
            try performKeyCommand(
                .tab,
                modifiers: [],
                app: app,
                window: window,
                context: context
            )
            target = try requiredUniqueElement(identifier, in: window)
            if reportsUITestKeyboardFocus(target) { return target }
        }
        throw contractViolation(
            "Full Keyboard Access did not reach \(identifier) within \(maximumMoves) moves while \(context)"
        )
    }

    @MainActor
    func testPass11SettingsGemmaToggleRoundTrip() throws {
        let app = pass11ControlApplication()
        app.launch()
        defer { app.terminate() }
        let main = try exactMainWindow(in: app)
        let pid = try pass11ControlPID(app)
        let settings = try pass11OpenSettings(app, main: main, pid: pid)
        try pass11ControlClick("settings.section.aiFeatures", in: settings, app: app, pid: pid)
        let toggle = try requiredUniqueElement("settings.aiFeatures.gemmaAssistance", in: settings)
        guard let initial = nativeToggleState(from: toggle.value) else {
            throw contractViolation("Gemma toggle did not expose a native Boolean value")
        }
        defer {
            do {
                try pass11RestoreToggle("settings.aiFeatures.gemmaAssistance", initial: initial,
                                        in: settings, app: app, pid: pid)
            } catch { XCTFail("Could not restore the live Gemma preference: \(error)") }
        }
        try pass11WaitForGemmaSettlement(in: settings, app: app, pid: pid)
        attachUIState("pass11-gemma-before", app: app, window: settings)
        try pass11ControlClick("settings.aiFeatures.gemmaAssistance", in: settings, app: app, pid: pid)
        try pass11Wait(app, pid: pid, context: "waiting for changed Gemma preference") {
            self.nativeToggleState(from: toggle.value) == !initial
        }
        try pass11WaitForGemmaSettlement(in: settings, app: app, pid: pid)
        _ = try requiredUniqueElement("settings.aiFeatures.modelStatusDetail", in: settings)
        attachUIState("pass11-gemma-changed", app: app, window: settings)
        try pass11RestoreToggle("settings.aiFeatures.gemmaAssistance", initial: initial,
                                in: settings, app: app, pid: pid)
        attachUIState("pass11-gemma-restored", app: app, window: settings)
    }

    @MainActor
    func testPass11AppearanceControlsRoundTripWithoutChangingDurableBaseline() throws {
        let app = pass11ControlApplication()
        app.launch()
        defer { app.terminate() }
        let main = try exactMainWindow(in: app)
        let pid = try pass11ControlPID(app)
        let settings = try pass11OpenSettings(app, main: main, pid: pid)
        try pass11ControlClick("settings.section.appearance", in: settings, app: app, pid: pid)
        let picker = try requiredUniqueElement("settings.appearance.preference", in: settings)
        let initial = try pass11SelectedAppearance(picker)
        let initialSettingsSize = settings.frame.size
        var restorationNeeded = true
        defer {
            if restorationNeeded {
                do { try pass11SelectAppearance(initial, in: picker, app: app, pid: pid) }
                catch { XCTFail("Could not restore the live appearance preference: \(error)") }
                do { try pass11ResizeSettings(settings, app: app, pid: pid, to: initialSettingsSize) }
                catch { XCTFail("Could not restore the Settings window size: \(error)") }
            }
        }
        // Native AX resizing exercises the ordinary window contract. App-side
        // test-only setFrame commands could bypass a disabled resize policy.
        try pass11ResizeSettings(settings, app: app, pid: pid, to: CGSize(width: 720, height: 520))
        for title in ["System", "Light", "Dark"] {
            try pass11SelectAppearance(title, in: picker, app: app, pid: pid)
            attachUIState("pass11-appearance-preference-\(title.lowercased())", app: app, window: settings)
        }
        try pass11ResizeSettings(settings, app: app, pid: pid, to: CGSize(width: 900, height: 620))
        XCTAssertEqual(try pass11SelectedAppearance(picker), "Dark",
                       "Growing Settings must retain its Appearance selection")
        attachUIState("pass11-appearance-resized-wide", app: app, window: settings)
        try pass11ResizeSettings(settings, app: app, pid: pid, to: initialSettingsSize)
        try pass11SelectAppearance(initial, in: picker, app: app, pid: pid)
        restorationNeeded = false
        // The UUID-gated app uses a volatile preference store seeded from the
        // durable baseline. Relaunch proves that baseline stayed unchanged;
        // it does not prove persistence of the in-session picker selections.
        app.terminate()
        app.launch()
        let relaunchedMain = try exactMainWindow(in: app)
        let relaunchedPID = try pass11ControlPID(app)
        let reopenedSettings = try pass11OpenSettings(app, main: relaunchedMain, pid: relaunchedPID)
        try pass11ControlClick("settings.section.appearance", in: reopenedSettings,
                               app: app, pid: relaunchedPID)
        let restoredPicker = try requiredUniqueElement("settings.appearance.preference", in: reopenedSettings)
        XCTAssertEqual(try pass11SelectedAppearance(restoredPicker), initial)
        attachUIState("pass11-appearance-restored-after-relaunch", app: app, window: reopenedSettings)
    }

    @MainActor
    func testPass11AppIconChoicesWorkWithOnlySettingsOpenWithoutChangingDurableBaseline() throws {
        let app = pass11ControlApplication()
        app.launch()
        defer { app.terminate() }
        let main = try exactMainWindow(in: app)
        let pid = try pass11ControlPID(app)
        let settings = try pass11OpenSettings(app, main: main, pid: pid)
        try pass11ControlClick("settings.section.appearance", in: settings, app: app, pid: pid)
        let initial = try pass11SelectedAppIcon(in: settings)
        var restorationSettings = settings
        var restorationPID = pid
        var restorationNeeded = true
        defer {
            if restorationNeeded {
                do {
                    try pass11SelectAppIcon(initial, in: restorationSettings, app: app, pid: restorationPID)
                } catch { XCTFail("Could not restore the live app icon preference: \(error)") }
            }
        }

        // A scene-level preference must remain usable after its main workspace
        // closes. Keep Settings open and require the original process throughout.
        try pass11ControlClick(XCUIIdentifierCloseWindow, in: main, app: app, pid: pid)
        try pass11Wait(app, pid: pid, context: "leaving only the Settings window open") {
            app.windows.containing(.any, identifier: Self.mainWorkspaceIdentifier).count == 0
                && settings.exists && app.windows.count == 1
        }
        for variant in Self.appIconVariants {
            try pass11SelectAppIcon(variant, in: settings, app: app, pid: pid)
            XCTAssertEqual(app.windows.containing(.any, identifier: Self.mainWorkspaceIdentifier).count, 0)
            XCTAssertEqual(app.windows.count, 1)
            attachUIState("pass11-settings-only-app-icon-\(variant)", app: app, window: settings)
        }
        try pass11ActivateUnselectedAppIconWithKeyboard(in: settings, app: app, pid: pid)
        XCTAssertEqual(app.windows.containing(.any, identifier: Self.mainWorkspaceIdentifier).count, 0)
        XCTAssertEqual(app.windows.count, 1)
        try pass11SelectAppIcon(initial, in: settings, app: app, pid: pid)
        restorationNeeded = false

        // UUID-gated UI automation uses volatile preferences. This relaunch
        // proves that the durable baseline stayed unchanged; durable selection
        // persistence is covered separately by the preference-store regressions.
        app.terminate()
        app.launch()
        let relaunchedMain = try exactMainWindow(in: app)
        let relaunchedPID = try pass11ControlPID(app)
        let reopenedSettings = try pass11OpenSettings(app, main: relaunchedMain, pid: relaunchedPID)
        try pass11ControlClick("settings.section.appearance", in: reopenedSettings,
                               app: app, pid: relaunchedPID)
        restorationSettings = reopenedSettings
        restorationPID = relaunchedPID
        restorationNeeded = true
        XCTAssertEqual(try pass11SelectedAppIcon(in: reopenedSettings), initial)
        attachUIState("pass11-app-icon-baseline-after-relaunch", app: app, window: reopenedSettings)
    }

    @MainActor
    func testAccountReadoutsRemainTruthfulWithoutPresentingUnavailableActions() throws {
        let app = pass11ControlApplication()
        app.launch()
        defer { app.terminate() }
        let main = try exactMainWindow(in: app)
        let pid = try pass11ControlPID(app)
        let settings = try pass11OpenSettings(app, main: main, pid: pid)
        try pass11ControlClick("settings.section.account", in: settings, app: app, pid: pid)
        try pass11ControlClick("settings.account.licenceDetails", in: settings, app: app, pid: pid)
        for (identifier, expected) in [
            ("settings.account.connection", "Not connected"),
            ("settings.account.service", "Account services unavailable"),
            ("settings.account.entitlement", "Not verified"),
            ("settings.account.plan", "No verified plan"),
            ("settings.account.licenceKey", "Unavailable"),
        ] {
            let readout = try requiredUniqueElement(identifier, in: settings)
            let content = ([readout] + readout.descendants(matching: .any).allElementsBoundByIndex)
                .flatMap { [$0.label, $0.value as? String ?? ""] }.joined(separator: " ")
            XCTAssertTrue(content.contains(expected), "\(identifier) must report its fail-closed state")
        }
        for suffix in ["signIn.google", "signIn.apple", "signIn.email", "purchase.recognize",
                       "entitlement.refresh", "licence.activate", "plans.view", "plan.change",
                       "subscription.manage", "subscription.cancel"] {
            try pass11RequirePID(app, pid: pid, context: "checking Account capability \(suffix)")
            XCTAssertFalse(
                element("settings.account.\(suffix)", in: settings).exists,
                "Unavailable account action \(suffix) must not appear as a dead end"
            )
        }
        attachUIState("account-truthful-local-workspace", app: app, window: settings)
    }

    @MainActor
    func testPass11ActivitySearchFilterPauseFollowAndCopy() throws {
        let app = pass11ControlApplication()
        app.launch()
        defer { app.terminate() }
        let window = try exactMainWindow(in: app)
        let pid = try pass11ControlPID(app)
        try pass11ControlClick("sidebar.activity", in: window, app: app, pid: pid)
        _ = try requiredUniqueElement("screen.activity", in: window)
        guard element("activity.pause", in: window).exists else {
            attachUIState("pass11-activity-empty-controls-inapplicable", app: app, window: window)
            throw XCTSkip("Activity has no events; filter/pause/follow/copy are not applicable to this fixture")
        }
        for identifier in ["activity.pause", "activity.followNewest"] {
            let toggle = try requiredUniqueElement(identifier, in: window)
            guard let initial = nativeToggleState(from: toggle.value) else {
                throw contractViolation("\(identifier) did not expose a native Boolean value")
            }
            defer {
                do { try pass11RestoreToggle(identifier, initial: initial, in: window, app: app, pid: pid) }
                catch { XCTFail("Could not restore \(identifier): \(error)") }
            }
            try pass11ControlClick(identifier, in: window, app: app, pid: pid)
            try pass11Wait(app, pid: pid, context: "waiting for \(identifier) toggle") {
                self.nativeToggleState(from: toggle.value) == !initial
            }
            attachUIState("pass11-\(identifier)-changed", app: app, window: window)
            try pass11RestoreToggle(identifier, initial: initial, in: window, app: app, pid: pid)
        }
        let filter = try requiredUniqueElement("activity.filter.severity", in: window)
        guard let initialFilter = filter.value as? String, !initialFilter.isEmpty else {
            throw contractViolation("Activity filter did not expose its selected option")
        }
        let options = ["All", "Info", "Success", "Warnings & errors", "Transfers", "On-device assistance"]
        guard let initialIndex = options.firstIndex(of: initialFilter) else {
            throw contractViolation("Activity filter exposed an unknown option: \(initialFilter)")
        }
        // Native menus have no app-defined immutable option IDs. Exercise their
        // documented order through keys, including the final-option boundary.
        let movesUp = initialIndex == options.count - 1
        let targetFilter = options[initialIndex + (movesUp ? -1 : 1)]
        var filterNeedsRestoration = false
        defer {
            if filterNeedsRestoration {
                do {
                    if (filter.value as? String) == targetFilter {
                        try pass11MoveActivityFilter(up: !movesUp, in: window, app: app, pid: pid)
                    }
                    try pass11Wait(app, pid: pid, context: "restoring Activity severity after interruption") {
                        (filter.value as? String) == initialFilter
                    }
                } catch { XCTFail("Could not restore Activity severity: \(error)") }
            }
        }
        filterNeedsRestoration = true
        try pass11MoveActivityFilter(up: movesUp, in: window, app: app, pid: pid)
        try pass11Wait(app, pid: pid, context: "waiting for Activity severity selection") {
            (filter.value as? String) == targetFilter
        }
        attachUIState("pass11-activity-filter-changed", app: app, window: window)
        try pass11MoveActivityFilter(up: !movesUp, in: window, app: app, pid: pid)
        try pass11Wait(app, pid: pid, context: "restoring Activity severity selection") {
            (filter.value as? String) == initialFilter
        }
        filterNeedsRestoration = false
        let search = try pass11OnlyVisibleSearchField(window)
        let initialSearch = search.value as? String ?? ""
        defer {
            do { try pass11ReplaceText(initialSearch, field: search, app: app, pid: pid) }
            catch { XCTFail("Could not restore Activity search: \(error)") }
        }
        try pass11ReplaceText("pass11-no-matching-event-\(UUID().uuidString)", field: search, app: app, pid: pid)
        XCTAssertTrue(window.staticTexts["No matching activity"].waitForExistence(timeout: 5))
        // Search narrows the list only. A full report must still be available
        // even when no current rows match. Keep the existing clipboard guard.
        let fullReport = try requiredUniqueElement("activity.copyReport", in: window)
        XCTAssertTrue(fullReport.isEnabled)
        attachUIState("pass11-activity-no-matching-search", app: app, window: window)
        try pass11ReplaceText(initialSearch, field: search, app: app, pid: pid)
        try pass11ExerciseCopy("activity.copyReport", in: window, app: app, pid: pid)
    }

    @MainActor
    func testPass11DiagnosticsRunChecksAndCopyReport() throws {
        let app = pass11ControlApplication()
        app.launch()
        defer { app.terminate() }
        let window = try exactMainWindow(in: app)
        let pid = try pass11ControlPID(app)
        try pass11ControlClick("sidebar.diagnostics", in: window, app: app, pid: pid)
        let run = try requiredUniqueElement("diagnostics.runAll", in: window)
        try pass11Wait(app, pid: pid, context: "waiting for diagnostics authority", timeout: 30) { run.isEnabled }
        let before = run.value as? String
        try pass11ControlClick("diagnostics.runAll", in: window, app: app, pid: pid)
        try pass11Wait(app, pid: pid, context: "observing diagnostics start", timeout: 5) {
            run.label == "Running network checks" || (run.value as? String) != before || !run.isEnabled
        }
        attachUIState("pass11-diagnostics-running", app: app, window: window)
        try pass11Wait(app, pid: pid, context: "waiting for diagnostics completion", timeout: 60) {
            run.isEnabled && run.label == "Run network checks"
                && self.element("diagnostics.copyReport", in: window).exists
        }
        try pass11ExerciseCopy("diagnostics.copyReport", in: window, app: app, pid: pid)
        attachUIState("pass11-diagnostics-completed", app: app, window: window)
        // The resulting Ready/Blocked/Review state is evidence, not a required
        // success value. This UI test does not upgrade operational gate status.
    }

    @MainActor
    func testPass11DownloadsInvalidDraftAndCancelPreserveSources() throws {
        let app = pass11ControlApplication()
        app.launch()
        defer { app.terminate() }
        let window = try exactMainWindow(in: app)
        let pid = try pass11ControlPID(app)
        try pass11ControlClick("sidebar.downloads", in: window, app: app, pid: pid)
        let addSource = try requiredUniqueElement("downloads.addSource", in: window)
        try pass11Wait(app, pid: pid, context: "waiting for custom-source editing authority", timeout: 30) {
            addSource.isEnabled
        }
        let before = pass11Identifiers(prefix: "downloads.source.", in: window)
        try pass11ControlClick("downloads.addSource", in: window, app: app, pid: pid)
        let sheet = try pass11Sheet(containing: "downloads.sourceEditor.name", in: window, app: app, pid: pid)
        let add = try requiredUniqueElement("downloads.sourceEditor.add", in: sheet)
        XCTAssertFalse(add.isEnabled, "An untrusted draft must not be submitted")
        let name = try requiredUniqueElement("downloads.sourceEditor.name", in: sheet)
        try pass11ReplaceText("Pass 11 disposable unsaved draft", field: name, app: app, pid: pid)
        let size = try requiredUniqueElement("downloads.sourceEditor.byteCount", in: sheet)
        try pass11ReplaceText("invalid-size", field: size, app: app, pid: pid)
        // The deliberately nonnumeric size fails locally before request creation;
        // no source installation or network request can be issued by submit().
        try pass11RevealInForm("downloads.sourceEditor.confirmTrust", in: sheet, app: app, pid: pid)
        try pass11ControlClick("downloads.sourceEditor.confirmTrust", in: sheet, app: app, pid: pid)
        try pass11ControlClick("downloads.sourceEditor.add", in: sheet, app: app, pid: pid)
        XCTAssertTrue(sheet.staticTexts["Enter valid HTTPS source and provenance URLs plus the ISO's exact byte count."]
            .waitForExistence(timeout: 5))
        attachUIState("pass11-download-source-invalid-draft", app: app, window: window)
        try pass11ControlClick("downloads.sourceEditor.cancel", in: sheet, app: app, pid: pid)
        try pass11Wait(app, pid: pid, context: "closing invalid download source draft") { !sheet.exists }
        XCTAssertEqual(pass11Identifiers(prefix: "downloads.source.", in: window), before)
        attachUIState("pass11-download-source-cancelled", app: app, window: window)
    }

    @MainActor
    func testCommandPaletteKeyboardNavigationAndEscapeAtMinimumWindow() throws {
        let app = revampControlApplication(windowSize: "900x620")
        app.launch()
        defer { app.terminate() }
        let window = try exactMainWindow(in: app)
        let pid = try pass11ControlPID(app)
        let palette = try revampOpenCommandPalette(app: app, window: window, pid: pid)
        XCTAssertTrue(window.frame.contains(palette.frame), "The palette must fit the minimum window")
        let search = try requiredUniqueElement("palette.search", in: palette)
        try pass11ReplaceText("Quick Actions", field: search, app: app, pid: pid)
        let commands = palette.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "palette.result."))
        try pass11Wait(app, pid: pid, context: "selecting the first enabled palette command") {
            commands.allElementsBoundByIndex.filter(\.isSelected).count == 1
        }
        let initialSelection = commands.allElementsBoundByIndex.filter(\.isSelected).map(\.identifier)
        let enabledCount = commands.allElementsBoundByIndex.filter(\.isEnabled).count
        try performKeyCommand(.downArrow, modifiers: [], app: app, window: window,
                              context: "moving the palette selection down")
        if enabledCount > 1 {
            try pass11Wait(app, pid: pid, context: "observing the changed keyboard selection") {
                commands.allElementsBoundByIndex.filter(\.isSelected).map(\.identifier) != initialSelection
            }
        }
        try performKeyCommand(.upArrow, modifiers: [], app: app, window: window,
                              context: "moving the palette selection up")
        try pass11Wait(app, pid: pid, context: "restoring the initial keyboard selection") {
            commands.allElementsBoundByIndex.filter(\.isSelected).map(\.identifier) == initialSelection
        }
        try pass11ReplaceText("Network & Services", field: search, app: app, pid: pid)
        let network = try requiredUniqueElement("palette.result.destination.network", in: palette)
        XCTAssertTrue(network.isEnabled)
        try performKeyCommand(.return, modifiers: [], app: app, window: window,
                              context: "opening the selected palette destination")
        try pass11Wait(app, pid: pid, context: "closing palette before destination navigation") { !palette.exists }
        _ = try requiredUniqueElement("screen.network", in: window)
        XCTAssertEqual(window.descendants(matching: .sheet).count, 0)
        attachUIState("command-palette-keyboard-network", app: app, window: window)

        let reopened = try revampOpenCommandPalette(app: app, window: window, pid: pid)
        let reopenedSearch = try requiredUniqueElement("palette.search", in: reopened)
        try pass11ReplaceText("no-matching-command-\(UUID().uuidString)", field: reopenedSearch, app: app, pid: pid)
        _ = try requiredUniqueElement("palette.empty", in: reopened)
        try performKeyCommand(.escape, modifiers: [], app: app, window: window,
                              context: "cancelling a palette search with Escape")
        try pass11Wait(app, pid: pid, context: "closing cancelled palette") { !reopened.exists }
        _ = try requiredUniqueElement("screen.network", in: window)
        XCTAssertEqual(window.descendants(matching: .sheet).count, 0)
        attachUIState("command-palette-escape-preserves-route", app: app, window: window)
    }

    @MainActor
    func testCommandPaletteFindsExistingImageAndRevealsDetails() throws {
        let app = revampControlApplication(windowSize: "900x620")
        app.launch()
        defer { app.terminate() }
        let window = try exactMainWindow(in: app)
        let pid = try pass11ControlPID(app)
        try performKeyCommand("2", modifiers: .command, app: app, window: window,
                              context: "opening the real image library for palette coverage")
        _ = try requiredUniqueElement("screen.images", in: window)
        if element("images.emptyState", in: window).exists {
            throw XCTSkip("Existing-image palette coverage requires real media in the current library; no fixture is installed by this test.")
        }

        let palette = try revampOpenCommandPalette(app: app, window: window, pid: pid)
        let search = try requiredUniqueElement("palette.search", in: palette)
        try pass11ReplaceText("Images", field: search, app: app, pid: pid)
        let imageRows = palette.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "palette.result.image."))
        try pass11Wait(app, pid: pid, context: "finding loaded image results in the palette") { imageRows.count > 0 }
        guard let row = imageRows.allElementsBoundByIndex.first(where: \.isHittable) else {
            throw contractViolation("The populated catalog exposed no hittable image search result")
        }
        let imageResultID = row.identifier
        let imageName = row.label
        XCTAssertFalse(imageName.isEmpty, "Search must expose the actual catalog image name")
        try performKeyCommand(.escape, modifiers: [], app: app, window: window,
                              context: "closing the palette before setting a library filter")
        try pass11Wait(app, pid: pid, context: "closing the first image search") { !palette.exists }
        let librarySearch = try revampLibrarySearchField(in: window)
        let noMatchQuery = "no-matching-image-\(UUID().uuidString)"
        try pass11ReplaceText(noMatchQuery, field: librarySearch, app: app, pid: pid)
        // Changing the results container must not replace the header's native
        // field editor. Clear and type again through the current first responder,
        // without another click that could conceal lost keyboard focus.
        try pass11RequirePID(app, pid: pid, context: "clearing the no-match query without refocusing")
        app.typeKey("a", modifierFlags: .command)
        app.typeKey(.delete, modifierFlags: [])
        try pass11Wait(app, pid: pid, context: "restoring matching results without refocusing") {
            (librarySearch.value as? String ?? "") == ""
        }
        app.typeText(noMatchQuery)
        try pass11Wait(app, pid: pid, context: "retaining search focus through results replacement") {
            (librarySearch.value as? String ?? "") == noMatchQuery
        }
        try performKeyCommand("1", modifiers: .command, app: app, window: window,
                              context: "leaving a filtered library before a palette reveal")
        _ = try requiredUniqueElement("screen.overview", in: window)

        let reopened = try revampOpenCommandPalette(app: app, window: window, pid: pid)
        let reopenedSearch = try requiredUniqueElement("palette.search", in: reopened)
        try pass11ReplaceText(imageName, field: reopenedSearch, app: app, pid: pid)
        try pass11ControlClick(imageResultID, in: reopened, app: app, pid: pid)
        try pass11Wait(app, pid: pid, context: "closing palette before revealing image details") { !reopened.exists }
        let details = try pass11Sheet(containing: "inspector.compact.done", in: window, app: app, pid: pid)
        XCTAssertEqual(window.descendants(matching: .sheet).count, 1,
                       "Image details must replace the palette rather than stack beside it")
        let title = details.staticTexts.matching(NSPredicate(format: "label == %@ OR value == %@", imageName, imageName))
        try pass11Wait(app, pid: pid, context: "revealing the chosen catalog image") { title.count == 1 }
        attachUIState("command-palette-existing-image-details", app: app, window: window)
        try pass11ControlClick("inspector.compact.done", in: details, app: app, pid: pid)
        try pass11Wait(app, pid: pid, context: "closing image details") { !details.exists }
        _ = try requiredUniqueElement("screen.images", in: window)
        XCTAssertEqual(try revampLibrarySearchField(in: window).value as? String, "",
                       "A palette reveal must clear a filter that would hide its target")
    }

    @MainActor
    func testImageLibrarySearchPreservesFocusAcrossControlsResize() throws {
        let app = revampControlApplication(windowSize: "1420x880")
        app.launch()
        defer { app.terminate() }
        let window = try exactMainWindow(in: app)
        let pid = try pass11ControlPID(app)
        try performKeyCommand("2", modifiers: .command, app: app, window: window,
                              context: "opening the library before adaptive search coverage")
        _ = try requiredUniqueElement("screen.images", in: window)
        if element("images.emptyState", in: window).exists {
            throw XCTSkip("Adaptive search coverage requires real catalog media; this test does not install fixtures.")
        }
        // Both layout states must actually be exercised. Checking the query
        // alone would miss a test that never crossed the controls breakpoint.
        XCTAssertFalse(element("images.view.compact", in: window).exists)
        let search = try revampLibrarySearchField(in: window)
        var query = "adaptive-search-\(UUID().uuidString)"
        try pass11ReplaceText(query, field: search, app: app, pid: pid)
        app.typeKey(.leftArrow, modifierFlags: [])
        var caretOffset = query.count - 1
        for size in [CGSize(width: 900, height: 620), CGSize(width: 1_420, height: 880)] {
            try resize(app: app, to: size)
            let isCompact = size.width == 900
            try pass11Wait(app, pid: pid, context: "observing the changed search-controls layout") {
                element("images.view.compact", in: window).exists == isCompact
            }
            XCTAssertEqual(try revampLibrarySearchField(in: window).value as? String, query)
            try pass11RequirePID(app, pid: pid, context: "continuing search editing after reflow")
            // App-scoped input uses the current first responder; re-clicking a
            // field here would conceal the focus loss that this test guards.
            let insertion = "-continued"
            let index = query.index(query.startIndex, offsetBy: caretOffset)
            query.insert(contentsOf: insertion, at: index)
            caretOffset += insertion.count
            app.typeText(insertion)
            try pass11Wait(app, pid: pid, context: "retaining search focus after controls reflow") {
                (search.value as? String ?? "") == query
            }
            XCTAssertEqual(window.descendants(matching: .sheet).count, 0)
        }
        attachUIState("image-search-focus-after-adaptive-controls", app: app, window: window)
    }

    @MainActor
    func testSetupAssistantCancelPreservesExistingProfiles() throws {
        let app = revampControlApplication(windowSize: "900x620")
        app.launch()
        defer { app.terminate() }
        let window = try exactMainWindow(in: app)
        let pid = try pass11ControlPID(app)
        try performKeyCommand("5", modifiers: .command, app: app, window: window,
                              context: "opening Profiles before assistant cancellation")
        _ = try requiredUniqueElement("screen.profiles", in: window)
        let before = pass11Identifiers(prefix: "profiles.select.", in: window)
        try performKeyCommand("1", modifiers: .command, app: app, window: window,
                              context: "opening the assistant through a global palette command")
        _ = try requiredUniqueElement("screen.overview", in: window)
        let palette = try revampOpenCommandPalette(app: app, window: window, pid: pid)
        let paletteSearch = try requiredUniqueElement("palette.search", in: palette)
        try pass11ReplaceText("Create Boot Profile", field: paletteSearch, app: app, pid: pid)
        try pass11ControlClick("palette.result.createProfile", in: palette, app: app, pid: pid)
        try pass11Wait(app, pid: pid, context: "closing palette before presenting the setup assistant") { !palette.exists }
        let assistant = try pass11Sheet(containing: "setupAssistant.cancel", in: window, app: app, pid: pid)
        XCTAssertEqual(window.descendants(matching: .sheet).count, 1)
        _ = try requiredUniqueElement("setupAssistant.image", in: assistant)
        _ = try requiredUniqueElement("setupAssistant.installation", in: assistant)
        _ = try requiredUniqueElement("setupAssistant.firmware", in: assistant)
        _ = try requiredUniqueElement("setupAssistant.reviewDraft", in: assistant)
        XCTAssertTrue(assistant.staticTexts["Opens an unsaved, disabled draft"].exists)
        try pass11RevealInForm("setupAssistant.profileName", in: assistant, app: app, pid: pid)
        let name = try requiredUniqueElement("setupAssistant.profileName", in: assistant)
        try pass11ReplaceText("Unsaved assistant cancellation \(UUID().uuidString)", field: name, app: app, pid: pid)
        attachUIState("setup-assistant-unsaved-choices", app: app, window: window)
        try pass11ControlClick("setupAssistant.cancel", in: assistant, app: app, pid: pid)
        try pass11Wait(app, pid: pid, context: "cancelling assistant choices") { !assistant.exists }
        XCTAssertFalse(element("profiles.editor.name", in: window).exists)
        XCTAssertEqual(pass11Identifiers(prefix: "profiles.select.", in: window), before)
        attachUIState("setup-assistant-cancel-preserves-profiles", app: app, window: window)
    }

    @MainActor
    func testSetupAssistantReviewDraftAndEditorCancelPreserveExistingProfiles() throws {
        try proveSetupAssistantDraftReviewAndCancel(windowSize: "1420x880")
    }

    @MainActor
    func testSetupAssistantProfileEditorFitsMinimumWindow() throws {
        try proveSetupAssistantDraftReviewAndCancel(windowSize: "900x620")
    }

    @MainActor
    private func proveSetupAssistantDraftReviewAndCancel(windowSize: String) throws {
        let app = revampControlApplication(windowSize: windowSize)
        app.launch()
        defer { app.terminate() }
        let window = try exactMainWindow(in: app)
        let pid = try pass11ControlPID(app)
        try performKeyCommand("2", modifiers: .command, app: app, window: window,
                              context: "checking for real media before assistant draft review")
        _ = try requiredUniqueElement("screen.images", in: window)
        if element("images.emptyState", in: window).exists {
            throw XCTSkip("Assistant draft review requires a real catalog image; cancellation coverage remains independent.")
        }
        try performKeyCommand("5", modifiers: .command, app: app, window: window,
                              context: "opening Profiles before assistant draft review")
        _ = try requiredUniqueElement("screen.profiles", in: window)
        let before = pass11Identifiers(prefix: "profiles.select.", in: window)
        try pass11ControlClick("profiles.setupAssistant", in: window, app: app, pid: pid)
        let assistant = try pass11Sheet(containing: "setupAssistant.reviewDraft", in: window, app: app, pid: pid)
        try pass11RevealInForm("setupAssistant.profileName", in: assistant, app: app, pid: pid)
        let name = try requiredUniqueElement("setupAssistant.profileName", in: assistant)
        let draftName = "Unsaved assistant review \(UUID().uuidString)"
        try pass11ReplaceText(draftName, field: name, app: app, pid: pid)
        let review = try requiredUniqueElement("setupAssistant.reviewDraft", in: assistant)
        try pass11Wait(app, pid: pid, context: "waiting for the attended draft review choice") { review.isEnabled }
        // Deterministic review works without invoking the optional model. Do
        // not generate advice, save the draft, enable it, or start the server.
        try pass11ControlClick("setupAssistant.reviewDraft", in: assistant, app: app, pid: pid)
        try pass11Wait(app, pid: pid, context: "closing assistant before the profile editor") { !assistant.exists }
        let editor = try pass11Sheet(containing: "profiles.editor.name", in: window, app: app, pid: pid)
        XCTAssertEqual(window.descendants(matching: .sheet).count, 1)
        XCTAssertTrue(window.frame.insetBy(dx: -2, dy: -2).contains(editor.frame),
                      "The profile editor must fit the workspace, including its persistent action footer")
        for identifier in ["profiles.editor.cancel", "profiles.editor.save"] {
            let action = try requiredUniqueElement(identifier, in: editor)
            XCTAssertTrue(editor.frame.contains(action.frame), "\(identifier) must remain inside the editor")
            XCTAssertTrue(action.isHittable, "\(identifier) must remain reachable without scrolling the form")
        }
        let editorName = try requiredUniqueElement("profiles.editor.name", in: editor)
        XCTAssertEqual(editorName.value as? String, draftName)
        try pass11RevealInForm("profiles.editor.enabled", in: editor, app: app, pid: pid)
        let enabled = try requiredUniqueElement("profiles.editor.enabled", in: editor)
        XCTAssertEqual(nativeToggleState(from: enabled.value), false, "An assistant draft must begin disabled")
        try pass11RevealInForm("profiles.editor.default", in: editor, app: app, pid: pid)
        let defaultEntry = try requiredUniqueElement("profiles.editor.default", in: editor)
        XCTAssertEqual(nativeToggleState(from: defaultEntry.value), false, "An assistant draft must not become the default")
        attachUIState("setup-assistant-disabled-profile-draft", app: app, window: window)
        try pass11ControlClick("profiles.editor.cancel", in: editor, app: app, pid: pid)
        try pass11Wait(app, pid: pid, context: "cancelling the reviewed assistant draft") { !editor.exists }
        XCTAssertEqual(pass11Identifiers(prefix: "profiles.select.", in: window), before)
        attachUIState("setup-assistant-editor-cancel-preserves-profiles", app: app, window: window)
    }

    @MainActor
    func testProfilesClientMenuPopoverAtMinimumWindow() throws {
        let app = revampControlApplication(windowSize: "900x620")
        app.launch()
        defer { app.terminate() }
        let window = try exactMainWindow(in: app)
        try performKeyCommand("5", modifiers: .command, app: app, window: window,
                              context: "opening compact Profiles")
        _ = try requiredUniqueElement("screen.profiles", in: window)
        _ = try requiredUniqueElement("profiles.menuPreview", in: window)
        try proveProfilesClientMenu(app: app, window: window, context: "minimum window")
        _ = try requiredUniqueElement("screen.profiles", in: window)
        XCTAssertEqual(window.descendants(matching: .sheet).count, 0)
    }

    @MainActor
    private func revampControlApplication(windowSize: String) -> XCUIApplication {
        let app = productionApplication()
        app.launchArguments += [
            "-ApplePersistenceIgnoreState", "YES", "-PXEaseUITestWindowSize", windowSize,
            Self.uiTestInspectorPresentedArgument, "false",
        ]
        return app
    }

    @MainActor
    private func revampOpenCommandPalette(
        app: XCUIApplication, window: XCUIElement, pid: pid_t
    ) throws -> XCUIElement {
        try performKeyCommand("k", modifiers: .command, app: app, window: window,
                              context: "opening the native command palette")
        let palette = try pass11Sheet(containing: "palette.search", in: window, app: app, pid: pid)
        XCTAssertEqual(window.descendants(matching: .sheet).count, 1)
        _ = try requiredUniqueElement("palette.sheet", in: palette)
        _ = try requiredUniqueElement("palette.results", in: palette)
        _ = try requiredUniqueElement("palette.close", in: palette)
        return palette
    }

    @MainActor
    private func revampLibrarySearchField(in window: XCUIElement) throws -> XCUIElement {
        let container = try requiredUniqueElement("images.searchControl", in: window)
        let fields = container.descendants(matching: .any).matching(NSPredicate(
            format: "elementType == %d OR elementType == %d",
            XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.searchField.rawValue
        ))
        guard fields.count == 1 else {
            throw contractViolation("Image Library search must expose one native text field; found \(fields.count)")
        }
        return fields.element(boundBy: 0)
    }

    @MainActor
    func testPass11ProfileDraftCancelPreservesExistingProfiles() throws {
        let app = pass11ControlApplication()
        app.launch()
        defer { app.terminate() }
        let window = try exactMainWindow(in: app)
        let pid = try pass11ControlPID(app)
        try pass11ControlClick("sidebar.profiles", in: window, app: app, pid: pid)
        let before = pass11Identifiers(prefix: "profiles.select.", in: window)
        let create = try requiredUniqueElement("profiles.create", in: window)
        try pass11Wait(app, pid: pid, context: "waiting for profile draft authority", timeout: 30) { create.isEnabled }
        try pass11ControlClick("profiles.create", in: window, app: app, pid: pid)
        let sheet = try pass11Sheet(containing: "profiles.editor.name", in: window, app: app, pid: pid)
        let name = try requiredUniqueElement("profiles.editor.name", in: sheet)
        try pass11ReplaceText("Pass 11 disposable unsaved draft", field: name, app: app, pid: pid)
        attachUIState("pass11-profile-unsaved-draft", app: app, window: window)
        try pass11ControlClick("profiles.editor.cancel", in: sheet, app: app, pid: pid)
        try pass11Wait(app, pid: pid, context: "closing unsaved profile draft") { !sheet.exists }
        XCTAssertEqual(pass11Identifiers(prefix: "profiles.select.", in: window), before)
        attachUIState("pass11-profile-draft-cancelled", app: app, window: window)
    }

    @MainActor
    private func pass11ControlApplication() -> XCUIApplication {
        let app = productionApplication()
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES", "-PXEaseUITestWindowSize", "1420x880"]
        return app
    }

    @MainActor
    private func pass11ControlPID(_ app: XCUIApplication) throws -> pid_t {
        try requireRunningForeground(app, context: "recording the control-action process")
        guard let running = NSWorkspace.shared.frontmostApplication,
              running.bundleIdentifier == "dev.pxestudio.app",
              NSRunningApplication.runningApplications(withBundleIdentifier: "dev.pxestudio.app").count == 1 else {
            throw contractViolation("Foreground process did not match the test application's bundle identifier")
        }
        return running.processIdentifier
    }

    @MainActor
    private func pass11RequirePID(_ app: XCUIApplication, pid: pid_t, context: String) throws {
        try requireRunningForeground(app, context: context)
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier == pid, front.bundleIdentifier == "dev.pxestudio.app" else {
            throw contractViolation("Original IPXease PID \(pid) lost foreground ownership while \(context)")
        }
    }

    @MainActor
    private func pass11Wait(_ app: XCUIApplication, pid: pid_t, context: String,
                            timeout: TimeInterval = 5, condition: () -> Bool) throws {
        let deadline = Date(timeIntervalSinceNow: timeout)
        repeat {
            try pass11RequirePID(app, pid: pid, context: context)
            if condition() { return }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        } while Date() < deadline
        throw contractViolation("Timed out while \(context)")
    }

    @MainActor
    private func pass11ControlClick(_ identifier: String, in root: XCUIElement,
                                    app: XCUIApplication, pid: pid_t,
                                    beforeClick: () throws -> Void = {},
                                    afterClick: () -> Void = {}) throws {
        try pass11RequirePID(app, pid: pid, context: "clicking \(identifier)")
        let target = try requiredUniqueElement(identifier, in: root)
        try waitForStableHittableFrame(of: target)
        try pass11RequirePID(app, pid: pid, context: "sending input to \(identifier)")
        let settled = try requiredUniqueElement(identifier, in: root)
        guard settled.isEnabled && settled.isHittable else {
            throw contractViolation("\(identifier) is not an enabled hittable control")
        }
        try beforeClick()
        settled.click()
        afterClick()
        try pass11RequirePID(app, pid: pid, context: "after clicking \(identifier)")
    }

    @MainActor
    private func pass11OpenSettings(_ app: XCUIApplication, main: XCUIElement, pid: pid_t) throws -> XCUIElement {
        try pass11ControlClick("sidebar.settings", in: main, app: app, pid: pid)
        let window = try requiredUniqueWindow("com_apple_SwiftUI_Settings_window", in: app)
        try pass11RequirePID(app, pid: pid, context: "binding Settings")
        return window
    }

    @MainActor
    private func pass11ResizeSettings(_ settings: XCUIElement, app: XCUIApplication,
                                      pid: pid_t, to size: CGSize) throws {
        let context = "resizing Settings to \(Int(size.width))×\(Int(size.height))"
        try pass11RequirePID(app, pid: pid, context: context)
        try bringWindowToFront(settings, app: app, context: context)
        let application = AXUIElementCreateApplication(pid)
        guard let windows = try pass11NativeAXAttribute(kAXWindowsAttribute, of: application) as? [AXUIElement] else {
            throw contractViolation("Native Settings window enumeration is unavailable")
        }
        let nativeSettings = try windows.filter {
            try pass11NativeAXAttribute(kAXIdentifierAttribute, of: $0) as? String == "com_apple_SwiftUI_Settings_window"
        }
        guard nativeSettings.count == 1, settings.exists else {
            throw contractViolation("Native Settings resize requires the exact unique Settings window")
        }
        var requested = size
        guard let value = AXValueCreate(.cgSize, &requested) else {
            throw contractViolation("Cannot encode the requested Settings size")
        }
        try pass11RequirePID(app, pid: pid, context: "sending the native Settings resize")
        let result = AXUIElementSetAttributeValue(nativeSettings[0], kAXSizeAttribute as CFString, value)
        guard result == .success else {
            throw contractViolation("Native Settings resize failed with AX error \(result.rawValue)")
        }
        try pass11Wait(app, pid: pid, context: context, timeout: 5) {
            abs(settings.frame.width - size.width) <= 1
                && abs(settings.frame.height - size.height) <= 1
        }
        XCTAssertEqual(settings.frame.width, size.width, accuracy: 1)
        XCTAssertEqual(settings.frame.height, size.height, accuracy: 1)
        XCTAssertEqual(settingsSidebarToggleQuery(in: settings).count, 1,
                       "Resizing Settings must preserve its single native sidebar toggle")
        assertNativeSettingsSidebarTogglePlacement(try settingsSidebarToggle(in: settings), in: settings)
        try pass11RequirePID(app, pid: pid, context: "after the native Settings resize")
    }

    @MainActor
    private func pass11RestoreToggle(_ identifier: String, initial: Bool, in root: XCUIElement,
                                     app: XCUIApplication, pid: pid_t) throws {
        try pass11RequirePID(app, pid: pid, context: "restoring \(identifier)")
        let toggle = try requiredUniqueElement(identifier, in: root)
        guard let current = nativeToggleState(from: toggle.value) else {
            throw contractViolation("\(identifier) lost its native Boolean accessibility value")
        }
        if current != initial { try pass11ControlClick(identifier, in: root, app: app, pid: pid) }
        try pass11Wait(app, pid: pid, context: "verifying restored \(identifier)") {
            self.nativeToggleState(from: toggle.value) == initial
        }
        if identifier == "settings.aiFeatures.gemmaAssistance" {
            try pass11WaitForGemmaSettlement(in: root, app: app, pid: pid)
        }
    }

    @MainActor
    private func pass11WaitForGemmaSettlement(in root: XCUIElement, app: XCUIApplication, pid: pid_t) throws {
        let status = try requiredUniqueElement("settings.aiFeatures.modelStatus", in: root)
        try pass11Wait(app, pid: pid, context: "waiting for Gemma policy confirmation", timeout: 30) {
            !status.label.contains("Turning on") && !status.label.contains("Turning off")
        }
        guard !status.label.contains("not confirmed"),
              !status.label.contains("Status unavailable"),
              !status.label.contains("Service status unavailable") else {
            throw contractViolation("Gemma policy was not confirmed: \(status.label)")
        }
    }

    @MainActor
    private func pass11SelectedAppearance(_ picker: XCUIElement) throws -> String {
        let choices = picker.descendants(matching: .any).allElementsBoundByIndex.filter {
            ["System", "Light", "Dark"].contains($0.label)
                && ($0.elementType == .radioButton || $0.elementType == .button)
        }
        let selected = choices.filter { $0.isSelected || nativeToggleState(from: $0.value) == true }
        guard choices.count == 3, selected.count == 1 else {
            throw contractViolation("Appearance must expose three native segments with exactly one selected")
        }
        return selected[0].label
    }

    @MainActor
    private func pass11SelectedAppIcon(in root: XCUIElement) throws -> String {
        let prefix = Self.appIconChoiceIdentifierPrefix
        let choices = root.descendants(matching: .button).matching(
            NSPredicate(format: "identifier BEGINSWITH %@", prefix)
        ).allElementsBoundByIndex
        let expectedIdentifiers = Set(Self.appIconVariants.map { prefix + $0 })
        guard choices.count == expectedIdentifiers.count,
              Set(choices.map(\.identifier)) == expectedIdentifiers else {
            throw contractViolation("App icon must expose exactly one native button for each of its six choices")
        }
        let selected = choices.filter { ($0.value as? String) == "Selected" }
        guard selected.count == 1,
              choices.allSatisfy({ ["Selected", "Not selected"].contains($0.value as? String ?? "") }) else {
            throw contractViolation("App icon choices must expose exactly one Selected accessibility value")
        }
        return String(selected[0].identifier.dropFirst(prefix.count))
    }

    @MainActor
    private func pass11SelectAppIcon(_ variant: String, in root: XCUIElement,
                                    app: XCUIApplication, pid: pid_t) throws {
        guard Self.appIconVariants.contains(variant) else {
            throw contractViolation("Unknown app icon choice \(variant)")
        }
        try pass11ControlClick(Self.appIconChoiceIdentifierPrefix + variant,
                               in: root, app: app, pid: pid)
        try pass11Wait(app, pid: pid, context: "waiting for app icon \(variant)") {
            (try? self.pass11SelectedAppIcon(in: root)) == variant
        }
    }

    @MainActor
    private func pass11ActivateUnselectedAppIconWithKeyboard(
        in settings: XCUIElement, app: XCUIApplication, pid: pid_t
    ) throws {
        // AppKit reports Keyboard Navigation, not the separate Accessibility
        // Full Keyboard Access setting. Preserve the host's existing policy.
        guard NSApplication.shared.isFullKeyboardAccessEnabled else {
            let evidence = XCTAttachment(string: """
            status=NOT_RUN
            phase=app-icon-keyboard-activation
            reason=Host Keyboard Navigation is disabled
            NSApplication.isFullKeyboardAccessEnabled=false
            Global keyboard policy was not changed. Icon button actions and baseline restoration continue.
            """)
            evidence.name = "pass11-app-icon-keyboard-activation"
            evidence.lifetime = .keepAlways
            add(evidence)
            return
        }
        let before = try pass11SelectedAppIcon(in: settings)
        guard let variant = Self.appIconVariants.first(where: { $0 != before }) else {
            throw contractViolation("Keyboard icon proof needs a different, unselected choice")
        }
        let identifier = Self.appIconChoiceIdentifierPrefix + variant
        let target = settings.buttons.matching(identifier: identifier)
        guard target.count == 1, target.element.isEnabled else {
            throw contractViolation("Keyboard icon proof requires one enabled native button")
        }
        try waitForStableHittableFrame(of: target.element)
        try bringWindowToFront(settings, app: app, context: "focusing Settings before keyboard icon proof")
        let application = AXUIElementCreateApplication(pid)
        var route = "existing-native-focus"
        var tabMoves = 0
        let deadline = Date(timeIntervalSinceNow: 8)
        while try pass11NativeFocusedIdentifier(application) != identifier,
              tabMoves < 12, Date() < deadline {
            try pass11RequirePID(app, pid: pid, context: "tabbing toward an unselected app icon")
            settings.typeKey(.tab, modifierFlags: [])
            tabMoves += 1
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
        if try pass11NativeFocusedIdentifier(application) == identifier {
            if tabMoves > 0 { route = "tab-navigation" }
        } else {
            // Native macOS Tab policy can omit buttons. Do not change the
            // user's global policy or count explicit focus as Tab coverage.
            let nativeTarget = try pass11NativeSettingsElement(identifier, application: application)
            try pass11RequirePID(app, pid: pid, context: "focusing the exact unselected app icon")
            let result = AXUIElementSetAttributeValue(nativeTarget, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            guard result == .success else {
                throw contractViolation("Native app icon focus failed with AX error \(result.rawValue)")
            }
            try pass11Wait(app, pid: pid, context: "observing exact native app icon focus", timeout: 2) {
                (try? self.pass11NativeFocusedIdentifier(application)) == identifier
            }
            route = "explicit-accessibility-focus"
        }
        guard try pass11SelectedAppIcon(in: settings) == before,
              try pass11NativeFocusedIdentifier(application) == identifier else {
            throw contractViolation("Native focus alone must preserve selection and remain on the exact icon button")
        }
        try pass11RequirePID(app, pid: pid, context: "activating the focused app icon with Space")
        settings.typeKey(.space, modifierFlags: [])
        try pass11Wait(app, pid: pid, context: "observing physical Space icon activation") {
            (try? self.pass11SelectedAppIcon(in: settings)) == variant
        }
        let evidence = XCTAttachment(string: """
        status=PASS
        NSApplication.isFullKeyboardAccessEnabled=true
        focusRoute=\(route)
        tabMoves=\(tabMoves)
        activation=physical-Space
        before=\(before)
        selected=\(variant)
        pid=\(pid)
        Global keyboard policy was not changed. Explicit accessibility focus is not Tab-navigation proof.
        """)
        evidence.name = "pass11-app-icon-keyboard-activation"
        evidence.lifetime = .keepAlways
        add(evidence)
        attachUIState("pass11-settings-only-app-icon-keyboard", app: app, window: settings)
    }

    @MainActor
    private func pass11NativeAXAttribute(_ attribute: String, of element: AXUIElement) throws -> CFTypeRef? {
        guard AXUIElementSetMessagingTimeout(element, 0.25) == .success else {
            throw contractViolation("Cannot bound the native accessibility focus query")
        }
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        if result == .noValue || result == .attributeUnsupported { return nil }
        guard result == .success else {
            throw contractViolation("Native accessibility query \(attribute) failed with AX error \(result.rawValue)")
        }
        return value
    }

    @MainActor
    private func pass11NativeFocusedIdentifier(_ application: AXUIElement) throws -> String? {
        guard let value = try pass11NativeAXAttribute(kAXFocusedUIElementAttribute, of: application) else { return nil }
        guard CFGetTypeID(value) == AXUIElementGetTypeID() else {
            throw contractViolation("Native focused element has an unexpected accessibility type")
        }
        let focused = value as! AXUIElement
        return try pass11NativeAXAttribute(kAXIdentifierAttribute, of: focused) as? String
    }

    @MainActor
    private func pass11NativeSettingsElement(_ identifier: String, application: AXUIElement) throws -> AXUIElement {
        guard let windows = try pass11NativeAXAttribute(kAXWindowsAttribute, of: application) as? [AXUIElement] else {
            throw contractViolation("Native Settings window enumeration is unavailable")
        }
        let settings = try windows.filter {
            try pass11NativeAXAttribute(kAXIdentifierAttribute, of: $0) as? String == "com_apple_SwiftUI_Settings_window"
        }
        guard settings.count == 1 else { throw contractViolation("Native Settings window is not unique") }
        var pending = settings
        var matches: [AXUIElement] = []
        var visited = 0
        let deadline = Date(timeIntervalSinceNow: 3)
        while let element = pending.popLast() {
            guard visited < 512, Date() < deadline else {
                throw contractViolation("Native icon focus lookup exceeded its bounded Settings traversal")
            }
            visited += 1
            if try pass11NativeAXAttribute(kAXIdentifierAttribute, of: element) as? String == identifier {
                matches.append(element)
            }
            if let children = try pass11NativeAXAttribute(kAXChildrenAttribute, of: element) as? [AXUIElement] {
                pending.append(contentsOf: children)
            }
        }
        guard matches.count == 1 else { throw contractViolation("Native icon focus target is not unique") }
        return matches[0]
    }

    @MainActor
    private func pass11SelectAppearance(_ title: String, in picker: XCUIElement,
                                        app: XCUIApplication, pid: pid_t) throws {
        try pass11RequirePID(app, pid: pid, context: "selecting appearance \(title)")
        let query = picker.descendants(matching: .any).matching(NSPredicate(
            format: "label == %@ AND (elementType == %d OR elementType == %d)",
            title, XCUIElement.ElementType.radioButton.rawValue, XCUIElement.ElementType.button.rawValue
        ))
        guard query.count == 1 else { throw contractViolation("Appearance segment \(title) is not unique") }
        let choice = query.element(boundBy: 0)
        try waitForStableHittableFrame(of: choice)
        try pass11RequirePID(app, pid: pid, context: "clicking appearance \(title)")
        choice.click()
        try pass11Wait(app, pid: pid, context: "waiting for appearance \(title)") {
            (try? self.pass11SelectedAppearance(picker)) == title
        }
    }

    @MainActor
    private func pass11MoveActivityFilter(up: Bool, in window: XCUIElement,
                                          app: XCUIApplication, pid: pid_t) throws {
        try pass11ControlClick("activity.filter.severity", in: window, app: app, pid: pid)
        try pass11RequirePID(app, pid: pid, context: "moving native Activity menu selection")
        window.typeKey(up ? .upArrow : .downArrow, modifierFlags: [])
        try pass11RequirePID(app, pid: pid, context: "confirming native Activity menu selection")
        window.typeKey(.return, modifierFlags: [])
        try pass11RequirePID(app, pid: pid, context: "after native Activity menu selection")
    }

    @MainActor
    private func pass11RevealInForm(_ identifier: String, in sheet: XCUIElement,
                                    app: XCUIApplication, pid: pid_t) throws {
        let query = sheet.descendants(matching: .any).matching(identifier: identifier)
        for _ in 0..<8 {
            try pass11RequirePID(app, pid: pid, context: "revealing \(identifier) inside its sheet")
            if query.count == 1, query.element(boundBy: 0).isHittable { return }
            let scrolls = sheet.descendants(matching: .scrollView).allElementsBoundByIndex.filter(\.isHittable)
            guard scrolls.count == 1 else {
                throw contractViolation("Sheet must expose one hittable form scroll view, found \(scrolls.count)")
            }
            scrolls[0].swipeUp()
        }
        throw contractViolation("Could not reveal \(identifier) within eight scoped form scrolls")
    }

    @MainActor
    private func pass11OnlyVisibleSearchField(_ root: XCUIElement) throws -> XCUIElement {
        let fields = root.descendants(matching: .searchField).allElementsBoundByIndex.filter(\.isHittable)
        guard fields.count == 1 else { throw contractViolation("Expected one visible route search field, found \(fields.count)") }
        return fields[0]
    }

    @MainActor
    private func pass11ReplaceText(_ text: String, field: XCUIElement, app: XCUIApplication, pid: pid_t) throws {
        try pass11RequirePID(app, pid: pid, context: "editing a scoped text field")
        try waitForStableHittableFrame(of: field)
        field.click()
        try pass11RequirePID(app, pid: pid, context: "selecting scoped text")
        field.typeKey("a", modifierFlags: .command)
        field.typeKey(.delete, modifierFlags: [])
        if !text.isEmpty { field.typeText(text) }
        try pass11RequirePID(app, pid: pid, context: "after editing scoped text")
        do {
            try pass11Wait(app, pid: pid, context: "verifying scoped text value") {
                (field.value as? String ?? "") == text
            }
        } catch {
            let evidence = XCTAttachment(string: "Field: \(field.identifier)\nExpected: \(text)\nObserved: \(String(describing: field.value))\n\(app.debugDescription)")
            evidence.name = "scoped-text-mismatch"
            evidence.lifetime = .keepAlways
            add(evidence)
            throw error
        }
    }

    @MainActor
    private func pass11Sheet(containing identifier: String, in window: XCUIElement,
                             app: XCUIApplication, pid: pid_t) throws -> XCUIElement {
        let query = window.descendants(matching: .sheet).containing(.any, identifier: identifier)
        try pass11Wait(app, pid: pid, context: "binding sheet containing \(identifier)") { query.count > 0 }
        guard query.count == 1 else { throw contractViolation("More than one sheet contains \(identifier)") }
        return query.element(boundBy: 0)
    }

    @MainActor
    private func pass11Identifiers(prefix: String, in root: XCUIElement) -> [String] {
        root.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
            .allElementsBoundByIndex.map(\.identifier).sorted()
    }

    @MainActor
    private func pass11ExerciseCopy(_ identifier: String, in root: XCUIElement,
                                    app: XCUIApplication, pid: pid_t) throws {
        try Self.preservingReportClipboard(.general) { before, after in
            try pass11ControlClick(identifier, in: root, app: app, pid: pid,
                                   beforeClick: before, afterClick: after)
        }
    }

    @MainActor
    fileprivate static func preservingReportClipboard(
        _ pasteboard: NSPasteboard,
        performCopy: (_ beforeClick: () throws -> Void, _ afterClick: () -> Void) throws -> Void
    ) throws {
        let initialCount = pasteboard.changeCount
        let unsafeSnapshot = UIAutomationContractViolation(
            message: "Cannot preserve all clipboard contents. Cancelled Copy."
        )
        // Materialize every representation before sending input. A partial
        // snapshot cannot restore a promised or unavailable format.
        guard let items = pasteboard.pasteboardItems else { throw unsafeSnapshot }
        let original = try items.map { item in
            let copy = NSPasteboardItem()
            guard !item.types.isEmpty else { throw unsafeSnapshot }
            for type in item.types {
                guard let data = item.data(forType: type), copy.setData(data, forType: type) else {
                    throw unsafeSnapshot
                }
            }
            return copy
        }
        var copiedCount: Int?
        defer {
            if let copiedCount, pasteboard.changeCount == copiedCount {
                let clearCount = pasteboard.clearContents()
                if !original.isEmpty, pasteboard.changeCount == clearCount, !pasteboard.writeObjects(original) {
                    XCTFail("Could not restore the original clipboard items")
                }
            }
        }
        try performCopy({
            guard pasteboard.changeCount == initialCount else { throw unsafeSnapshot }
        }, {
            // Activity and Diagnostics synchronously write bracketed reports.
            // Bind ownership once, before the post-click foreground check can
            // throw. Never adopt a later clipboard writer's change count.
            let count = pasteboard.changeCount
            guard count != initialCount, let text = pasteboard.string(forType: .string),
                  text.hasPrefix("["), text.contains("] "), pasteboard.changeCount == count else { return }
            copiedCount = count
        })
        guard let copiedCount, pasteboard.changeCount == copiedCount else {
            throw UIAutomationContractViolation(message: "Copy did not produce a stable, nonempty clipboard report")
        }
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
            Self.uiTestInspectorPresentedArgument, "false",
        ]
        app.launch()
        defer { app.terminate() }

        let window = try exactMainWindow(in: app)
        try bringWindowToFront(window, app: app, context: "focusing the VoiceOver window")
        _ = try requiredUniqueElement("screen.overview", in: window)

        var utterances = [try voiceOver.currentSpeech().utterance]
        for _ in 0..<48 {
            try requireRunningForeground(app, context: "traversing IPXease with VoiceOver")
            utterances.append(try voiceOver.moveForward().utterance)
        }
        let nonemptyUtterances = utterances.filter {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let transcript = XCTAttachment(string: nonemptyUtterances.joined(separator: "\n"))
        transcript.name = "voiceover-main-window-transcript"
        transcript.lifetime = .keepAlways
        add(transcript)

        XCTAssertFalse(nonemptyUtterances.isEmpty, "VoiceOver must speak the IPXease window")
        XCTAssertTrue(
            nonemptyUtterances.contains { utterance in
                ["IPXease", "Overview", "Server", "Prepare", "Deploy", "Observe"].contains {
                    utterance.localizedCaseInsensitiveContains($0)
                }
            },
            "VoiceOver traversal must reach identifiable IPXease content"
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
            Self.uiTestInspectorPresentedArgument, "false",
        ]
        app.launch()
        defer { app.terminate() }

        var window = try exactMainWindow(in: app)
        try bringWindowToFront(window, app: app, context: "focusing the presentation window")
        let requestedComponents = windowSize.split(separator: "x")
        if requestedComponents.count == 2,
           let requestedWidth = Double(requestedComponents[0]),
           let requestedHeight = Double(requestedComponents[1]) {
            XCTAssertLessThanOrEqual(abs(window.frame.width - requestedWidth), 24)
            XCTAssertLessThanOrEqual(abs(window.frame.height - requestedHeight), 24)
        }

        let preFullScreenFrame = window.frame
        if entersFullScreen {
            window = try setFullScreen(
                true,
                app: app,
                window: window,
                context: "entering full screen for \(caseName)",
                expectedRestoredFrame: nil
            )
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
            if destination.id == "profiles", element("profiles.menuPreview", in: window).exists {
                try proveProfilesClientMenu(app: app, window: window, context: caseName)
            }
        }

        if entersFullScreen {
            window = try setFullScreen(
                false,
                app: app,
                window: window,
                context: "leaving full screen for \(caseName)",
                expectedRestoredFrame: preFullScreenFrame
            )
        }
    }

    @MainActor
    private func performAudit(
        on app: XCUIApplication,
        types: XCUIAccessibilityAuditType = .all,
        visibleFrame: CGRect? = nil,
        activeRoot: XCUIElement? = nil,
        provenNativeMenuButtonIdentifiers: Set<String> = [],
        provenNativePopUpButtonIdentifiers: Set<String> = [],
        disabledNativePopUpButtonIdentifiers: Set<String> = [],
        unattributedContrastObservation: XcodeUnattributedContrastObservation? = nil
    ) throws {
        if let activeRoot {
            guard activeRoot.elementType == .sheet,
                  activeRoot.exists,
                  let visibleFrame,
                  visibleFrame == activeRoot.frame else {
                throw contractViolation(
                    "An active-root audit requires one existing sheet and its exact visible frame"
                )
            }
        }
        try app.performAccessibilityAudit(for: types) { issue in
            let elementDescription = issue.element?.debugDescription ?? "No element reported"
            if let activeRoot,
               let element = issue.element,
               !([activeRoot] + activeRoot.descendants(matching: .any).allElementsBoundByIndex)
                   .contains(where: { $0.isEqual(element) }) {
                let attachment = XCTAttachment(
                    string: """
                    Audit type: \(issue.auditType.rawValue)
                    Summary: \(issue.compactDescription)
                    Detail: \(issue.detailedDescription)
                    Disposition: ignored because this audit is explicitly scoped to the one exact active modal sheet and a fresh query proves the reported element is outside that sheet. This makes no claim about background hittability; every current sheet descendant fails normally.
                    Active modal root: \(activeRoot.debugDescription)
                    Element: \(elementDescription)
                    """
                )
                attachment.name = "accessibility-audit-outside-active-modal-root"
                attachment.lifetime = .keepAlways
                self.add(attachment)
                return true
            }
            if let unattributedContrastObservation,
               let activeRoot,
               let visibleFrame,
               self.handleKnownXcodeUnattributedContrastIssue(
                   issue,
                   observation: unattributedContrastObservation,
                   activeRoot: activeRoot,
                   visibleFrame: visibleFrame
               ) {
                return true
            }
            if issue.auditType == .action,
               let element = issue.element,
               issue.compactDescription == "Action is missing",
               issue.detailedDescription
                   == "This element is missing accessibility action support equivalent to click/tap inputs.",
               element.elementType == .popUpButton,
               disabledNativePopUpButtonIdentifiers.contains(element.identifier),
               !element.isEnabled,
               element.isHittable {
                let attachment = XCTAttachment(
                    string: """
                    Audit type: \(issue.auditType.rawValue)
                    Summary: \(issue.compactDescription)
                    Detail: \(issue.detailedDescription)
                    Disposition: OPEN Xcode 27 native disabled-menu action-audit mismatch for this exact identifier and exact missing-action signature. The product intentionally exposed this native picker as disabled, so the test performed no click. Enabled controls must still pass the separate open-and-close action proof; changed identifiers, signatures, control types, enabled controls and non-hittable controls are not exempted.
                    Element: \(elementDescription)
                    """
                )
                attachment.name = "accessibility-audit-native-disabled-menu-action-open"
                attachment.lifetime = .keepAlways
                self.add(attachment)
                return true
            }
            if issue.auditType == .action,
               let element = issue.element,
               issue.compactDescription == "Action is missing",
               issue.detailedDescription
                   == "This element is missing accessibility action support equivalent to click/tap inputs.",
               ((element.elementType == .menuButton
                       && provenNativeMenuButtonIdentifiers.contains(element.identifier))
                   || (element.elementType == .popUpButton
                       && provenNativePopUpButtonIdentifiers.contains(element.identifier))),
               element.isHittable {
                let attachment = XCTAttachment(
                    string: """
                    Audit type: \(issue.auditType.rawValue)
                    Summary: \(issue.compactDescription)
                    Detail: \(issue.detailedDescription)
                    Disposition: OPEN Xcode 27 native menu-control action-audit mismatch for this exact identifier and exact missing-action signature. This test separately opened and closed this exact control before the audit. Unproved identifiers, changed signatures, custom controls and non-hittable controls are not exempted.
                    Element: \(elementDescription)
                    """
                )
                attachment.name = "accessibility-audit-native-menu-action-open"
                attachment.lifetime = .keepAlways
                self.add(attachment)
                return true
            }
            if let visibleFrame,
               self.handleKnownXcodeScrollEdgeContrastIssue(
                   issue,
                   visibleFrame: visibleFrame,
                   elementDescription: elementDescription
               ) {
                return true
            }
            if let visibleFrame,
               let element = issue.element,
               !visibleFrame.intersects(element.frame),
               !element.isHittable {
                let attachment = XCTAttachment(
                    string: """
                    Audit type: \(issue.auditType.rawValue)
                    Summary: \(issue.compactDescription)
                    Detail: \(issue.detailedDescription)
                    Disposition: ignored because the reported element is fully disjoint from the active audited surface and is not hittable. Partially clipped or hittable elements are never exempted by this generic filter.
                    Active audited frame: \(visibleFrame)
                    Element: \(elementDescription)
                    """
                )
                attachment.name = "accessibility-audit-off-window-issue"
                attachment.lifetime = .keepAlways
                self.add(attachment)
                return true
            }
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
    private func observeUnattributedContrastContract(
        _ contract: XcodeUnattributedContrastContract,
        in activeRoot: XCUIElement
    ) throws -> XcodeUnattributedContrastObservation {
        guard activeRoot.elementType == .sheet, activeRoot.exists else {
            throw contractViolation(
                "The \(contract.surface) contrast observation requires one existing native sheet"
            )
        }
        let surfaceFrame = activeRoot.frame
        guard surfaceFrame.width > 0, surfaceFrame.height > 0 else {
            throw contractViolation(
                "The \(contract.surface) contrast observation had an empty surface frame"
            )
        }

        let witnessQuery = activeRoot.staticTexts.matching(
            NSPredicate(
                format: "label == %@ OR value == %@",
                contract.text,
                contract.text
            )
        )
        guard witnessQuery.count == 1 else {
            throw contractViolation(
                "The \(contract.surface) contrast observation requires one exact static-text witness; found \(witnessQuery.count)"
            )
        }
        let witness = witnessQuery.element(boundBy: 0)
        let witnessFrame = witness.frame
        guard witness.exists,
              witness.elementType == .staticText,
              witnessFrame.width > 0,
              witnessFrame.height > 0,
              surfaceFrame.contains(witnessFrame) else {
            throw contractViolation(
                "The \(contract.surface) contrast witness was not fully visible before audit"
            )
        }

        let markerQuery = activeRoot.descendants(matching: .any).matching(
            identifier: contract.markerIdentifier
        )
        guard markerQuery.count == 1 else {
            throw contractViolation(
                "The \(contract.surface) contrast observation requires one \(contract.markerIdentifier) marker; found \(markerQuery.count)"
            )
        }
        let marker = markerQuery.element(boundBy: 0)
        guard marker.exists,
              marker.isHittable,
              surfaceFrame.contains(marker.frame) else {
            throw contractViolation(
                "The \(contract.surface) contrast marker was not fully visible and actionable before audit"
            )
        }

        return XcodeUnattributedContrastObservation(
            contract: contract,
            surfaceFrame: surfaceFrame,
            witnessFrame: witnessFrame,
            witnessLabel: witness.label,
            witnessValue: String(describing: witness.value),
            markerFrame: marker.frame,
            surfaceHierarchy: activeRoot.debugDescription,
            screenshot: activeRoot.screenshot()
        )
    }

    @MainActor
    private func handleKnownXcodeUnattributedContrastIssue(
        _ issue: XCUIAccessibilityAuditIssue,
        observation: XcodeUnattributedContrastObservation,
        activeRoot: XCUIElement,
        visibleFrame: CGRect
    ) -> Bool {
        let contract = observation.contract
        guard issue.auditType == .contrast,
              issue.compactDescription == "Contrast failed",
              issue.detailedDescription == "Contrast failed for \(contract.text)",
              issue.element == nil,
              activeRoot.elementType == .sheet,
              activeRoot.exists,
              visibleFrame == activeRoot.frame,
              visibleFrame == observation.surfaceFrame,
              observation.witnessFrame.width > 0,
              observation.witnessFrame.height > 0,
              visibleFrame.contains(observation.witnessFrame),
              visibleFrame.contains(observation.markerFrame) else { return false }

        let witnessQuery = activeRoot.staticTexts.matching(
            NSPredicate(
                format: "label == %@ OR value == %@",
                contract.text,
                contract.text
            )
        )
        guard witnessQuery.count == 1 else { return false }

        let markerQuery = activeRoot.descendants(matching: .any).matching(
            identifier: contract.markerIdentifier
        )
        guard markerQuery.count == 1 else { return false }

        let screenshot = XCTAttachment(screenshot: observation.screenshot)
        screenshot.name = "\(contract.attachmentName)-screenshot"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        let attachment = XCTAttachment(
            string: """
            Audit type: \(issue.auditType.rawValue)
            Summary: \(issue.compactDescription)
            Detail: \(issue.detailedDescription)
            Disposition: OPEN — Xcode 27 reported an unattributed contrast failure for one fully visible maximum-contrast text raster. This exclusion is opt-in only for the exact \(contract.surface), exact nil-element signature, exact sentence, one contained static-text witness and one contained, hittable \(contract.markerIdentifier) marker. Any changed text, attributed element, missing or duplicate witness, geometry change, or different surface fails closed.
            Surface frame: \(visibleFrame)
            Witness frame: \(observation.witnessFrame)
            Witness label: \(observation.witnessLabel)
            Witness value: \(observation.witnessValue)
            Marker frame: \(observation.markerFrame)
            Surface hierarchy:
            \(observation.surfaceHierarchy)
            """
        )
        attachment.name = contract.attachmentName
        attachment.lifetime = .keepAlways
        add(attachment)
        return true
    }

    @MainActor
    private func handleKnownXcodeScrollEdgeContrastIssue(
        _ issue: XCUIAccessibilityAuditIssue,
        visibleFrame: CGRect,
        elementDescription: String
    ) -> Bool {
        guard issue.auditType == .contrast,
              issue.compactDescription == "Contrast failed",
              let element = issue.element,
              let contract = Self.xcodeScrollEdgeContrastContracts.first(where: {
                  $0.identifier == element.identifier
              }),
              issue.detailedDescription == "Contrast failed for \(contract.value)",
              element.elementType == .staticText,
              element.label.isEmpty,
              element.value as? String == contract.value,
              element.isHittable else { return false }

        let elementFrame = element.frame
        guard elementFrame.width > 0, elementFrame.height > 0 else { return false }
        let visibleIntersection = visibleFrame.intersection(elementFrame)
        guard !visibleIntersection.isNull else { return false }
        let visibleHeight = visibleIntersection.height
        let visibleHeightRatio = visibleHeight / elementFrame.height
        let isHorizontallyContained = elementFrame.minX >= visibleFrame.minX
            && elementFrame.maxX <= visibleFrame.maxX
        let hasFullWidthIntersection = visibleIntersection.width == elementFrame.width
        let isClippedOnlyAcrossBottomEdge = elementFrame.minY >= visibleFrame.minY
            && elementFrame.minY < visibleFrame.maxY
            && elementFrame.maxY > visibleFrame.maxY
        guard isHorizontallyContained,
              hasFullWidthIntersection,
              isClippedOnlyAcrossBottomEdge,
              visibleHeight > 0,
              visibleHeightRatio <= 0.5 else { return false }

        let attachment = XCTAttachment(
            string: """
            Audit type: \(issue.auditType.rawValue)
            Summary: \(issue.compactDescription)
            Detail: \(issue.detailedDescription)
            Disposition: OPEN — Xcode 27 contrast sampled an incomplete scroll-edge raster. This exclusion is bound to the exact \(contract.surface) identifier, empty AX label, exact AX value, issue signature, bottom-edge-only geometry, full-width intersection and no-more-than-half-visible text line; any changed fact fails closed.
            Window/viewport frame: \(visibleFrame)
            Element frame: \(elementFrame)
            Visible intersection frame: \(visibleIntersection)
            Visible intersection height: \(visibleHeight)
            Visible height ratio: \(visibleHeightRatio)
            AX label: \(element.label)
            AX value: \(String(describing: element.value))
            Element: \(elementDescription)
            """
        )
        attachment.name = contract.attachmentName
        attachment.lifetime = .keepAlways
        add(attachment)
        return true
    }

    @MainActor
    private func proveProfilesClientMenu(
        app: XCUIApplication,
        window: XCUIElement,
        context: String
    ) throws {
        let previews = window.descendants(matching: .any).matching(identifier: "profiles.menuPreview")
        guard previews.count <= 1 else {
            throw contractViolation("The Profiles Client Menu control must be unique for \(context)")
        }
        let isPopover = previews.count == 1
        if isPopover {
            let preview = previews.element(boundBy: 0)
            try waitForStableHittableFrame(of: preview)
            try requireRunningForeground(app, context: "opening Client Menu for \(context)")
            preview.click()
            try requireRunningForeground(app, context: "after opening Client Menu for \(context)")
        }
        // At compact detail widths publication status belongs to the native
        // popover. Its AX subtree may live outside the main window, so bind
        // through the launched app while the exact anchor remains identified.
        let title = try requiredUniqueElement("profiles.activeClientMenu.title", in: app)
        _ = try requiredUniqueElement("profiles.menuPanel", in: app)
        XCTAssertTrue(title.isHittable, "The current publication status must be visible")
        attachUIState("profiles-client-menu-\(context)", app: app, window: window)
        if isPopover {
            // The native popover owns keyboard focus in a separate surface.
            // Target the foreground application so Escape reaches that surface
            // rather than making its parent window the keyboard target.
            try requireRunningForeground(app, context: "closing Client Menu for \(context)")
            app.typeKey(.escape, modifierFlags: [])
            try requireRunningForeground(app, context: "after closing Client Menu for \(context)")
            guard title.waitForNonExistence(timeout: 2) else {
                throw contractViolation("Client Menu remained visible after Escape for \(context)")
            }
        }
    }

    @MainActor
    private func proveCompactPopover(
        _ identifier: String,
        exposes markerIdentifier: String,
        app: XCUIApplication,
        window: XCUIElement
    ) throws {
        let button = try requiredUniqueElement(identifier, in: window)
        try waitForStableHittableFrame(of: button)
        try requireRunningForeground(app, context: "opening compact popover \(identifier)")
        button.click()
        try requireRunningForeground(app, context: "after opening compact popover \(identifier)")
        let marker = try requiredUniqueElement(markerIdentifier, in: app)
        try performKeyCommand(
            .escape,
            modifiers: [],
            app: app,
            window: window,
            context: "closing compact popover \(identifier) after action proof"
        )
        guard marker.waitForNonExistence(timeout: 2) else {
            throw contractViolation("Compact popover \(identifier) remained open after Escape")
        }
    }

    @MainActor
    private func proveProfileMenuButtonActions(
        app: XCUIApplication,
        window: XCUIElement
    ) throws -> Set<String> {
        let prefix = "profiles.menu."
        let profileList = try requiredUniqueElement("profiles.list", in: window)
        let detailViewport = try requiredUniqueElement("workspace.detailHost", in: window)
        let menuButtons = window.descendants(matching: .menuButton).matching(
            NSPredicate(format: "identifier BEGINSWITH %@", prefix)
        )
        let identifiers = menuButtons.allElementsBoundByIndex
            .sorted { lhs, rhs in
                if lhs.frame.minY == rhs.frame.minY {
                    return lhs.identifier < rhs.identifier
                }
                return lhs.frame.minY < rhs.frame.minY
            }
            .map(\.identifier)
        guard !identifiers.isEmpty else {
            throw contractViolation("The Profiles action audit requires at least one native profile menu")
        }
        let uniqueIdentifiers = Set(identifiers)
        guard uniqueIdentifiers.count == identifiers.count else {
            throw contractViolation("Native profile menu identifiers must be unique before action proof")
        }
        for identifier in identifiers {
            let suffix = String(identifier.dropFirst(prefix.count))
            guard UUID(uuidString: suffix)?.uuidString.lowercased() == suffix else {
                throw contractViolation("Native profile menu has a non-canonical identity: \(identifier)")
            }
            try bringProfileMenuFullyIntoViewport(
                identifier,
                profileList: profileList,
                detailViewport: detailViewport,
                app: app,
                window: window
            )
            try proveNativeMenuControlAction(
                identifier,
                expectedType: .menuButton,
                app: app,
                window: window
            )
        }
        return uniqueIdentifiers
    }

    @MainActor
    private func bringProfileMenuFullyIntoViewport(
        _ identifier: String,
        profileList: XCUIElement,
        detailViewport: XCUIElement,
        app: XCUIApplication,
        window: XCUIElement
    ) throws {
        for _ in 0..<4 {
            let control = try requiredUniqueElement(identifier, in: window)
            let visibleViewport = profileList.frame
                .intersection(detailViewport.frame)
                .intersection(window.frame)
            guard !visibleViewport.isNull, !visibleViewport.isEmpty else {
                throw contractViolation(
                    "Profiles viewport was empty while preparing \(identifier)"
                )
            }
            if visibleViewport.contains(control.frame) {
                return
            }

            try requireRunningForeground(
                app,
                context: "bringing native profile menu \(identifier) fully into view"
            )
            if control.frame.maxY > visibleViewport.maxY {
                profileList.swipeUp()
            } else if control.frame.minY < visibleViewport.minY {
                profileList.swipeDown()
            } else {
                throw contractViolation(
                    "Native profile menu \(identifier) was clipped outside the bound viewport; control \(control.frame), viewport \(visibleViewport)"
                )
            }
            try requireRunningForeground(
                app,
                context: "after scrolling native profile menu \(identifier) into view"
            )
        }

        let control = try requiredUniqueElement(identifier, in: window)
        let visibleViewport = profileList.frame
            .intersection(detailViewport.frame)
            .intersection(window.frame)
        guard visibleViewport.contains(control.frame) else {
            throw contractViolation(
                "Native profile menu \(identifier) did not become fully visible; control \(control.frame), viewport \(visibleViewport)"
            )
        }
    }

    @MainActor
    private func proveNativeMenuControlAction(
        _ identifier: String,
        expectedType: XCUIElement.ElementType,
        app: XCUIApplication,
        window: XCUIElement
    ) throws {
        let control = try requiredUniqueElement(identifier, in: window)
        guard control.elementType == expectedType else {
            throw contractViolation(
                "Native menu control \(identifier) had type \(control.elementType.rawValue), expected \(expectedType.rawValue)"
            )
        }
        try waitForStableHittableFrame(of: control)
        try requireRunningForeground(app, context: "opening native menu control \(identifier)")
        let exposedMenuItems = app.descendants(matching: .menuItem)
        let baselineMenuItemCount = exposedMenuItems.count
        control.click()
        try requireRunningForeground(app, context: "after opening native menu control \(identifier)")

        let openingDeadline = Date(timeIntervalSinceNow: 2)
        while Date() < openingDeadline,
              exposedMenuItems.count <= baselineMenuItemCount {
            try requireRunningForeground(app, context: "waiting for native menu control \(identifier)")
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
        guard exposedMenuItems.count > baselineMenuItemCount else {
            throw contractViolation("Native menu control \(identifier) did not expose a menu item")
        }

        try performKeyCommand(
            .escape,
            modifiers: [],
            app: app,
            window: window,
            context: "closing native menu control \(identifier)"
        )
        let closingDeadline = Date(timeIntervalSinceNow: 2)
        while Date() < closingDeadline,
              exposedMenuItems.count != baselineMenuItemCount {
            try requireRunningForeground(app, context: "waiting for native menu control \(identifier) to close")
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
        guard exposedMenuItems.count == baselineMenuItemCount else {
            throw contractViolation("Native menu control \(identifier) left a transient menu open")
        }
        try requireRunningForeground(
            app,
            context: "closed native menu control \(identifier) after action proof"
        )
    }

    private static func makeDisposableSourceFolderFixture() throws
        -> DisposableSourceFolderFixture {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory.appendingPathComponent(
            "PXEase-SourceFolder-\(UUID().uuidString.lowercased())",
            isDirectory: true
        )
        let appDataRoot = root.appendingPathComponent("AppData", isDirectory: true)
        let sourceFolder = root.appendingPathComponent("ReadOnlySource", isDirectory: true)
        let payloadRoot = root.appendingPathComponent("Payload", isDirectory: true)
        let isoURL = sourceFolder.appendingPathComponent("pxease-verify-fixture.iso")

        do {
            try fileManager.createDirectory(
                at: appDataRoot,
                withIntermediateDirectories: true
            )
            let stateRoot = appDataRoot.appendingPathComponent("State", isDirectory: true)
            try fileManager.createDirectory(
                at: stateRoot,
                withIntermediateDirectories: true
            )
            let migrationSentinel = try JSONSerialization.data(
                withJSONObject: [
                    "version": 2,
                    "sourceSHA256": "",
                    "migratedAt": ISO8601DateFormatter().string(from: Date()),
                    "copiedFiles": [String](),
                ],
                options: [.prettyPrinted, .sortedKeys]
            )
            try migrationSentinel.write(
                to: stateRoot.appendingPathComponent("data-root-migration.json"),
                options: .atomic
            )
            try fileManager.createDirectory(
                at: sourceFolder,
                withIntermediateDirectories: true
            )
            try fileManager.createDirectory(
                at: payloadRoot,
                withIntermediateDirectories: true
            )
            try Data("PXEase disposable read-only verification fixture\n".utf8).write(
                to: payloadRoot.appendingPathComponent("README.txt"),
                options: .atomic
            )

            let result = try runProcess(
                executableURL: URL(fileURLWithPath: "/usr/bin/hdiutil"),
                arguments: [
                    "makehybrid",
                    "-iso",
                    "-joliet",
                    "-default-volume-name",
                    "PXEASE_VERIFY",
                    "-o",
                    isoURL.path,
                    payloadRoot.path,
                ]
            )
            guard result.status == 0,
                  fileManager.fileExists(atPath: isoURL.path) else {
                let detail = String(data: result.standardError, encoding: .utf8)
                    ?? "No hdiutil error output"
                throw UIAutomationContractViolation(
                    message: "Could not create the disposable ISO fixture: \(detail)"
                )
            }

            try fileManager.setAttributes(
                [.posixPermissions: NSNumber(value: 0o444)],
                ofItemAtPath: isoURL.path
            )
            try fileManager.setAttributes(
                [.posixPermissions: NSNumber(value: 0o555)],
                ofItemAtPath: sourceFolder.path
            )
            return DisposableSourceFolderFixture(
                root: root,
                appDataRoot: appDataRoot,
                sourceFolder: sourceFolder,
                isoURL: isoURL
            )
        } catch {
            try? fileManager.setAttributes(
                [.posixPermissions: NSNumber(value: 0o700)],
                ofItemAtPath: sourceFolder.path
            )
            try? fileManager.removeItem(at: root)
            throw error
        }
    }

    private static func cleanupDisposableSourceFolderFixture(
        _ fixture: DisposableSourceFolderFixture
    ) throws {
        var associations = try diskImageAssociations(for: fixture.isoURL)
        guard associations.count <= 1 else {
            throw UIAutomationContractViolation(
                message: "Fixture cleanup found \(associations.count) exact disk-image associations"
            )
        }
        if let association = associations.first {
            let detach = try runProcess(
                executableURL: URL(fileURLWithPath: "/usr/bin/hdiutil"),
                arguments: ["detach", association.wholeDiskDeviceEntry]
            )
            guard detach.status == 0 else {
                let detail = String(data: detach.standardError, encoding: .utf8)
                    ?? "No hdiutil error output"
                throw UIAutomationContractViolation(
                    message: "Exact non-force detach failed for \(association.imagePath): \(detail)"
                )
            }

            let deadline = Date(timeIntervalSinceNow: 10)
            associations = try diskImageAssociations(for: fixture.isoURL)
            while associations.count == 1, Date() < deadline {
                Thread.sleep(forTimeInterval: 0.1)
                associations = try diskImageAssociations(for: fixture.isoURL)
            }
            guard associations.isEmpty else {
                throw UIAutomationContractViolation(
                    message: "Exact disk-image association remained after non-force detach"
                )
            }
        }

        let fileManager = FileManager.default
        try fileManager.setAttributes(
            [.posixPermissions: NSNumber(value: 0o700)],
            ofItemAtPath: fixture.sourceFolder.path
        )
        try fileManager.setAttributes(
            [.posixPermissions: NSNumber(value: 0o600)],
            ofItemAtPath: fixture.isoURL.path
        )
        try fileManager.removeItem(at: fixture.root)
    }

    private static func diskImageAssociations(
        for isoURL: URL
    ) throws -> [DiskImageAssociation] {
        let result = try runProcess(
            executableURL: URL(fileURLWithPath: "/usr/bin/hdiutil"),
            arguments: ["info", "-plist"]
        )
        guard result.status == 0 else {
            let detail = String(data: result.standardError, encoding: .utf8)
                ?? "No hdiutil error output"
            throw UIAutomationContractViolation(
                message: "Could not inspect disk-image mount state: \(detail)"
            )
        }
        let propertyList = try PropertyListSerialization.propertyList(
            from: result.standardOutput,
            options: [],
            format: nil
        )
        guard let dictionary = propertyList as? [String: Any],
              let images = dictionary["images"] as? [[String: Any]] else {
            throw UIAutomationContractViolation(
                message: "hdiutil mount state did not contain one parseable images collection"
            )
        }
        let expectedPath = isoURL.resolvingSymlinksInPath().standardizedFileURL.path
        return try images.compactMap { image in
            guard let imagePath = image["image-path"] as? String,
                  URL(fileURLWithPath: imagePath)
                    .resolvingSymlinksInPath()
                    .standardizedFileURL.path == expectedPath else {
                return nil
            }
            guard let entities = image["system-entities"] as? [[String: Any]] else {
                throw UIAutomationContractViolation(
                    message: "Exact disk-image association omitted its system entities"
                )
            }
            let wholeDiskEntries = entities.compactMap { entity -> String? in
                guard let entry = entity["dev-entry"] as? String,
                      entry.hasPrefix("/dev/disk") else { return nil }
                let suffix = entry.dropFirst("/dev/disk".count)
                return !suffix.isEmpty && suffix.allSatisfy(\.isNumber) ? entry : nil
            }
            guard wholeDiskEntries.count == 1 else {
                throw UIAutomationContractViolation(
                    message: "Exact disk-image association exposed \(wholeDiskEntries.count) whole-disk detach targets"
                )
            }
            return DiskImageAssociation(
                imagePath: imagePath,
                wholeDiskDeviceEntry: wholeDiskEntries[0]
            )
        }
    }

    fileprivate static func runProcess(
        executableURL: URL,
        arguments: [String]
    ) throws -> (status: Int32, standardOutput: Data, standardError: Data) {
        let process = Process()
        let standardOutput = Pipe()
        let standardError = Pipe()
        process.executableURL = executableURL
        process.arguments = arguments
        process.standardOutput = standardOutput
        process.standardError = standardError
        try process.run()

        // hdiutil info -plist can exceed a pipe's capacity when the host
        // has many mounted images. Drain both streams while the child runs.
        let errors = Mutex(Data())
        let errorDrain = DispatchGroup()
        DispatchQueue.global(qos: .userInitiated).async(group: errorDrain) {
            let bytes = standardError.fileHandleForReading.readDataToEndOfFile()
            errors.withLock { $0 = bytes }
        }
        let output = standardOutput.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        errorDrain.wait()
        return (process.terminationStatus, output, errors.withLock { $0 })
    }

    @MainActor
    private func requiredUniqueOpenPanel(
        in app: XCUIApplication,
        window: XCUIElement
    ) throws -> XCUIElement {
        try requireRunningForeground(app, context: "binding the Source Folder picker")
        let query = window.descendants(matching: .sheet).matching(identifier: "open-panel")
        let deadline = Date(timeIntervalSinceNow: 5)
        var count = query.count
        while count == 0, Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            try requireRunningForeground(app, context: "waiting for the Source Folder picker")
            count = query.count
        }
        guard count == 1 else {
            let attachment = XCTAttachment(string: app.debugDescription)
            attachment.name = "source-folder-picker-query-failure"
            attachment.lifetime = .keepAlways
            add(attachment)
            throw contractViolation(
                "Expected one exact open-panel sheet in the main window; found \(count)"
            )
        }
        let openPanel = query.element(boundBy: 0)
        guard openPanel.buttons.matching(identifier: "OKButton").count == 1,
              openPanel.buttons.matching(identifier: "CancelButton").count == 1 else {
            throw contractViolation(
                "The exact open-panel sheet must expose one OKButton and one CancelButton"
            )
        }
        return openPanel
    }

    @MainActor
    private func requiredUniqueTextField(
        in openPanel: XCUIElement,
        context: String
    ) throws -> XCUIElement {
        let deadline = Date(timeIntervalSinceNow: 5)
        var sheetCount = openPanel.sheets.count
        while sheetCount == 0, Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            sheetCount = openPanel.sheets.count
        }

        let root: XCUIElement
        if sheetCount == 1 {
            root = openPanel.sheets.element(boundBy: 0)
        } else if sheetCount == 0 {
            root = openPanel
        } else {
            throw contractViolation("\(context) found \(sheetCount) nested sheets")
        }
        let candidates = root.descendants(matching: .textField)
            .allElementsBoundByIndex
            .filter(\.isHittable)
        guard candidates.count == 1 else {
            throw contractViolation(
                "\(context) requires one hittable path field; found \(candidates.count)"
            )
        }
        return candidates[0]
    }

    @MainActor
    private func requiredUniqueOpenPanelAction(
        in openPanel: XCUIElement
    ) throws -> XCUIElement {
        let query = openPanel.buttons.matching(identifier: "OKButton")
        let deadline = Date(timeIntervalSinceNow: 5)
        var count = query.count
        while count == 0, Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            count = query.count
        }
        guard count == 1 else {
            throw contractViolation(
                "The Source Folder picker must expose one exact OKButton action; found \(count)"
            )
        }
        return query.element(boundBy: 0)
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
            // Start every process from the same visible-sidebar baseline.
            // Individual tests can still hide it through the UUID-gated app
            // command without contaminating the next launch in a campaign.
            "-PXEase.sidebarVisible",
            "YES",
            Self.uiTestWindowCommandTokenArgument,
            uiTestWindowCommandToken,
        ]
        app.launchArguments += [
            Self.uiTestDisplayIDArgument,
            String(uiTestDisplayID),
        ]
        if let onboardingStep {
            app.launchArguments += [
                "-PXEase.onboardingStep",
                String(onboardingStep),
            ]
        }
        if !hasCompletedOnboarding {
            app.launchArguments += [
                Self.uiTestAllowsOnboardingArgument,
                "true",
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
        // Xcode 27 can omit NSWindow.identifier from the initial XCUI snapshot.
        // Bind through the main window's unique workspace descendant so opening
        // Settings or another standalone window cannot retarget a boundBy query.
        try requireRunningForeground(app, context: "binding the launched main window")
        let query = app.windows.containing(
            .any,
            identifier: Self.mainWorkspaceIdentifier
        )
        let deadline = Date(timeIntervalSinceNow: 10)
        var count = query.count
        while count == 0, Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            try requireRunningForeground(app, context: "waiting for the launched main window")
            count = query.count
        }
        guard count == 1 else {
            throw contractViolation(
                "The launched IPXease app must expose exactly one window containing \(Self.mainWorkspaceIdentifier); found \(count)"
            )
        }
        let window = query.element(boundBy: 0)
        guard window.exists else {
            throw contractViolation("The launched IPXease app did not expose its main window")
        }
        let identifierQuery = app.windows.matching(identifier: Self.mainWindowIdentifier)
        let identifierCount = identifierQuery.count
        guard identifierCount <= 1 else {
            throw contractViolation(
                "The launched IPXease app exposed \(identifierCount) \(Self.mainWindowIdentifier) windows"
            )
        }
        if identifierCount == 1 {
            let identifiedWindow = identifierQuery.element(boundBy: 0)
            guard identifiedWindow.exists, identifiedWindow.frame == window.frame else {
                throw contractViolation(
                    "The NSWindow identifier and workspace marker resolved to different windows"
                )
            }
        }

        let displayArgumentIndices = app.launchArguments.indices.filter {
            app.launchArguments[$0] == Self.uiTestDisplayIDArgument
        }
        guard displayArgumentIndices.count == 1,
              let displayArgumentIndex = displayArgumentIndices.first,
              displayArgumentIndex + 1 < app.launchArguments.count else {
            throw contractViolation("The exact launched app must identify one target display")
        }
        let displayIDValue = app.launchArguments[displayArgumentIndex + 1]
        guard let expectedDisplayID = CGDirectDisplayID(displayIDValue),
              String(expectedDisplayID) == displayIDValue,
              expectedDisplayID == uiTestDisplayID else {
            throw contractViolation("The exact launched app has an invalid built-in display identity")
        }
        let placementDeadline = Date(timeIntervalSinceNow: 5)
        var containingScreens = try NSScreen.screens.filter {
            try xcuiFrame(for: $0.frame).contains(
                CGPoint(x: window.frame.midX, y: window.frame.midY)
            )
        }
        var containingVisibleFrame: CGRect?
        if containingScreens.count == 1 {
            containingVisibleFrame = try xcuiFrame(for: containingScreens[0].visibleFrame)
        }
        while Date() < placementDeadline,
              containingScreens.count != 1
                || containingScreens.first.flatMap(displayID(for:)) != expectedDisplayID
                || !(containingVisibleFrame?.insetBy(dx: -1, dy: -1).contains(window.frame) ?? false) {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            try requireRunningForeground(app, context: "waiting for exact display placement")
            containingScreens = try NSScreen.screens.filter {
                try xcuiFrame(for: $0.frame).contains(
                    CGPoint(x: window.frame.midX, y: window.frame.midY)
                )
            }
            containingVisibleFrame = nil
            if containingScreens.count == 1 {
                containingVisibleFrame = try xcuiFrame(for: containingScreens[0].visibleFrame)
            }
        }
        guard containingScreens.count == 1, let screen = containingScreens.first else {
            throw contractViolation(
                "The exact IPXease window must resolve to one unambiguous display; found \(containingScreens.count)"
            )
        }
        guard displayID(for: screen) == expectedDisplayID else {
            throw contractViolation(
                "The exact IPXease window opened on display \(String(describing: displayID(for: screen))), not the requested built-in display \(expectedDisplayID)"
            )
        }
        let visibleFrame = try xcuiFrame(for: screen.visibleFrame)
        guard window.frame.minX >= visibleFrame.minX - 1,
              window.frame.maxX <= visibleFrame.maxX + 1,
              window.frame.minY >= visibleFrame.minY - 1,
              window.frame.maxY <= visibleFrame.maxY + 1 else {
            throw contractViolation("The exact IPXease window is outside its containing display's visible frame")
        }
        return window
    }

    private func displayID(for screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?
            .uint32Value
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
    private func requiredUniqueOnboardingSheet(
        step: Int,
        in window: XCUIElement,
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> XCUIElement {
        let identifier = "onboarding.step.\(step)"
        let query = window.descendants(matching: .sheet)
            .containing(.any, identifier: identifier)
        let deadline = Date(timeIntervalSinceNow: timeout)
        var count = query.count
        while count == 0, Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            count = query.count
        }
        guard count == 1 else {
            throw contractViolation(
                "Expected one onboarding sheet containing step \(step); found \(count)",
                file: file,
                line: line
            )
        }
        let sheet = query.element(boundBy: 0)
        guard sheet.exists else {
            throw contractViolation(
                "The unique onboarding sheet for step \(step) did not exist",
                file: file,
                line: line
            )
        }
        _ = try requiredUniqueElement(identifier, in: sheet, file: file, line: line)
        return sheet
    }

    @MainActor
    private func requiredUniqueElement(
        oneOf identifiers: [String],
        in root: XCUIElement,
        timeout: TimeInterval = 5,
        message: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> (identifier: String, element: XCUIElement) {
        let queries = identifiers.map { identifier in
            (
                identifier,
                root.descendants(matching: .any).matching(identifier: identifier)
            )
        }
        let deadline = Date(timeIntervalSinceNow: timeout)
        var counts = queries.map { $0.1.count }
        while counts.reduce(0, +) == 0, Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            counts = queries.map { $0.1.count }
        }
        guard counts.allSatisfy({ $0 <= 1 }), counts.reduce(0, +) == 1,
              let selectedIndex = counts.firstIndex(of: 1) else {
            let observed = zip(identifiers, counts)
                .map { "\($0)=\($1)" }
                .joined(separator: ", ")
            throw contractViolation(
                "\(message); observed \(observed)",
                file: file,
                line: line
            )
        }
        let selected = queries[selectedIndex]
        let candidate = selected.1.element(boundBy: 0)
        guard candidate.exists else {
            throw contractViolation(
                "\(message); the selected \(selected.0) proxy did not exist",
                file: file,
                line: line
            )
        }
        return (selected.0, candidate)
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
    private func clickSidebarDestination(
        _ identifier: String,
        app: XCUIApplication,
        window: XCUIElement,
        context: String,
        scrollIfNeeded: Bool = false
    ) throws {
        try requireRunningForeground(app, context: context)
        let candidate = try requiredUniqueElement(identifier, in: window)
        if scrollIfNeeded, !candidate.isHittable {
            let sidebar = try requiredUniqueElement(
                "sidebar.navigation",
                in: window
            )
            for _ in 0..<4 where !candidate.isHittable {
                sidebar.swipeUp()
            }
        }
        try waitForStableHittableFrame(of: candidate)

        // Re-resolve after settling so the sole click cannot target a stale
        // SwiftUI List proxy. Ambiguity or disappearance throws before input;
        // there is deliberately no click retry.
        let settled = try requiredUniqueElement(identifier, in: window)
        guard settled.isHittable else {
            throw contractViolation("\(identifier) stopped being hittable before \(context)")
        }
        settled.click()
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
                "IPXease must remain the original running foreground application while \(context); state was \(app.state.rawValue)"
            )
        }
    }

    private func contractViolation(
        _ message: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> UIAutomationContractViolation {
        let detail = "\(message) [\(file):\(line)]"
        // Preserve the actionable failure even if beta XCTest stalls while
        // symbolicating the thrown error's call stack.
        print("UI automation contract failure: \(detail)")
        return UIAutomationContractViolation(message: detail)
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
        case "AI features": "aiFeatures"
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
            .matching(
                NSPredicate(
                    format: "label == %@ OR label == %@",
                    "Hide Sidebar",
                    "Show Sidebar"
                )
            )
    }

    @MainActor
    private func settingsSidebarToggle(
        in root: XCUIElement,
        timeout: TimeInterval = 5
    ) throws -> XCUIElement {
        let query = settingsSidebarToggleQuery(in: root)
        let deadline = Date(timeIntervalSinceNow: timeout)
        var count = query.count
        while count == 0, Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            count = query.count
        }
        guard count == 1 else {
            throw contractViolation(
                "Expected exactly one native Hide Sidebar/Show Sidebar button in Settings; found \(count)"
            )
        }
        let toggle = query.element(boundBy: 0)
        guard toggle.exists else {
            throw contractViolation("The unique native Settings sidebar toggle disappeared")
        }
        return toggle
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
        app: XCUIApplication,
        selectedSection: XCUIElement,
        context: String
    ) throws {
        let toggleQuery = settingsSidebarToggleQuery(in: window)
        let sidebar = try requiredUniqueElement("settings.sidebar", in: window)

        XCTAssertEqual(
            toggleQuery.count,
            1,
            "Settings must expose exactly one sidebar toggle in \(context)"
        )
        let hideSidebar = try settingsSidebarToggle(in: window)
        XCTAssertTrue(hideSidebar.waitForExistence(timeout: 5))
        waitForLabel("Hide Sidebar", of: hideSidebar)
        try waitForStableHittableFrame(of: hideSidebar)
        try waitForStableHittableFrame(of: selectedSection)
        XCTAssertEqual(hideSidebar.label, "Hide Sidebar")
        assertNativeSettingsSidebarTogglePlacement(
            hideSidebar,
            in: window,
            alignedWith: sidebar,
            above: selectedSection
        )

        try requireRunningForeground(app, context: "hiding the Settings sidebar in \(context)")
        hideSidebar.click()
        try requireRunningForeground(app, context: "after hiding the Settings sidebar in \(context)")
        waitForExistence(false, of: sidebar)
        let showSidebar = try settingsSidebarToggle(in: window)
        XCTAssertTrue(showSidebar.waitForExistence(timeout: 5))
        waitForLabel("Show Sidebar", of: showSidebar)
        try waitForStableHittableFrame(of: showSidebar)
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

        try requireRunningForeground(app, context: "showing the Settings sidebar in \(context)")
        showSidebar.click()
        try requireRunningForeground(app, context: "after showing the Settings sidebar in \(context)")
        XCTAssertTrue(
            sidebar.waitForExistence(timeout: 5),
            "Settings sidebar did not restore in \(context)"
        )
        let restoredToggle = try settingsSidebarToggle(in: window)
        XCTAssertTrue(restoredToggle.waitForExistence(timeout: 5))
        waitForLabel("Hide Sidebar", of: restoredToggle)
        try waitForStableHittableFrame(of: restoredToggle)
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
    private func bringWindowToFront(
        _ window: XCUIElement,
        app: XCUIApplication,
        context: String
    ) throws {
        try requireRunningForeground(app, context: context)
        guard window.waitForExistence(timeout: 5) else {
            throw contractViolation("The exact target window disappeared before \(context)")
        }
        // Focus the exact window through a neutral point in its titlebar.
        // This avoids Window-menu title coupling after serial app launches.
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)).click()
        try requireRunningForeground(app, context: "after \(context)")
    }

    @MainActor
    private func reportsUITestKeyboardFocus(_ element: XCUIElement) -> Bool {
        element.value as? String == "keyboardFocused"
    }

    @MainActor
    private func waitForUITestKeyboardFocus(
        _ identifier: String,
        in window: XCUIElement,
        app: XCUIApplication,
        context: String,
        timeout: TimeInterval = 5
    ) throws -> XCUIElement {
        let deadline = Date(timeIntervalSinceNow: timeout)
        while Date() < deadline {
            try requireRunningForeground(app, context: context)
            let element = try requiredUniqueElement(identifier, in: window)
            if reportsUITestKeyboardFocus(element) { return element }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
        throw contractViolation(
            "The exact element \(identifier) did not report SwiftUI keyboard focus while \(context)"
        )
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
            "The exact IPXease window did not reach the expected frame while \(context); frame was \(NSStringFromRect(window.frame))"
        )
    }

    @MainActor
    private func resize(app: XCUIApplication, to size: CGSize) throws {
        let window = try exactMainWindow(in: app)
        let initial = window.frame
        guard abs(initial.width - size.width) > 8
            || abs(initial.height - size.height) > 8 else { return }

        let dimensions: (width: Int, height: Int)
        switch (size.width, size.height) {
        case (900, 620):
            dimensions = (900, 620)
        case (1_420, 880):
            dimensions = (1_420, 880)
        case (1_728, 1_117):
            dimensions = (1_728, 1_117)
        default:
            throw contractViolation("Unsupported exact UI-test window size \(size)")
        }
        try postUITestWindowCommand(
            userInfo: [
                "width": NSNumber(value: dimensions.width),
                "height": NSNumber(value: dimensions.height),
            ],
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
    private func setFullScreen(
        _ target: Bool,
        app: XCUIApplication,
        window: XCUIElement,
        context: String,
        expectedRestoredFrame: CGRect?
    ) throws -> XCUIElement {
        let matchingScreens = NSScreen.screens.filter {
            displayID(for: $0) == uiTestDisplayID
        }
        guard matchingScreens.count == 1, let builtInScreen = matchingScreens.first else {
            throw contractViolation(
                "Full-screen proof requires one exact active built-in NSScreen; found \(matchingScreens.count)"
            )
        }
        if !target, expectedRestoredFrame == nil {
            throw contractViolation("Full-screen exit requires the exact pre-entry frame")
        }
        try postUITestWindowCommand(
            userInfo: ["fullScreen": target],
            app: app,
            window: window,
            context: context
        )
        // A fresh XCUI fullscreen window reports the display's visible frame
        // in accessibility's top-left coordinate space. A stale pre-transition
        // proxy can incorrectly report the raw NSScreen frame before becoming
        // invalid, so derive the expected frame from the live display contract.
        let expectedFrame = target
            ? try xcuiFrame(for: builtInScreen.visibleFrame)
            : expectedRestoredFrame!
        let reboundWindow = try reboundExactWindowAfterTopologyTransition(
            in: app,
            expectedFrame: expectedFrame,
            context: context
        )
        let xcuiDisplayFrame = try xcuiFrame(for: builtInScreen.frame)
        guard xcuiDisplayFrame.contains(
            CGPoint(x: expectedFrame.midX, y: expectedFrame.midY)
        ) else {
            throw contractViolation("Full-screen transition left the exact built-in display")
        }
        try requireRunningForeground(app, context: "completing \(context)")
        return reboundWindow
    }

    private func xcuiFrame(for appKitFrame: CGRect) throws -> CGRect {
        let originScreens = NSScreen.screens.filter { $0.frame.origin == .zero }
        guard originScreens.count == 1, let originScreen = originScreens.first else {
            throw contractViolation(
                "XCUI coordinate conversion requires one unambiguous AppKit origin display; found \(originScreens.count)"
            )
        }
        return CGRect(
            x: appKitFrame.minX,
            y: originScreen.frame.maxY - appKitFrame.maxY,
            width: appKitFrame.width,
            height: appKitFrame.height
        )
    }

    @MainActor
    private func reboundExactWindowAfterTopologyTransition(
        in app: XCUIApplication,
        expectedFrame: CGRect,
        context: String,
        timeout: TimeInterval = 12
    ) throws -> XCUIElement {
        let deadline = Date(timeIntervalSinceNow: timeout)
        var stableSince: Date?
        var lastObservedFrame: CGRect?
        var lastWindowCount = 0

        while Date() < deadline {
            try requireRunningForeground(app, context: "waiting for \(context)")
            let query = app.windows
            let count = query.count
            lastWindowCount = count
            guard count <= 1 else {
                throw contractViolation(
                    "The exact launched app exposed \(count) windows while \(context)"
                )
            }

            if count == 1 {
                let candidate = query.element(boundBy: 0)
                guard candidate.exists else {
                    lastObservedFrame = nil
                    stableSince = nil
                    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
                    continue
                }
                let observedFrame = candidate.frame
                lastObservedFrame = observedFrame
                if frame(observedFrame, matches: expectedFrame, accuracy: 2) {
                    if let stableStart = stableSince,
                       Date().timeIntervalSince(stableStart) >= 0.35 {
                        let finalQuery = app.windows
                        guard finalQuery.count == 1 else {
                            throw contractViolation(
                                "The exact launched app window became ambiguous after \(context)"
                            )
                        }
                        let validatedWindow = finalQuery.element(boundBy: 0)
                        guard validatedWindow.exists else {
                            stableSince = nil
                            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
                            continue
                        }
                        let validatedFrame = validatedWindow.frame
                        guard frame(validatedFrame, matches: expectedFrame, accuracy: 2) else {
                            stableSince = nil
                            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
                            continue
                        }
                        guard app.windows.count == 1 else {
                            throw contractViolation(
                                "The exact launched app window became ambiguous while returning from \(context)"
                            )
                        }
                        return validatedWindow
                    }
                    if stableSince == nil {
                        stableSince = Date()
                    }
                } else {
                    stableSince = nil
                }
            } else {
                stableSince = nil
            }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }

        throw contractViolation(
            "The exact launched app did not expose one stable window at \(NSStringFromRect(expectedFrame)) while \(context); last count was \(lastWindowCount), last frame was \(lastObservedFrame.map(NSStringFromRect) ?? "none")"
        )
    }

    private func frame(
        _ actual: CGRect,
        matches expected: CGRect,
        accuracy: CGFloat
    ) -> Bool {
        abs(actual.width - expected.width) <= accuracy
            && abs(actual.height - expected.height) <= accuracy
            && abs(actual.midX - expected.midX) <= accuracy
            && abs(actual.midY - expected.midY) <= accuracy
    }

    @MainActor
    private func validatedUITestWindowCommandToken(
        in app: XCUIApplication
    ) throws -> String {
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
        return token
    }

    @MainActor
    private func postUITestWindowCommand(
        userInfo: [String: Any],
        app: XCUIApplication,
        window: XCUIElement,
        context: String
    ) throws {
        // macOS 27 requires the UI runner's bounded
        // `distributed-notification-post` sandbox exception. The app accepts
        // only the per-launch UUID channel below, so production launches do
        // not expose this command surface.
        let token = try validatedUITestWindowCommandToken(in: app)
        try requireRunningForeground(app, context: context)
        guard app.windows.count == 1, window.exists else {
            throw contractViolation(
                "The exact launched app/window became ambiguous before \(context)"
            )
        }
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name(Self.uiTestWindowCommandNotificationPrefix + token),
            object: nil,
            userInfo: userInfo,
            deliverImmediately: true
        )
        try requireRunningForeground(app, context: "after requesting \(context)")
    }

    @MainActor
    private func setDetailWidth(
        _ width: Int,
        app: XCUIApplication,
        window: XCUIElement,
        context: String
    ) throws {
        guard [995, 996, 1_019, 1_020].contains(width) else {
            throw contractViolation("Unsupported detail-width target \(width)")
        }
        try postUITestWindowCommand(
            userInfo: ["detailWidth": NSNumber(value: width)],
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
        try postUITestWindowCommand(
            userInfo: ["sidebarVisible": isVisible],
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
    ) throws {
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

        throw contractViolation(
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

    private func nativeToggleState(from rawValue: Any?) -> Bool? {
        if let numericValue = rawValue as? NSNumber {
            if numericValue.compare(NSNumber(value: 0)) == .orderedSame { return false }
            if numericValue.compare(NSNumber(value: 1)) == .orderedSame { return true }
            return nil
        }
        if let textValue = rawValue as? String {
            switch textValue {
            case "0", "Off": return false
            case "1", "On": return true
            default: return nil
            }
        }
        return nil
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

}

// Runner-only checks. These never launch the app or use the general pasteboard.
final class ProductionLaunchHarnessTests: XCTestCase {
    @MainActor
    func testReportCopyPreservesLaterClipboardChanges() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        func write(_ value: String) {
            board.clearContents()
            XCTAssertTrue(board.setString(value, forType: .string))
        }
        write("original")
        try ProductionLaunchUITests.preservingReportClipboard(board) { before, after in
            try before()
            write("[Passed] Synthetic check: complete")
            after()
        }
        XCTAssertEqual(board.string(forType: .string), "original")

        XCTAssertThrowsError(try ProductionLaunchUITests.preservingReportClipboard(board) { before, after in
            try before()
            write("[Passed] Synthetic check: complete")
            after()
            write("newer content")
        })
        XCTAssertEqual(board.string(forType: .string), "newer content")
    }

    func testFixtureProcessDrainsBothStreamsBeforeExit() throws {
        // Bound a regression with a child-side watchdog instead of hanging XCTest.
        let script = """
        import os, signal
        signal.alarm(5)
        os.write(2, b'e' * 1048576)
        os.write(1, b'o' * 1048576)
        """
        let result = try ProductionLaunchUITests.runProcess(
            executableURL: URL(fileURLWithPath: "/usr/bin/python3"),
            arguments: ["-I", "-S", "-c", script]
        )
        XCTAssertEqual(result.status, 0)
        XCTAssertEqual(result.standardOutput, Data(repeating: 0x6f, count: 1_048_576))
        XCTAssertEqual(result.standardError, Data(repeating: 0x65, count: 1_048_576))
    }
}
