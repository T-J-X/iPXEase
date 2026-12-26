import Foundation
import Testing
@testable import PXECore

@Suite("Boot catalogue presentation contract")
struct BootCataloguePresentationTests {
    @Test("managed and attached profiles remain selectable without exposing paths")
    func managedAndAttachedProfilesRemainEligible() throws {
        let generationID = fixtureUUID(900)
        let managed = try profileEntry(
            index: 1,
            generationID: generationID,
            family: .windows,
            authority: .managedLibrary,
            title: "Managed Windows",
            state: .unloaded,
            isDefault: true
        )
        let attached = try profileEntry(
            index: 2,
            generationID: generationID,
            family: .ubuntu,
            authority: .attachedSource(
                sourceID: fixtureUUID(202),
                observationID: fixtureUUID(302),
                sourceRevision: 7
            ),
            title: "Attached Ubuntu",
            state: .unloaded
        )
        let snapshot = try BootCatalogueSnapshot(
            generationID: generationID,
            revision: 4,
            entries: [attached, managed]
        )

        #expect(snapshot.orderedEntries.map(\.category) == [.windows, .linux])
        #expect(managed.isSelectable)
        #expect(attached.isSelectable)
        #expect(managed.selectionPath?.rawValue.contains("Managed") == false)
        #expect(attached.selectionPath?.rawValue.contains("Attached") == false)
        #expect(managed.selectionPath?.rawValue.contains(managed.profile!.profileID.uuidString) == false)
        #expect(attached.selectionPath?.rawValue.contains(attached.profile!.profileID.uuidString) == false)
        #expect(managed.selectionPath?.rawValue.hasSuffix("\(capabilityToken(1)).ipxe") == true)
        #expect(attached.selectionPath?.rawValue.hasSuffix("\(capabilityToken(2)).ipxe") == true)
    }

