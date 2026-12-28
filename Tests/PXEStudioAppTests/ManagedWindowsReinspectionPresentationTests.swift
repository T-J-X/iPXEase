import Foundation
import PXECore
import PXEServiceKit
import Testing
@testable import PXEStudioApp

@Suite("Managed Windows ISO recheck", .serialized)
@MainActor
struct ManagedWindowsReinspectionPresentationTests {
    @Test("explicit recheck prepares older media or refreshes ready media without replacing saved links",
          arguments: [false, true])
    func recheckPreservesSavedLinks(alreadyPrepared: Bool) async throws {
        let fixture = makeFixture()
        let service = fixture.service
        if alreadyPrepared {
            service.initialSnapshot.images[0].readiness = .ready
            fixture.model.snapshot.images[0].readiness = .ready
        }
        var prepared = service.initialSnapshot
        prepared.revision += 1
        prepared.images[0].readiness = .ready
        prepared.images[0].supportedFirmware = [.uefiX64]
        prepared.images[0].metadata["windows.bootBuild"] = "26100"
        service.managedWindowsReinspectionHandler = { imageID, revision, progress in
            #expect(imageID == fixture.imageID)
            #expect(revision == 41)
            await progress?(.init(phase: .inspecting))
            return prepared
        }

        #expect(service.managedWindowsReinspectionRequests.isEmpty)
        #expect(fixture.model.managedWindowsRecheckAvailability(for: fixture.imageID).isEnabled)
        fixture.model.reinspectManagedWindowsImage(fixture.imageID)
        try await waitUntil { !fixture.model.isPreparingReferencedImage }

        #expect(service.managedWindowsReinspectionRequests.count == 1)
        #expect(service.imageLocationListingCalls == [fixture.imageID])
        #expect(fixture.model.snapshot.images[0].id == fixture.imageID)
        #expect(fixture.model.snapshot.images[0].checksum == fixture.digest)
        #expect(fixture.model.snapshot.images[0].readiness == .ready)
        #expect(fixture.model.snapshot.images[0].metadata["windows.bootBuild"] == "26100")
        #expect(!fixture.model.managedWindowsRecheckAvailability(for: fixture.imageID).isEnabled)
        #expect(fixture.model.snapshot.profiles[0].imageID == fixture.imageID)
        #expect(fixture.model.snapshot.profiles[0].id == fixture.profileID)
        #expect(!fixture.model.snapshot.profiles[0].isEnabled)
        #expect(service.importedURLs.isEmpty)
        #expect(service.startCalls == 0)
        #expect(service.startQualificationCaptureCalls == 0)
        #expect(fixture.model.imagePreparationState(for: fixture.imageID) == .ready)
    }

    @Test("Setup suggestions require the current managed Windows record")
    func currentSetupSource() throws {
        let fixture = makeFixture()
        let model = fixture.model
        let id = fixture.imageID
        #expect(model.windowsSetupSource(for: id) == nil)
        model.snapshot.images[0].readiness = .ready
        model.snapshot.images[0].metadata["windows.language"] = "fr-FR"
        WindowsSetupEditions.record(["Pro, Education", "Home"], in: &model.snapshot.images[0].metadata)
        model.snapshot.generatedAt = Date()
        let original = model.snapshot
        let source = try #require(model.windowsSetupSource(for: id))
        #expect(source.editions == ["Pro, Education", "Home"])
        #expect(source.language == "fr-FR")
        #expect(model.windowsSetupSource(for: UUID()) == nil)
        model.snapshot.images[0].isReferencedOnly = true
        #expect(model.windowsSetupSource(for: id) == nil)
        model.snapshot = original
        model.snapshot.images[0].family = .ubuntu
        #expect(model.windowsSetupSource(for: id) == nil)
        model.snapshot = original
        model.snapshot.connectionState = .stale
        #expect(model.windowsSetupSource(for: id) == nil)
        model.snapshot = original
        model.snapshot.generatedAt = .distantPast
        #expect(model.windowsSetupSource(for: id) == nil)
        #expect(fixture.service.startCalls == 0)
    }

