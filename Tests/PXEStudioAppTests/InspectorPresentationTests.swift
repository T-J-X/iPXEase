import Foundation
import SwiftUI
import Testing
@testable import PXEStudioApp

@Suite("Inspector presentation", .serialized)
@MainActor
struct InspectorPresentationTests {
    @Test("UI-test window commands require one valid UUID token")
    func uiTestWindowCommandTokenPolicy() {
        let token = "123E4567-E89B-12D3-A456-426614174000"
        #expect(StudioUITestWindowCommandPolicy.token(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
        ]) == token)
        #expect(StudioUITestWindowCommandPolicy.token(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            "not-a-token",
        ]) == nil)
        #expect(StudioUITestWindowCommandPolicy.token(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
        ]) == nil)
        #expect(StudioUITestWindowCommandPolicy.token(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
        ]) == nil)
        #expect(StudioUITestWindowCommandPolicy.token(in: []) == nil)
    }

    @Test("UI-test display placement requires one token-gated canonical display ID")
    func uiTestDisplayPlacementPolicy() {
        let token = "123E4567-E89B-12D3-A456-426614174000"
        #expect(StudioUITestWindowCommandPolicy.displayID(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
            StudioUITestWindowCommandPolicy.displayIDArgument,
            "1234",
        ]) == 1_234)
        #expect(StudioUITestWindowCommandPolicy.displayID(in: [
            StudioUITestWindowCommandPolicy.displayIDArgument,
            "1234",
        ]) == nil)
        #expect(StudioUITestWindowCommandPolicy.displayID(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
            StudioUITestWindowCommandPolicy.displayIDArgument,
            "1234",
            StudioUITestWindowCommandPolicy.displayIDArgument,
            "5678",
        ]) == nil)
        #expect(StudioUITestWindowCommandPolicy.displayID(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
            StudioUITestWindowCommandPolicy.displayIDArgument,
            "001234",
        ]) == nil)
    }

    @Test("launch window size requires one token-gated reviewed size")
    func uiTestLaunchWindowSizePolicy() {
        let token = "123E4567-E89B-12D3-A456-426614174000"
        #expect(StudioUITestWindowCommandPolicy.windowSize(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
            StudioUITestWindowCommandPolicy.windowSizeArgument,
            "900x620",
        ]) == CGSize(width: 900, height: 620))
        #expect(StudioUITestWindowCommandPolicy.windowSize(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
            StudioUITestWindowCommandPolicy.windowSizeArgument,
            "1728x1117",
        ]) == CGSize(width: 1_728, height: 1_117))
        #expect(StudioUITestWindowCommandPolicy.windowSize(in: [
            StudioUITestWindowCommandPolicy.windowSizeArgument,
            "900x620",
        ]) == nil)
        #expect(StudioUITestWindowCommandPolicy.windowSize(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
            StudioUITestWindowCommandPolicy.windowSizeArgument,
            "1000x700",
        ]) == nil)
        #expect(StudioUITestWindowCommandPolicy.windowSize(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
            StudioUITestWindowCommandPolicy.windowSizeArgument,
            "900x620",
            StudioUITestWindowCommandPolicy.windowSizeArgument,
            "1420x880",
        ]) == nil)
    }

    @Test("every route uses the same bounded host body type")
    func destinationHostUsesBoundedBodyType() {
        for destination in StudioDestination.allCases {
            let body = StudioDestinationHost(destination: destination).body
            #expect(type(of: body) == AnyView.self)
        }
    }

    @Test("UI-test presentation overrides require one valid token and one known value")
    func uiTestPresentationPolicy() {
        let token = "123E4567-E89B-12D3-A456-426614174000"
        let configured = StudioUITestPresentationPolicy.configuration(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
            StudioUITestPresentationPolicy.appearanceArgument,
            "dark",
            StudioUITestPresentationPolicy.accessibilityArgument,
            "reduce-motion",
            StudioUITestPresentationPolicy.inspectorPresentedArgument,
            "true",
        ])
        #expect(configured.appearance == .dark)
        #expect(configured.accessibilityProfile == .reduceMotion)
        #expect(configured.inspectorPresented == true)

        #expect(StudioUITestPresentationPolicy.configuration(in: [
            StudioUITestPresentationPolicy.appearanceArgument,
            "light",
        ]).appearance == nil)
        #expect(StudioUITestPresentationPolicy.configuration(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
            StudioUITestPresentationPolicy.appearanceArgument,
            "light",
            StudioUITestPresentationPolicy.appearanceArgument,
            "dark",
        ]).appearance == nil)
        #expect(StudioUITestPresentationPolicy.configuration(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
            StudioUITestPresentationPolicy.accessibilityArgument,
            "unknown",
        ]).accessibilityProfile == nil)
        #expect(StudioUITestPresentationPolicy.configuration(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
            StudioUITestPresentationPolicy.inspectorPresentedArgument,
            "false",
        ]).inspectorPresented == false)
        #expect(StudioUITestPresentationPolicy.configuration(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
            StudioUITestPresentationPolicy.inspectorPresentedArgument,
            "YES",
        ]).inspectorPresented == nil)
        #expect(StudioUITestPresentationPolicy.configuration(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
            StudioUITestPresentationPolicy.inspectorPresentedArgument,
            "true",
            StudioUITestPresentationPolicy.inspectorPresentedArgument,
            "false",
        ]).inspectorPresented == nil)

        #expect(StudioUITestPresentationPolicy.performanceScenario(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
            StudioUITestPresentationPolicy.performanceScenarioArgument,
            "navigation-and-layout",
        ]) == .navigationAndLayout)
        #expect(StudioUITestPresentationPolicy.performanceScenario(in: [
            StudioUITestPresentationPolicy.performanceScenarioArgument,
            "navigation-and-layout",
        ]) == nil)
        #expect(StudioUITestPresentationPolicy.performanceScenario(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
            StudioUITestPresentationPolicy.performanceScenarioArgument,
            "navigation-and-layout",
            StudioUITestPresentationPolicy.performanceScenarioArgument,
            "navigation-and-layout",
        ]) == nil)

        #expect(StudioUITestPresentationPolicy.allowsOnboarding(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
            StudioUITestPresentationPolicy.allowsOnboardingArgument,
            "true",
        ]))
        #expect(!StudioUITestPresentationPolicy.allowsOnboarding(in: [
            StudioUITestPresentationPolicy.allowsOnboardingArgument,
            "true",
        ]))
        #expect(!StudioUITestPresentationPolicy.allowsOnboarding(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
            StudioUITestPresentationPolicy.allowsOnboardingArgument,
            "YES",
        ]))
        #expect(!StudioUITestPresentationPolicy.allowsOnboarding(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
            StudioUITestPresentationPolicy.allowsOnboardingArgument,
            "true",
            StudioUITestPresentationPolicy.allowsOnboardingArgument,
            "true",
        ]))
    }

    @Test("UI-test System appearance overrides saved appearance only in isolated preferences")
    func uiTestSystemAppearanceUsesIsolatedPreferences() {
        let token = "123E4567-E89B-12D3-A456-426614174000"
        let configuration = StudioUITestPresentationPolicy.configuration(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
            StudioUITestPresentationPolicy.appearanceArgument,
            "system",
            StudioUITestPresentationPolicy.inspectorPresentedArgument,
            "true",
        ])

        for savedAppearance in [StudioAppearancePreference.light, .dark] {
            let persistent = StudioPreferences(
                inspectorVisible: false,
                appearance: savedAppearance
            )
            let isolated = configuration.isolatedPreferences(basedOn: persistent)

            #expect(isolated.appearance == .system)
            #expect(isolated.inspectorVisible)
            #expect(persistent.appearance == savedAppearance)
            #expect(!persistent.inspectorVisible)
        }
    }

    @Test("UI-test presentation without appearance preserves every saved appearance")
    func uiTestPresentationWithoutAppearancePreservesSavedAppearance() {
        let token = "123E4567-E89B-12D3-A456-426614174000"
        let configuration = StudioUITestPresentationPolicy.configuration(in: [
            StudioUITestWindowCommandPolicy.tokenArgument,
            token,
        ])

        for savedAppearance in StudioAppearancePreference.allCases {
            let persistent = StudioPreferences(appearance: savedAppearance)
            let isolated = configuration.isolatedPreferences(basedOn: persistent)

            #expect(isolated.appearance == savedAppearance)
            #expect(persistent.appearance == savedAppearance)
        }
    }

    @Test("detail-width UI-test commands accept only reviewed boundary values")
    func uiTestDetailWidthPolicy() {
        let valid = Notification(
            name: Notification.Name("test"),
            userInfo: ["detailWidth": NSNumber(value: 1_020)]
        )
        let invalid = Notification(
            name: Notification.Name("test"),
            userInfo: ["detailWidth": NSNumber(value: 1_018)]
        )
        let contaminated = Notification(
            name: Notification.Name("test"),
            userInfo: [
                "detailWidth": NSNumber(value: 1_020),
                "sidebarVisible": true,
            ]
        )
        #expect(StudioUITestWindowCommandPolicy.detailWidthTarget(from: valid) == 1_020)
        #expect(StudioUITestWindowCommandPolicy.detailWidthTarget(from: invalid) == nil)
        #expect(StudioUITestWindowCommandPolicy.detailWidthTarget(from: contaminated) == nil)
        #expect(StudioUITestWindowCommandPolicy.supportedDetailWidths == [995, 996, 1_019, 1_020])
    }

    @Test("window-size commands accept only one exact reviewed property-list payload")
    func uiTestWindowSizeCommandPolicy() {
        let valid = Notification(
            name: Notification.Name("test"),
            userInfo: [
                "width": NSNumber(value: 1_420),
                "height": NSNumber(value: 880),
            ]
        )
        let nonFinite = Notification(
            name: Notification.Name("test"),
            userInfo: [
                "width": NSNumber(value: Double.infinity),
                "height": NSNumber(value: 880),
            ]
        )
        let unsupported = Notification(
            name: Notification.Name("test"),
            userInfo: [
                "width": NSNumber(value: 1_000),
                "height": NSNumber(value: 700),
            ]
        )
        #expect(StudioUITestWindowCommandPolicy.windowSizeTarget(from: valid)
            == CGSize(width: 1_420, height: 880))
        #expect(StudioUITestWindowCommandPolicy.windowSizeTarget(from: nonFinite) == nil)
        #expect(StudioUITestWindowCommandPolicy.windowSizeTarget(from: unsupported) == nil)
    }

    @Test("sidebar UI-test commands accept only an explicit Boolean target")
    func uiTestSidebarVisibilityPolicy() {
        let visible = Notification(
            name: Notification.Name("test"),
            userInfo: ["sidebarVisible": true]
        )
        let hidden = Notification(
            name: Notification.Name("test"),
            userInfo: ["sidebarVisible": false]
        )
        let malformed = Notification(
            name: Notification.Name("test"),
            userInfo: ["sidebarVisible": "false"]
        )

        #expect(StudioUITestWindowCommandPolicy.sidebarVisibilityTarget(from: visible) == true)
        #expect(StudioUITestWindowCommandPolicy.sidebarVisibilityTarget(from: hidden) == false)
        #expect(StudioUITestWindowCommandPolicy.sidebarVisibilityTarget(from: malformed) == nil)
    }

    @Test("full-screen UI-test commands accept only an explicit Boolean target")
    func uiTestFullScreenPolicy() {
        let enter = Notification(
            name: Notification.Name("test"),
            userInfo: ["fullScreen": true]
        )
        let exit = Notification(
            name: Notification.Name("test"),
            userInfo: ["fullScreen": false]
        )
        let malformed = Notification(
            name: Notification.Name("test"),
            userInfo: ["fullScreen": "true"]
        )

        #expect(StudioUITestWindowCommandPolicy.fullScreenTarget(from: enter) == true)
        #expect(StudioUITestWindowCommandPolicy.fullScreenTarget(from: exit) == false)
        #expect(StudioUITestWindowCommandPolicy.fullScreenTarget(from: malformed) == nil)
    }

    @Test("geometry normalization uses the presentation epoch carried by its sample")
    func geometrySampleBindsPresentationEpoch() {
        let hidden = StudioDetailGeometrySample(
            renderedWidth: 1_020,
            inspectorPresented: false
        )
        let presented = StudioDetailGeometrySample(
            renderedWidth: 710,
            inspectorPresented: true
        )

        #expect(hidden.normalizedWidth == 1_020)
        #expect(presented.normalizedWidth == 1_020)
    }

    @Test("detail-width boundaries are exact with either sidebar state")
    func layoutPolicyBoundaries() {
        for sidebarVisible in [true, false] {
            let context = sidebarVisible ? "shown" : "hidden"
            #expect(
                !StudioWorkspaceLayoutPolicy.inspectorFits(detailWidth: 1_019),
                "Inspector must remain absent at 1019 with the sidebar \(context)"
            )
            #expect(
                StudioWorkspaceLayoutPolicy.inspectorFits(detailWidth: 1_020),
                "Inspector must fit at 1020 with the sidebar \(context)"
            )
            #expect(
                !StudioWorkspaceLayoutPolicy.stableInspectorFit(
                    width: 995,
                    currentlyFits: true
                ),
                "Presented inspector must dismiss below 996 with the sidebar \(context)"
            )
            #expect(
                StudioWorkspaceLayoutPolicy.stableInspectorFit(
                    width: 996,
                    currentlyFits: true
                ),
                "Presented inspector must hold at 996 with the sidebar \(context)"
            )
        }
    }

    @Test("fractional geometry noise is ignored without losing inspector boundary changes")
    func geometryUpdatePolicyPreservesBoundaries() {
        #expect(!StudioWorkspaceLayoutPolicy.shouldRecordGeometryUpdate(
            from: 1_200.1,
            to: 1_200.4
        ))
        #expect(StudioWorkspaceLayoutPolicy.shouldRecordGeometryUpdate(
            from: 1_019.8,
            to: 1_020.1
        ))
        #expect(StudioWorkspaceLayoutPolicy.shouldRecordGeometryUpdate(
            from: 1_020.1,
            to: 1_019.8
        ))
        #expect(StudioWorkspaceLayoutPolicy.shouldRecordGeometryUpdate(
            from: 995.8,
            to: 996.1
        ))
        #expect(StudioWorkspaceLayoutPolicy.shouldRecordGeometryUpdate(
            from: 996.1,
            to: 995.8
        ))
    }

    @Test("image library gives sparse cards real columns and caps populated row topology")
    func imageLibraryColumnPolicy() {
        #expect(StudioWorkspaceLayoutPolicy.imageLibraryColumnCount(
            itemCount: 0,
            availableWidth: 1_700
        ) == 1)
        #expect(StudioWorkspaceLayoutPolicy.imageLibraryColumnCount(
            itemCount: 2,
            availableWidth: 1_700
        ) == 2)
        #expect(StudioWorkspaceLayoutPolicy.imageLibraryColumnCount(
            itemCount: 8,
            availableWidth: 756
        ) == 4)
        #expect(StudioWorkspaceLayoutPolicy.imageLibraryColumnCount(
            itemCount: 8,
            availableWidth: 755
        ) == 3)
        #expect(StudioWorkspaceLayoutPolicy.imageLibraryColumnCount(
            itemCount: 8,
            availableWidth: 670
        ) == 3)
        #expect(StudioWorkspaceLayoutPolicy.imageLibraryColumnCount(
            itemCount: 8,
            availableWidth: 563
        ) == 2)
        #expect(StudioWorkspaceLayoutPolicy.imageLibraryColumnCount(
            itemCount: 8,
            availableWidth: .nan
        ) == 1)
    }

    @Test("temporary workspace constraints preserve the user's inspector preference")
    func effectiveVisibilityPreservesPreference() {
        let store = InspectorPreferencesStore(
            preferences: StudioPreferences(inspectorVisible: true)
        )
        let model = StudioAppModel(
            service: StudioServiceStub(),
            preferencesStore: store
        )

        #expect(!model.isInspectorVisibleInWorkspace)
        #expect(model.isInspectorPresented)

        model.inspectorFitsCurrentWindow = false
        #expect(!model.isInspectorVisibleInWorkspace)
        #expect(model.isInspectorPresented)
        #expect(store.preferences.inspectorVisible)

        model.inspectorFitsCurrentWindow = true
        #expect(model.isInspectorVisibleInWorkspace)

        model.destination = .devices
        #expect(!model.isInspectorVisibleInWorkspace)
        #expect(model.isInspectorPresented)

        model.destination = .overview
        #expect(model.isInspectorVisibleInWorkspace)

        model.inspectorFitsCurrentWindow = false
        #expect(!model.isInspectorVisibleInWorkspace)
        #expect(model.isInspectorPresented)
        #expect(store.preferences.inspectorVisible)
        model.inspectorFitsCurrentWindow = true
        #expect(model.isInspectorVisibleInWorkspace)

        model.isInspectorPresented = false
        #expect(!model.isInspectorVisibleInWorkspace)
        #expect(store.preferences.inspectorVisible == false)
    }

    @Test("Requesting details for the same profile switches out of Boot Menu")
    func sameProfileDetailsRequest() {
        let store = InspectorPreferencesStore(preferences: StudioPreferences(inspectorVisible: true))
        let model = StudioAppModel(service: StudioServiceStub(), preferencesStore: store)
        let profile = inspectorTestProfile(id: UUID())
        model.snapshot.profiles = [profile]
        model.destination = .profiles
        model.selectedProfileID = profile.id
        model.inspectorFitsCurrentWindow = true
        model.inspectorTab = .bootMenu
        #expect(model.isInspectorVisibleInWorkspace)

        model.presentInspector()

        #expect(model.inspectorTab == .details)
        #expect(model.inspectorContent == .profile(profile.id))
        #expect(model.isInspectorVisibleInWorkspace)
        #expect(!model.isCompactInspectorPresented)

        model.inspectorTab = .bootMenu
        model.inspectorFitsCurrentWindow = false
        #expect(!model.isCompactInspectorPresented)
        model.presentInspector()

        #expect(model.inspectorTab == .details)
        #expect(model.isCompactInspectorPresented)
        #expect(model.inspectorContent == .profile(profile.id))
        #expect(store.preferences.inspectorVisible)
    }

    @Test("The inspector follows selection changes even while its view is hidden")
    func inspectorTabWhileHidden() {
        let store = InspectorPreferencesStore(preferences: StudioPreferences(inspectorVisible: false))
        let model = StudioAppModel(service: StudioServiceStub(), preferencesStore: store)
        let profileID = UUID()
        model.destination = .profiles
        model.selectedProfileID = profileID
        model.inspectorTab = .bootMenu

        // Refreshing the same selection must preserve the operator's tab.
        model.destination = .profiles
        model.selectedProfileID = profileID
        #expect(model.inspectorTab == .bootMenu)

        model.selectedProfileID = UUID()
        #expect(model.inspectorTab == .details)
        model.inspectorTab = .bootMenu
        model.destination = .overview
        #expect(model.inspectorTab == .details)
        #expect(!model.isInspectorPresented)
        #expect(!model.isCompactInspectorPresented)
        #expect(!store.preferences.inspectorVisible)
    }

    @Test("compact inspection opens explicitly without changing the durable sidebar preference")
    func compactInspectionPreservesSidebarIntent() {
        let store = InspectorPreferencesStore(preferences: StudioPreferences(inspectorVisible: true))
        let model = StudioAppModel(service: StudioServiceStub(), preferencesStore: store)
        model.destination = .images
        let image = inspectorTestImage(id: UUID(), name: "Ubuntu")
        model.snapshot.images = [image]
        model.selectedImageIDs = [image.id]
        model.inspectorFitsCurrentWindow = false

        #expect(model.canPresentRightPanel)
        #expect(!model.canPresentInspector)
        #expect(!model.isInspectorVisibleInWorkspace)
        #expect(!model.isCompactInspectorPresented)

        model.toggleRightPanel()
        #expect(model.isCompactInspectorPresented)
        #expect(!model.isRightPanelVisibleInWorkspace)
        #expect(model.inspectorContent == .image(image.id))
        #expect(model.isInspectorPresented)
        #expect(store.preferences.inspectorVisible)

        model.toggleRightPanel()
        #expect(!model.isCompactInspectorPresented)
        #expect(model.isInspectorPresented)

        model.selectedImageIDs = []
        model.toggleRightPanel()
        #expect(!model.isCompactInspectorPresented)
        model.destination = .network
        #expect(!model.canPresentRightPanel)
        model.toggleRightPanel()
        #expect(!model.isCompactInspectorPresented)
    }

    @Test("compact inspector hands off organization only after its sheet closes")
    func compactInspectorDefersSiblingPresentation() {
        let model = StudioAppModel(service: StudioServiceStub())
        let image = inspectorTestImage(id: UUID(), name: "Ubuntu")
        model.snapshot.images = [image]
        model.destination = .images
        model.selectedImageIDs = [image.id]
        model.isCompactInspectorPresented = true

        model.presentBulkOrganizer()

        #expect(!model.isCompactInspectorPresented)
        #expect(!model.isShowingBulkOrganizer)
        model.completeCompactInspectorDismissal()
        #expect(model.isShowingBulkOrganizer)

        model.isShowingBulkOrganizer = false
        model.completeCompactInspectorDismissal()
        #expect(!model.isShowingBulkOrganizer, "A dismissed inspector must not replay its action")
    }

    @Test("global commands wait for compact details to close on any destination")
    func compactInspectorDefersGlobalCommands() {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        let model = StudioAppModel(service: service)
        model.destination = .overview
        model.isCompactInspectorPresented = true
        model.presentOperations()
        #expect(!model.isCompactInspectorPresented)
        #expect(!model.isShowingOperations)
        model.completeCompactInspectorDismissal()
        #expect(model.isShowingOperations)
        model.isShowingOperations = false

        model.isCompactInspectorPresented = true
        model.presentImporter()
        #expect(!model.isCompactInspectorPresented)
        #expect(!model.isShowingImporter)
        model.completeCompactInspectorDismissal()
        #expect(model.isShowingImporter)
    }

    @Test("search and guided setup wait for compact details and never stack over another workflow")
    func compactInspectorDefersNewWorkflows() {
        let model = StudioAppModel(service: StudioServiceStub())
        model.isCompactInspectorPresented = true
        model.presentCommandPalette()
        #expect(!model.isCompactInspectorPresented)
        #expect(!model.isShowingCommandPalette)
        model.completeCompactInspectorDismissal()
        #expect(model.isShowingCommandPalette)
        model.presentSetupAssistant()
        #expect(!model.isShowingSetupAssistant)
        model.isShowingCommandPalette = false

        model.isCompactInspectorPresented = true
        model.presentSetupAssistant()
        #expect(!model.isCompactInspectorPresented)
        #expect(!model.isShowingSetupAssistant)
        model.completeCompactInspectorDismissal()
        #expect(model.destination == .profiles)
        #expect(model.isShowingSetupAssistant)
        model.presentCommandPalette()
        #expect(!model.isShowingCommandPalette)
        model.isShowingSetupAssistant = false
        model.completeCompactInspectorDismissal()
        #expect(!model.isShowingSetupAssistant)
    }

    @Test("search cannot reveal catalog records removed since its results were shown")
    func searchRevealRequiresCurrentCatalogIdentity() {
        let model = StudioAppModel(service: StudioServiceStub())
        let image = inspectorTestImage(id: UUID(), name: "Ubuntu")
        let profile = inspectorTestProfile(id: UUID())
        model.snapshot.images = [image]
        model.snapshot.profiles = [profile]
        model.revealImage(UUID())
        #expect(model.destination == .overview)
        #expect(model.pendingImageRevealID == nil)
        model.revealImage(image.id)
        #expect(model.destination == .images)
        #expect(model.pendingImageRevealID == image.id)
        model.revealProfile(UUID())
        #expect(model.destination == .images)
        #expect(model.pendingProfileRevealID == nil)
        model.revealProfile(profile.id)
        #expect(model.destination == .profiles)
        #expect(model.pendingProfileRevealID == profile.id)
    }

    @Test("navigation dismisses compact details and cancels a queued sibling workflow")
    func navigationDismissesCompactDetails() {
        let model = StudioAppModel(service: StudioServiceStub())
        model.destination = .diagnostics
        model.isCompactInspectorPresented = true
        model.navigate(to: .diagnostics)
        #expect(!model.isCompactInspectorPresented, "Same-route navigation must reveal the destination")

        let image = inspectorTestImage(id: UUID(), name: "Ubuntu")
        model.snapshot.images = [image]
        model.destination = .images
        model.selectedImageIDs = [image.id]
        model.isCompactInspectorPresented = true
        model.presentBulkOrganizer()
        model.navigate(to: .profiles)
        model.completeCompactInspectorDismissal()
        #expect(!model.isShowingBulkOrganizer)
    }

    @Test("selection-oriented inspectors only reserve space for meaningful content")
    func contentAvailabilityFollowsSelection() {
        let store = InspectorPreferencesStore(
            preferences: StudioPreferences(inspectorVisible: true)
        )
        let model = StudioAppModel(
            service: StudioServiceStub(),
            preferencesStore: store
        )
        model.inspectorFitsCurrentWindow = true

        for destination in [
            StudioDestination.overview,
            .downloads,
            .activity,
            .diagnostics,
        ] {
            model.destination = destination
            #expect(model.canPresentInspector)
        }

        model.destination = .network
        #expect(!model.canPresentInspector)
        #expect(model.canPresentRightPanel)
        #expect(model.isRightPanelVisibleInWorkspace)
        model.toggleRightPanel()
        #expect(!model.isRightPanelVisibleInWorkspace)
        model.toggleRightPanel()
        #expect(model.isRightPanelVisibleInWorkspace)

        model.destination = .images
        #expect(!model.canPresentInspector)
        let firstImage = inspectorTestImage(id: UUID(), name: "Ubuntu")
        let secondImage = inspectorTestImage(id: UUID(), name: "Debian")
        model.snapshot.images = [firstImage, secondImage]
        model.selectedImageIDs = [firstImage.id]
        #expect(model.canPresentInspector)
        #expect(model.inspectorContent == .image(firstImage.id))
        model.selectedImageIDs = [firstImage.id, secondImage.id]
        #expect(model.canPresentInspector)
        #expect(model.inspectorContent == .imageSelection([firstImage.id, secondImage.id]))
        model.selectedImageIDs = []
        #expect(!model.canPresentInspector)

        model.destination = .profiles
        #expect(!model.canPresentInspector)
        let firstProfile = inspectorTestProfile(id: UUID())
        let secondProfile = inspectorTestProfile(id: UUID())
        model.snapshot.profiles = [firstProfile, secondProfile]
        model.selectedProfileID = firstProfile.id
        #expect(model.canPresentInspector)
        #expect(model.inspectorContent == .profile(firstProfile.id))
        model.selectedProfileID = secondProfile.id
        #expect(model.inspectorContent == .profile(secondProfile.id))
        model.selectedProfileID = nil
        #expect(!model.canPresentInspector)

        model.destination = .devices
        #expect(!model.canPresentInspector)
        let firstSession = inspectorTestSession(id: UUID())
        let secondSession = inspectorTestSession(id: UUID())
        model.snapshot.sessions = [firstSession, secondSession]
        #expect(!model.canPresentInspector)
        model.selectedSessionID = firstSession.id
        #expect(model.canPresentInspector)
        #expect(model.inspectorContent == .session(firstSession.id))
        model.selectedSessionID = secondSession.id
        #expect(model.inspectorContent == .session(secondSession.id))
    }
}