    @Test("unknown raw discovery is visible, disabled, and never inferred from filename")
    func rawDiscoveryCannotBecomeAuthority() throws {
        let discovery = try BootCatalogueDiscoveryReference(
            sourceID: fixtureUUID(10),
            observationID: fixtureUUID(11),
            category: .needsReview,
            availability: .available,
            sortOrder: 0
        )
        let entry = try BootCatalogueEntry(
            discovery: discovery,
            title: "Windows_11_Enterprise.iso"
        )

        #expect(entry.category == .needsReview)
        #expect(entry.cacheState == .unavailable(
            reason: "Media family is unknown. Add and verify in IPXease."
        ))
        #expect(!entry.isSelectable)
        #expect(entry.selectionCapability == nil)
        #expect(entry.profile == nil)
    }

    @Test("Unattended requires an explicit typed profile and verified media")
    func unattendedIsTyped() throws {
        let automation = try BootCatalogueAutomatedInstallIdentity(
            adapter: .ubuntuAutoinstall,
            recipePackManifestSHA256: digest("a"),
            configurationBundleSHA256: digest("b")
        )
        let media = try verifiedMedia(index: 20, authority: .managedLibrary)
        let profile = try BootCatalogueProfileReference(
            profileID: fixtureUUID(20),
            revision: 3,
            media: media,
            mediaFamily: .ubuntu,
            mode: .unattended(automation),
            isEnabled: true,
            isDefault: false,
            sortOrder: 2,
            timeoutSeconds: 9,
            allowedFirmware: [.legacyBIOS, .uefiX64]
        )
        let entry = try BootCatalogueEntry(
            profile: profile,
            title: "Ubuntu lab install",
            cacheState: .unloaded,
            selectionCapability: try capability(index: 20, generationID: fixtureUUID(900))
        )

        #expect(entry.category == .unattended)
        guard case .unattended(let identity) = profile.mode else {
            Issue.record("Expected an explicit unattended profile mode")
            return
        }
        #expect(identity.adapter == .ubuntuAutoinstall)

        #expect(throws: BootCataloguePresentationError.self) {
            _ = try BootCatalogueDiscoveryReference(
                sourceID: fixtureUUID(21),
                observationID: fixtureUUID(22),
                category: .unattended,
                availability: .available,
                sortOrder: 0
            )
        }
    }

    @Test("unsupported unattended adapters remain visible but cannot gain a route")
    func unsupportedUnattendedStaysUnavailable() throws {
        let automation = try BootCatalogueAutomatedInstallIdentity(
            adapter: .windowsUnattend,
            recipePackManifestSHA256: digest("c"),
            configurationBundleSHA256: digest("d")
        )
        let profile = try BootCatalogueProfileReference(
            profileID: fixtureUUID(30),
            revision: 1,
            media: verifiedMedia(index: 30, authority: .managedLibrary),
            mediaFamily: .windows,
            mode: .unattended(automation),
            isEnabled: true,
            isDefault: false,
            sortOrder: 0,
            timeoutSeconds: 8,
            allowedFirmware: [.uefiX64]
        )
        let reason = try #require(profile.unattendedPublicationBlockReason)
        let entry = try BootCatalogueEntry(
            profile: profile,
            title: "Windows unattended",
            cacheState: .unavailable(reason: reason),
            selectionCapability: nil
        )

        #expect(entry.category == .unattended)
        #expect(!entry.isSelectable)
        #expect(entry.statusDetail.contains("not completed"))
        #expect(throws: BootCataloguePresentationError.self) {
            _ = try BootCatalogueEntry(
                profile: profile,
                title: "Windows unattended",
                cacheState: .unloaded,
                selectionCapability: try capability(
                    index: 30,
                    generationID: fixtureUUID(900)
                )
            )
        }
    }

    @Test("Loaded identity must match the complete profile and media identity")
    func loadedIdentityIsExact() throws {
        let generationID = fixtureUUID(900)
        let profile = try profileReference(index: 40, family: .ubuntu)
        let identity = try BootCataloguePayloadIdentity(
            profile: profile,
            preparedPayloadSHA256: digest("e")
        )
        let entry = try BootCatalogueEntry(
            profile: profile,
            title: "Ubuntu exact cache",
            cacheState: .loaded(identity),
            selectionCapability: try capability(index: 40, generationID: generationID)
        )
        #expect(entry.cacheState == .loaded(identity))

        let wrongIdentity = try BootCataloguePayloadIdentity(
            profileID: profile.profileID,
            profileRevision: profile.revision + 1,
            imageID: profile.media.imageID,
            sourceContentSHA256: profile.media.contentSHA256,
            preparedPayloadSHA256: digest("f")
        )
        #expect(throws: BootCataloguePresentationError.self) {
            _ = try BootCatalogueEntry(
                profile: profile,
                title: "Wrong cache",
                cacheState: .loaded(wrongIdentity),
                selectionCapability: try capability(index: 41, generationID: generationID)
            )
        }
    }

    @Test("category order and thirty entries are stable and untruncated")
    func categoryOrderAndThirtyItems() throws {
        let generationID = fixtureUUID(900)
        var entries: [BootCatalogueEntry] = []
        for index in 1...10 {
            entries.append(try profileEntry(
                index: index,
                generationID: generationID,
                family: .windows,
                authority: .managedLibrary,
                title: "Windows \(index)",
                state: .unloaded,
                isDefault: index == 1
            ))
        }
        for index in 11...20 {
            entries.append(try profileEntry(
                index: index,
                generationID: generationID,
                family: .ubuntu,
                authority: .managedLibrary,
                title: "Linux \(index)",
                state: .unloaded
            ))
        }
        for index in 21...30 {
            entries.append(try unattendedEntry(index: index, generationID: generationID))
        }
        entries.reverse()

        let snapshot = try BootCatalogueSnapshot(
            generationID: generationID,
            revision: 12,
            entries: entries
        )
        #expect(snapshot.entries.count == 30)
        #expect(snapshot.sections.map(\.category) == [
            .windows, .linux, .unattended, .needsReview,
        ])
        #expect(snapshot.sections.map(\.entries.count) == [10, 10, 10, 0])
        #expect(Set(snapshot.entries.map(\.id)).count == 30)
        #expect(snapshot.orderedEntries.prefix(10).allSatisfy { $0.category == .windows })
        #expect(snapshot.orderedEntries.suffix(10).allSatisfy { $0.category == .unattended })

        let encoded = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(BootCatalogueSnapshot.self, from: encoded)
        #expect(decoded == snapshot)
    }

    @Test("capabilities are bound to one publication generation")
    func capabilityGenerationBinding() throws {
        let entry = try profileEntry(
            index: 50,
            generationID: fixtureUUID(901),
            family: .windows,
            authority: .managedLibrary,
            title: "Wrong generation",
            state: .unloaded
        )
        #expect(throws: BootCataloguePresentationError.self) {
            _ = try BootCatalogueSnapshot(
                generationID: fixtureUUID(900),
                revision: 1,
                entries: [entry]
            )
        }
    }

    @Test("Active publication carries the catalogue while legacy payloads decode nil")
    func activePublicationCatalogueRoundTripIsAdditive() throws {
        let generationID = fixtureUUID(900)
        let catalogue = try BootCatalogueSnapshot(
            generationID: generationID,
            revision: 6,
            entries: [profileEntry(
                index: 60,
                generationID: generationID,
                family: .windows,
                authority: .managedLibrary,
                title: "Windows publication",
                state: .unloaded,
                isDefault: true
            )]
        )
        let publication = BootMenuPublicationSnapshot(
            state: .active,
            generationID: generationID,
            catalogRevision: 6,
            catalogue: catalogue,
            observedAt: Date(timeIntervalSince1970: 10)
        )
        let encoder = JSONEncoder()
        let encoded = try encoder.encode(publication)
        #expect(try JSONDecoder().decode(
            BootMenuPublicationSnapshot.self,
            from: encoded
        ).catalogue == catalogue)

        var legacyObject = try #require(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        legacyObject.removeValue(forKey: "catalogue")
        let legacyData = try JSONSerialization.data(withJSONObject: legacyObject)
        #expect(try JSONDecoder().decode(
            BootMenuPublicationSnapshot.self,
            from: legacyData
        ).catalogue == nil)
    }
}

