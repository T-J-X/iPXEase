import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Native boot catalogue status presentation")
struct BootCatalogueStatusPresentationTests {
    @Test("native status resolves only exact immutable Active catalogue truth")
    func activePublicationSourceIsExact() throws {
        let generationID = statusUUID(900)
        let catalogue = try BootCatalogueSnapshot(
            generationID: generationID,
            revision: 7,
            entries: [statusEntry(
                profile: statusProfile(index: 1, family: .windows, isDefault: true),
                title: "Windows",
                state: .unloaded,
                generationID: generationID,
                index: 1
            )]
        )
        let active = BootMenuPublicationSnapshot(
            state: .active,
            generationID: generationID,
            catalogRevision: 7,
            catalogue: catalogue,
            observedAt: Date(timeIntervalSince1970: 10)
        )
        #expect(StudioBootCatalogueStatusSource.resolve(active) == catalogue)

        var mismatchedGeneration = active
        mismatchedGeneration.generationID = statusUUID(901)
        #expect(StudioBootCatalogueStatusSource.resolve(mismatchedGeneration) == nil)

        var mismatchedRevision = active
        mismatchedRevision.catalogRevision = 8
        #expect(StudioBootCatalogueStatusSource.resolve(mismatchedRevision) == nil)

        var unavailable = active
        unavailable.state = .unavailable
        #expect(StudioBootCatalogueStatusSource.resolve(unavailable) == nil)

        let legacy = BootMenuPublicationSnapshot(
            state: .active,
            generationID: generationID,
            catalogRevision: 7,
            observedAt: Date(timeIntervalSince1970: 10)
        )
        #expect(StudioBootCatalogueStatusSource.resolve(legacy) == nil)
    }

    @Test("native sections preserve category and typed status order")
    func sectionAndStatusOrder() throws {
        let generationID = statusUUID(900)
        let loadedProfile = try statusProfile(index: 1, family: .windows, isDefault: true)
        let loadedIdentity = try BootCataloguePayloadIdentity(
            profile: loadedProfile,
            preparedPayloadSHA256: statusDigest("c")
        )
        let loaded = try statusEntry(
            profile: loadedProfile,
            title: "Windows managed",
            state: .loaded(loadedIdentity),
            generationID: generationID,
            index: 1
        )
        let unloaded = try statusEntry(
            profile: statusProfile(
                index: 2,
                family: .ubuntu,
                authority: .attachedSource(
                    sourceID: statusUUID(102),
                    observationID: statusUUID(202),
                    sourceRevision: 3
                )
            ),
            title: "Ubuntu attached",
            state: .unloaded,
            generationID: generationID,
            index: 2
        )
        let unattended = try statusUnattendedEntry(
            index: 3,
            generationID: generationID
        )
        let discovery = try BootCatalogueEntry(
            discovery: BootCatalogueDiscoveryReference(
                sourceID: statusUUID(4),
                observationID: statusUUID(5),
                category: .needsReview,
                availability: .available,
                sortOrder: 9
            ),
            title: "Needs admission.iso"
        )
        let catalogue = try BootCatalogueSnapshot(
            generationID: generationID,
            revision: 10,
            entries: [discovery, unattended, unloaded, loaded]
        )

        let presentation = StudioBootCataloguePresentation(catalogue: catalogue)
        #expect(presentation.sections.map(\.category) == [
            .windows, .linux, .unattended, .needsReview,
        ])
        #expect(presentation.sections.map(\.rows.count) == [1, 1, 1, 1])
        #expect(presentation.sections[0].rows.map(\.statusTitle) == ["Loaded"])
        #expect(presentation.sections[1].rows.map(\.statusTitle) == ["Unloaded"])
        #expect(presentation.sections[2].rows.map(\.statusTitle) == ["Preparing"])
        #expect(presentation.sections[3].rows.map(\.statusTitle) == ["Unavailable"])
        #expect(presentation.summary == "4 entries · 3 selectable · 1 unavailable")
        #expect(presentation.detail.contains("1 profile is preparing"))
    }

    @Test("VoiceOver copy is textual, unique, and omits raw authority")
    func accessibilityIdentityAndCopy() throws {
        let generationID = statusUUID(900)
        let profile = try statusProfile(index: 20, family: .windows, isDefault: true)
        let entry = try statusEntry(
            profile: profile,
            title: "Windows accessible",
            state: .unloaded,
            generationID: generationID,
            index: 20
        )
        let discovery = try BootCatalogueEntry(
            discovery: BootCatalogueDiscoveryReference(
                sourceID: statusUUID(21),
                observationID: statusUUID(22),
                category: .needsReview,
                availability: .permissionBlocked,
                sortOrder: 1
            ),
            title: "Linux source"
        )
        let presentation = StudioBootCataloguePresentation(
            catalogue: try BootCatalogueSnapshot(
                generationID: generationID,
                revision: 1,
                entries: [discovery, entry]
            )
        )
        let rows = presentation.sections.flatMap(\.rows)

        #expect(Set(rows.map(\.accessibilityIdentifier)).count == rows.count)
        #expect(rows.allSatisfy { $0.accessibilityIdentifier.hasPrefix("bootCatalogue.entry.catalogue-") })
        #expect(rows[0].accessibilityLabel.contains("Windows"))
        #expect(rows[0].accessibilityLabel.contains("Unloaded"))
        #expect(rows[0].statusDetail.contains("prepares it on demand"))
        #expect(rows[1].accessibilityLabel.contains("Unavailable"))
        #expect(rows[1].statusDetail.contains("permission"))
        #expect(rows.allSatisfy { !$0.accessibilityIdentifier.contains(profile.profileID.uuidString) })
        #expect(rows.allSatisfy { !$0.subtitle.contains("boot/catalogue") })
    }

    @Test("thirty status rows stay present with stable accessibility IDs")
    func thirtyRows() throws {
        let generationID = statusUUID(900)
        var entries: [BootCatalogueEntry] = []
        for index in 1...10 {
            entries.append(try statusEntry(
                profile: statusProfile(
                    index: index,
                    family: .windows,
                    isDefault: index == 1
                ),
                title: "Windows \(index)",
                state: .unloaded,
                generationID: generationID,
                index: index
            ))
        }
        for index in 11...20 {
            entries.append(try statusEntry(
                profile: statusProfile(index: index, family: .ubuntu),
                title: "Linux \(index)",
                state: .unloaded,
                generationID: generationID,
                index: index
            ))
        }
        for index in 21...30 {
            entries.append(try statusUnattendedEntry(
                index: index,
                generationID: generationID
            ))
        }
        let presentation = StudioBootCataloguePresentation(
            catalogue: try BootCatalogueSnapshot(
                generationID: generationID,
                revision: 30,
                entries: entries.reversed()
            )
        )
        let rows = presentation.sections.flatMap(\.rows)

        #expect(rows.count == 30)
        #expect(presentation.sections.map(\.rows.count) == [10, 10, 10, 0])
        #expect(Set(rows.map(\.id)).count == 30)
        #expect(Set(rows.map(\.accessibilityIdentifier)).count == 30)
    }
}