@MainActor
private final class InspectorPreferencesStore: StudioPreferencesStoring {
    var preferences: StudioPreferences

    init(preferences: StudioPreferences) {
        self.preferences = preferences
    }

    func load() -> StudioPreferences { preferences }
    func save(_ preferences: StudioPreferences) { self.preferences = preferences }
}

private func inspectorTestImage(id: UUID, name: String) -> StudioBootImage {
    StudioBootImage(
        id: id,
        name: name,
        release: "26.04",
        family: .ubuntu,
        architecture: "x86_64",
        sizeBytes: 1_024,
        readiness: .ready,
        secureBoot: false,
        checksum: String(repeating: "a", count: 64),
        importedAt: Date(timeIntervalSince1970: 1_700_000_000)
    )
}

private func inspectorTestProfile(id: UUID) -> StudioBootProfile {
    StudioBootProfile(
        id: id,
        name: "Ubuntu",
        subtitle: "Manual installer",
        imageID: nil,
        isEnabled: true,
        isDefault: true,
        timeoutSeconds: 8,
        firmware: "UEFI"
    )
}

private func inspectorTestSession(id: UUID) -> StudioClientSession {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    return StudioClientSession(
        id: id,
        deviceName: "Test laptop",
        manufacturer: "Test",
        macAddress: "00:11:22:33:44:55",
        ipAddress: "192.0.2.10",
        firmware: "UEFI",
        architecture: "x86_64",
        imageName: "Ubuntu",
        stage: .menu,
        startedAt: now,
        lastSeen: now
    )
}