private func profileEntry(
    index: Int,
    generationID: UUID,
    family: OperatingSystemFamily,
    authority: BootCatalogueMediaAuthority,
    title: String,
    state: BootCatalogueCacheState,
    isDefault: Bool = false
) throws -> BootCatalogueEntry {
    let profile = try profileReference(
        index: index,
        family: family,
        authority: authority,
        isDefault: isDefault
    )
    return try BootCatalogueEntry(
        profile: profile,
        title: title,
        subtitle: "x86-64",
        cacheState: state,
        selectionCapability: state.isSelectable
            ? capability(index: index, generationID: generationID)
            : nil
    )
}

private func unattendedEntry(index: Int, generationID: UUID) throws -> BootCatalogueEntry {
    let automation = try BootCatalogueAutomatedInstallIdentity(
        adapter: .ubuntuAutoinstall,
        recipePackManifestSHA256: digest("a"),
        configurationBundleSHA256: digest("b")
    )
    let profile = try BootCatalogueProfileReference(
        profileID: fixtureUUID(index),
        revision: 1,
        media: verifiedMedia(index: index, authority: .managedLibrary),
        mediaFamily: .ubuntu,
        mode: .unattended(automation),
        isEnabled: true,
        isDefault: false,
        sortOrder: index,
        timeoutSeconds: 8,
        allowedFirmware: [.legacyBIOS, .uefiX64]
    )
    return try BootCatalogueEntry(
        profile: profile,
        title: "Unattended \(index)",
        cacheState: .unloaded,
        selectionCapability: capability(index: index, generationID: generationID)
    )
}

private func profileReference(
    index: Int,
    family: OperatingSystemFamily,
    authority: BootCatalogueMediaAuthority = .managedLibrary,
    isDefault: Bool = false
) throws -> BootCatalogueProfileReference {
    try BootCatalogueProfileReference(
        profileID: fixtureUUID(index),
        revision: 1,
        media: verifiedMedia(index: index, authority: authority),
        mediaFamily: family,
        mode: .manual,
        isEnabled: true,
        isDefault: isDefault,
        sortOrder: index,
        timeoutSeconds: 8,
        allowedFirmware: [.legacyBIOS, .uefiX64]
    )
}

private func verifiedMedia(
    index: Int,
    authority: BootCatalogueMediaAuthority
) throws -> BootCatalogueVerifiedMediaIdentity {
    try BootCatalogueVerifiedMediaIdentity(
        imageID: fixtureUUID(index + 1_000),
        authority: authority,
        contentSHA256: digest("1"),
        byteCount: Int64(1_000_000 + index)
    )
}

private func capability(
    index: Int,
    generationID: UUID
) throws -> BootCatalogueSelectionCapability {
    try BootCatalogueSelectionCapability(
        generationID: generationID,
        token: capabilityToken(index)
    )
}

private func capabilityToken(_ index: Int) -> String {
    String(format: "%064llx", UInt64(index))
}

private func digest(_ character: Character) -> String {
    String(repeating: String(character), count: 64)
}

private func fixtureUUID(_ value: Int) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", value))!
}