private func statusEntry(
    profile: BootCatalogueProfileReference,
    title: String,
    state: BootCatalogueCacheState,
    generationID: UUID,
    index: Int
) throws -> BootCatalogueEntry {
    try BootCatalogueEntry(
        profile: profile,
        title: title,
        subtitle: "x86-64",
        cacheState: state,
        selectionCapability: BootCatalogueSelectionCapability(
            generationID: generationID,
            token: statusToken(index)
        )
    )
}

private func statusProfile(
    index: Int,
    family: OperatingSystemFamily,
    authority: BootCatalogueMediaAuthority = .managedLibrary,
    isDefault: Bool = false
) throws -> BootCatalogueProfileReference {
    try BootCatalogueProfileReference(
        profileID: statusUUID(index),
        revision: 1,
        media: BootCatalogueVerifiedMediaIdentity(
            imageID: statusUUID(index + 1_000),
            authority: authority,
            contentSHA256: statusDigest("1"),
            byteCount: Int64(index + 1_000_000)
        ),
        mediaFamily: family,
        mode: .manual,
        isEnabled: true,
        isDefault: isDefault,
        sortOrder: index,
        timeoutSeconds: 8,
        allowedFirmware: [.legacyBIOS, .uefiX64]
    )
}

private func statusUnattendedEntry(
    index: Int,
    generationID: UUID
) throws -> BootCatalogueEntry {
    let automation = try BootCatalogueAutomatedInstallIdentity(
        adapter: .ubuntuAutoinstall,
        recipePackManifestSHA256: statusDigest("a"),
        configurationBundleSHA256: statusDigest("b")
    )
    let profile = try BootCatalogueProfileReference(
        profileID: statusUUID(index),
        revision: 1,
        media: BootCatalogueVerifiedMediaIdentity(
            imageID: statusUUID(index + 1_000),
            authority: .managedLibrary,
            contentSHA256: statusDigest("1"),
            byteCount: Int64(index + 1_000_000)
        ),
        mediaFamily: .ubuntu,
        mode: .unattended(automation),
        isEnabled: true,
        isDefault: false,
        sortOrder: index,
        timeoutSeconds: 8,
        allowedFirmware: [.legacyBIOS, .uefiX64]
    )
    return try statusEntry(
        profile: profile,
        title: "Unattended \(index)",
        state: .preparing,
        generationID: generationID,
        index: index
    )
}

private func statusToken(_ index: Int) -> String {
    String(format: "%064llx", UInt64(index))
}

private func statusDigest(_ character: Character) -> String {
    String(repeating: String(character), count: 64)
}

private func statusUUID(_ value: Int) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", value))!
}