    enum RefreshReply: CaseIterable, Sendable {
        case oldReply, missingVersion, expired, malformed, referenced, olderSetup, newerConfirmation
    }

    @Test("Refreshing a Ready ISO needs current Setup evidence, including after a later catalog update",
          arguments: RefreshReply.allCases)
    func refreshConfirmsSetupVersion(_ reply: RefreshReply) async throws {
        let fixture = makeFixture()
        let model = fixture.model
        model.snapshot.images[0].readiness = .ready
        let original = model.snapshot
        var result = original
        result.revision += 1
        result.images[0].metadata["windows.bootBuild"] = "26100"
        switch reply {
        case .oldReply: result.revision = original.revision - 1
        case .missingVersion: result.images[0].metadata["windows.bootBuild"] = nil
        case .expired: result.generatedAt = .distantPast
        case .malformed: result.images[0].metadata["windows.bootBuild"] = "unknown"
        case .referenced: result.images[0].isReferencedOnly = true
        case .olderSetup: result.images[0].metadata["windows.bootBuild"] = "22621"
        case .newerConfirmation: result.images[0].metadata["windows.bootBuild"] = nil
        }
        fixture.service.managedWindowsReinspectionHandler = { _, _, _ in
            if reply == .newerConfirmation {
                var latest = original
                latest.revision = result.revision + 1
                latest.images[0].metadata["windows.bootBuild"] = "26100"
                #expect(model.applySnapshot(latest))
            }
            return result
        }
        model.reinspectManagedWindowsImage(fixture.imageID)
        try await waitUntil { !model.isPreparingReferencedImage }
        #expect(model.snapshot.profiles == original.profiles)
        #expect(fixture.service.startCalls == 0)
        if reply == .olderSetup || reply == .newerConfirmation {
            #expect(model.imagePreparationState(for: fixture.imageID) == .ready)
            return
        }
        guard case .failed(let message) = model.imagePreparationState(for: fixture.imageID) else {
            Issue.record("The old Ready row cannot confirm this Setup refresh.")
            return
        }
        #expect(message.contains("Windows Setup"))
        var next = original
        next.revision = model.snapshot.revision + 1
        #expect(model.applySnapshot(next))
        #expect(model.imagePreparationState(for: fixture.imageID) == .failed(message))
        next.revision += 1
        next.images[0].metadata["windows.bootBuild"] = "26100"
        next.images[0].sizeBytes += 1
        #expect(model.applySnapshot(next))
        #expect(model.imagePreparationState(for: fixture.imageID) == .failed(message))
        next.revision += 1
        next.images[0].sizeBytes = original.images[0].sizeBytes
        #expect(model.applySnapshot(next))
        #expect(model.imagePreparationState(for: fixture.imageID) == .ready)
    }

    @Test("cancel retains admission until the physical service operation returns")
    func cancelledRecheckRetainsAdmission() async throws {
        let fixture = makeFixture()
        let gate = ReinspectionGate()
        defer {
            fixture.model.cancelImagePreparation(for: fixture.imageID)
            gate.finish()
        }
        fixture.service.managedWindowsReinspectionHandler = { _, _, progress in
            await progress?(.init(phase: .inspecting))
            await gate.wait()
            throw CancellationError()
        }
        fixture.model.reinspectManagedWindowsImage(fixture.imageID)
        try await waitUntil { gate.hasEntered }
        #expect(fixture.model.managedWindowsRecheckProgress(for: fixture.imageID)?.phase == .inspecting)

        fixture.model.cancelImagePreparation(for: fixture.imageID)
        #expect(fixture.model.isCancellingManagedWindowsRecheck(fixture.imageID))
        #expect(fixture.model.isPreparingReferencedImage)
        #expect(!fixture.model.managedWindowsRecheckAvailability(for: fixture.imageID).isEnabled)
        fixture.model.reinspectManagedWindowsImage(fixture.imageID)
        #expect(fixture.service.managedWindowsReinspectionRequests.count == 1)

        gate.finish()
        try await waitUntil { !fixture.model.isPreparingReferencedImage }
        #expect(fixture.model.imagePreparationState(for: fixture.imageID) == .cancelled)
        #expect(fixture.model.managedWindowsRecheckProgress(for: fixture.imageID) == nil)
        #expect(fixture.model.snapshot.images[0].readiness == .actionRequired)
        #expect(fixture.model.snapshot.profiles[0].imageID == fixture.imageID)
    }

