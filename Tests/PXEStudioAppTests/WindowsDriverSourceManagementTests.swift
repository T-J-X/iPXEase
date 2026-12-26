import Foundation
import PXECore
import PXEServiceKit
import Testing
@testable import PXEStudioApp

@Suite("Windows driver source management")
@MainActor
struct WindowsDriverSourceManagementTests {
    @Test("profile links distinguish prepared packages from advisory references, including disabled profiles")
    func linksPreserveSelectionMeaning() throws {
        let source = makeSource()
        let payload = try makePayload(sourceID: source.id)
        let inventory = makeProfile(name: "Inventory only", customization: .init(driverSourceID: source.id))
        let prepared = makeProfile(name: "Attached", customization: .init(windowsDriverPayload: payload))
        let unrelated = makeProfile(name: "Unrelated", customization: .init(driverSourceID: UUID()))
        let links = StudioWindowsDriverSourcePresentation.linkedProfiles(
            sourceID: source.id, profiles: [unrelated, inventory, prepared]
        )
        #expect(links.map(\.id) == [prepared.id, inventory.id])
        #expect(links.first?.hasPreparedPackage == true)
        #expect(links.last?.hasPreparedPackage == false)
        #expect(links.allSatisfy { !$0.isEnabled })
        #expect(links.last?.detail == "Inventory reference only · Profile disabled")
    }

    @Test("removal binds the recorded revision and waits for confirmed inventory")
    func removalConfirmsAuthoritativeListing() async {
        let source = makeSource(revision: 4)
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.windowsDriverSourceResults = [.success([source]), .success([])]
        let model = StudioAppModel(service: service)
        await model.refreshWindowsDriverSources()

        await model.removeWindowsDriverSource(source)

        #expect(service.removedWindowsDriverSources == [.init(id: source.id, expectedRevision: 4)])
        #expect(model.windowsDriverSources.isEmpty)
        #expect(model.windowsDriverSourceFailure == nil)
        #expect(model.removingWindowsDriverSourceID == nil)
        #expect(!model.isAddingWindowsDriverSource)
        #expect(model.operations.history.first?.outcome == .succeeded)
    }

    @Test("a stale removal confirmation does not submit a newer inventory row")
    func staleConfirmationCannotRemoveUpdatedSource() async {
        let original = makeSource()
        var updated = original
        updated.revision = 2
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.windowsDriverSourceResults = [.success([updated])]
        let model = StudioAppModel(service: service)
        await model.refreshWindowsDriverSources()

        await model.removeWindowsDriverSource(original)

        #expect(service.removedWindowsDriverSources.isEmpty)
        #expect(model.windowsDriverSources == [updated])
        #expect(model.presentedError?.contains("changed") == true)
    }

    @Test("disabled profiles protect both inventory references and prepared packages", arguments: [false, true])
    func linkedDraftBlocksRemoval(hasPreparedPackage: Bool) async throws {
        let source = makeSource()
        let customization = hasPreparedPackage
            ? BootInstallCustomizationProfile(windowsDriverPayload: try makePayload(sourceID: source.id))
            : BootInstallCustomizationProfile(driverSourceID: source.id)
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.initialSnapshot.profiles = [makeProfile(name: "Disabled draft", customization: customization)]
        service.windowsDriverSourceResults = [.success([source])]
        let model = StudioAppModel(service: service)
        await model.refreshWindowsDriverSources()

        await model.removeWindowsDriverSource(source)

        #expect(service.removedWindowsDriverSources.isEmpty)
        #expect(model.windowsDriverSources == [source])
        #expect(model.presentedError?.contains("linked") == true)
    }

    @Test("server-side removal rejection retains the inventory without claiming success")
    func authoritativeDependencyRejectionIsTruthful() async {
        let source = makeSource()
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.windowsDriverSourceResults = [.success([source])]
        service.windowsDriverSourceRemovalHandler = { _ in
            throw ServiceError.invalidConfiguration("A newly saved profile uses this source.")
        }
        let model = StudioAppModel(service: service)
        await model.refreshWindowsDriverSources()

        await model.removeWindowsDriverSource(source)

        #expect(model.windowsDriverSources == [source])
        #expect(model.windowsDriverSourcesAreStale)
        #expect(model.windowsDriverSourceFailure != nil)
        #expect(service.listWindowsDriverSourcesCalls == 1)
        #expect(model.removingWindowsDriverSourceID == nil)
        if case .failed = model.operations.history.first?.outcome {} else {
            Issue.record("A rejected inventory removal was reported as successful.")
        }
    }

    @Test("unconfirmed removal retains the last known inventory for retry", arguments: [false, true])
    func missingRemovalConfirmationRetainsInventory(refreshFails: Bool) async {
        let source = makeSource()
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.windowsDriverSourceResults = [
            .success([source]),
            refreshFails ? .failure(StudioServiceError.helperUnavailable) : .success([source]),
        ]
        let model = StudioAppModel(service: service)
        await model.refreshWindowsDriverSources()

        await model.removeWindowsDriverSource(source)

        #expect(service.removedWindowsDriverSources.count == 1)
        #expect(model.windowsDriverSources == [source])
        #expect(model.windowsDriverSourcesAreStale)
        #expect(model.windowsDriverSourceFailure != nil)
        #expect(!model.isAddingWindowsDriverSource)
    }

    private func makeSource(revision: UInt64 = 1) -> WindowsDriverSourceRecord {
        .init(
            sourceKind: .extractedDirectory, sourceName: "VMD", displayHint: "Selected VMD folder",
            sourceSHA256: String(repeating: "a", count: 64), sourceByteCount: 1_024,
            disposition: .inventoryReady, infRecordCount: 1, architectureCount: 1,
            hardwareIDCount: 1, revision: revision
        )
    }

    private func makePayload(sourceID: UUID) throws -> WindowsDriverDeliveryReference {
        .init(sourceID: sourceID, manifest: .init(
            kind: .metadata,
            relativePath: try ManagedRelativePath("DriverPayloads/\(sourceID.uuidString)/manifest.json"),
            byteCount: 128, sha256: String(repeating: "b", count: 64)
        ))
    }

    private func makeProfile(name: String, customization: BootInstallCustomizationProfile) -> StudioBootProfile {
        .init(
            id: UUID(), name: name, subtitle: "Fixture", imageID: UUID(), isEnabled: false,
            isDefault: false, timeoutSeconds: 8, firmware: "UEFI x64", customization: customization
        )
    }
}
