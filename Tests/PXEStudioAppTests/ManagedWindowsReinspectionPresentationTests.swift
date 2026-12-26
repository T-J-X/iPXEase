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
