import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@MainActor
@Suite("Persistent boot profile controls")
struct ProfileMutationTests {
    @Test("bounded catalog pages are collected without hiding later profiles")
    func paginatedProfilesAreCollected() async throws {
        let imageID = UUID()
        let profiles = (0..<9).map { index in
            BootProfile(name: "Profile \(index)", imageID: imageID)
        }
        let service = ProductionStudioService()
        var requestedOffsets: [Int] = []

        let collected = try await service.collectCatalogProfiles { request in
            let offset = request.cursor?.offset ?? 0
            requestedOffsets.append(offset)
            let values = Array(profiles.dropFirst(offset).prefix(request.limit))
            let nextOffset = offset + values.count
            return CatalogMetadataPage(
                revision: 7,
                values: .profiles(values),
                nextCursor: nextOffset < profiles.count ? CatalogMetadataCursor(
                    kind: .profiles,
                    revision: 7,
                    offset: nextOffset
                ) : nil
            )
        }

        #expect(collected == profiles)
        #expect(requestedOffsets == [0, 4, 8])
    }

    @Test("enabled and default controls replace app state with the daemon response")
    func profileControlsUseAuthoritativeResponse() async throws {
        let profileID = UUID(uuidString: "C3CF52CD-DAA0-4EDC-A40A-9B0B916670EF")!
        let imageID = UUID(uuidString: "6B132F3B-420C-443C-8B2B-32E6B858E75B")!
        var initial = StudioSnapshot.empty
        initial.profiles = [StudioBootProfile(
            id: profileID,
            name: "Ubuntu",
            subtitle: "Ubuntu 24.04",
            imageID: imageID,
            isEnabled: true,
            isDefault: true,
            timeoutSeconds: 8,
            firmware: "uefiX64"
        )]
        var disabled = initial
        disabled.profiles[0].isEnabled = false
        disabled.profiles[0].isDefault = false
        disabled.revision = 2
        var madeDefault = initial
        madeDefault.revision = 3

        let service = StudioServiceStub()
        service.initialSnapshot = initial
        service.supportsProfileEditing = true
        service.profileEnabledResults = [.success(disabled)]
        service.defaultProfileResults = [.success(madeDefault)]
        let model = StudioAppModel(service: service)

        model.setProfileEnabled(profileID, enabled: false)
        await waitForProfileCommand(model)
        #expect(service.profileEnabledCalls.count == 1)
        #expect(service.profileEnabledCalls[0].0 == profileID)
        #expect(service.profileEnabledCalls[0].1 == false)
        #expect(model.snapshot.profiles == disabled.profiles)
        #expect(model.snapshot.revision == disabled.revision)

        model.makeDefaultProfile(profileID)
        await waitForProfileCommand(model)
        #expect(service.defaultProfileCalls == [profileID])
        #expect(model.snapshot.profiles == madeDefault.profiles)
        #expect(model.snapshot.revision == madeDefault.revision)
    }

    @Test("failed profile writes retain prior app state and surface the error")
    func profileFailureDoesNotBecomeLocalState() async {
        let profileID = UUID()
        var initial = StudioSnapshot.empty
        initial.profiles = [StudioBootProfile(
            id: profileID,
            name: "Debian",
            subtitle: "Debian 13",
            imageID: UUID(),
            isEnabled: true,
            isDefault: false,
            timeoutSeconds: 8,
            firmware: "legacyBIOS"
        )]
        let service = StudioServiceStub()
        service.initialSnapshot = initial
        service.supportsProfileEditing = true
        service.profileEnabledResults = [.failure(StudioProfileTestError.rejected)]
        let model = StudioAppModel(service: service)

        model.setProfileEnabled(profileID, enabled: false)
        await waitForProfileCommand(model)
        #expect(model.snapshot.profiles == initial.profiles)
        #expect(model.snapshot.revision == initial.revision)
        #expect(model.presentedError?.contains("rejected") == true)
    }
}

@MainActor
private func waitForProfileCommand(_ model: StudioAppModel) async {
    for _ in 0..<1_000 where model.isPerformingCommand {
        await Task.yield()
    }
}

private enum StudioProfileTestError: LocalizedError {
    case rejected
    var errorDescription: String? { "Profile update rejected" }
}