    @Test("a running server keeps recheck unavailable")
    func activeServerRetainsSource() {
        let fixture = makeFixture(phase: .online)
        #expect(!fixture.model.managedWindowsRecheckAvailability(for: fixture.imageID).isEnabled)
        fixture.model.reinspectManagedWindowsImage(fixture.imageID)
        #expect(fixture.service.managedWindowsReinspectionRequests.isEmpty)
        #expect(fixture.service.imageLocationListingCalls.isEmpty)
    }

    private struct Fixture {
        let model: StudioAppModel
        let service: StudioServiceStub
        let imageID: UUID
        let profileID: UUID
        let digest: String
    }

    private func makeFixture(phase: StudioServerPhase = .offline) -> Fixture {
        let imageID = UUID()
        let profileID = UUID()
        let digest = String(repeating: "a", count: 64)
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.supportsManagedWindowsReinspection = true
        var snapshot = StudioSnapshot.empty
        snapshot.phase = phase
        snapshot.connectionState = .available
        snapshot.revision = 7
        snapshot.authoritativeActiveWorkCount = 0
        snapshot.images = [StudioBootImage(
            id: imageID, name: "Windows 11 IoT", release: "26H2", family: .windows,
            architecture: "x86_64", sizeBytes: 1_024, readiness: .actionRequired,
            secureBoot: false, checksum: digest, importedAt: .now
        )]
        snapshot.profiles = [StudioBootProfile(
            id: profileID, name: "My attended install", subtitle: "Windows",
            imageID: imageID, isEnabled: false, isDefault: false,
            timeoutSeconds: 8, firmware: "UEFI x64", allowedFirmware: [.uefiX64],
            windowsSMBMode: .authenticatedSession
        )]
        service.initialSnapshot = snapshot
        service.imageLocationListingResults = [.success(ImageLocationDisclosureListing(
            revision: 41, canonicalImageID: imageID, canonicalDisplayName: "Windows 11 IoT",
            locations: [ImageLocationDisclosure(
                id: imageID, canonicalImageID: imageID, ownership: .managed,
                storedFilename: "\(imageID.uuidString).iso", availability: .available,
                isPrimary: true, verifiedAt: .now, createdAt: .now
            )]
        ))]
        let model = StudioAppModel(
            service: service,
            preferencesStore: VolatileStudioPreferencesStore(StudioPreferences()),
            launchArguments: []
        )
        return .init(model: model, service: service, imageID: imageID, profileID: profileID, digest: digest)
    }

    private func waitUntil(_ condition: @MainActor () -> Bool) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(2))
        while !condition() {
            guard clock.now < deadline else {
                Issue.record("The recheck did not reach the expected bounded state.")
                throw CancellationError()
            }
            await Task.yield()
        }
    }
}

@MainActor
private final class ReinspectionGate {
    private var continuation: CheckedContinuation<Void, Never>?
    private var completed = false
    private(set) var hasEntered = false

    func wait() async {
        hasEntered = true
        guard !completed else { return }
        await withCheckedContinuation { continuation = $0 }
    }

    func finish() {
        completed = true
        let current = continuation
        continuation = nil
        current?.resume()
    }
}
