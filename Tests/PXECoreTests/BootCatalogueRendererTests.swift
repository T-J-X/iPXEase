import Foundation
import Testing
@testable import PXECore

@Suite("Boot catalogue iPXE rendering")
struct BootCatalogueRendererTests {
    @Test("menu is deterministic, grouped, truthful, local-safe, and capability-routed")
    func groupedMenuContract() throws {
        let generationID = rendererUUID(900)
        let windows = try rendererProfileEntry(
            index: 1,
            generationID: generationID,
            family: .windows,
            title: "Windows 11",
            state: .unloaded,
            isDefault: true
        )
        let linuxProfile = try rendererProfileReference(index: 2, family: .ubuntu)
        let linuxIdentity = try BootCataloguePayloadIdentity(
            profile: linuxProfile,
            preparedPayloadSHA256: rendererDigest("b")
        )
        let linux = try BootCatalogueEntry(
            profile: linuxProfile,
            title: "Ubuntu 24.04",
            subtitle: "Desktop · x86-64",
            cacheState: .loaded(linuxIdentity),
            selectionCapability: rendererCapability(index: 2, generationID: generationID)
        )
        let unattended = try rendererUnattendedEntry(index: 3, generationID: generationID)
        let discovery = try BootCatalogueEntry(
            discovery: BootCatalogueDiscoveryReference(
                sourceID: rendererUUID(41),
                observationID: rendererUUID(42),
                category: .windows,
                availability: .available,
                sortOrder: 99
            ),
            title: "Unverified Windows ISO"
        )
        let unknownDiscovery = try BootCatalogueEntry(
            discovery: BootCatalogueDiscoveryReference(
                sourceID: rendererUUID(43),
                observationID: rendererUUID(44),
                category: .needsReview,
                availability: .available,
                sortOrder: 100
            ),
            title: "Mystery install media"
        )
        let catalogue = try BootCatalogueSnapshot(
            generationID: generationID,
            revision: 8,
            entries: [unattended, unknownDiscovery, discovery, linux, windows]
        )

        let first = try BootCatalogueIPXERenderer.renderMenu(
            endpoint: rendererEndpoint(),
            catalogue: catalogue
        )
        let second = try BootCatalogueIPXERenderer.renderMenu(
            endpoint: rendererEndpoint(),
            catalogue: catalogue
        )
        #expect(first == second)

        let windowsHeader = try #require(first.range(of: "=== WINDOWS ==="))
        let linuxHeader = try #require(first.range(of: "=== LINUX ==="))
        let unattendedHeader = try #require(first.range(of: "=== UNATTENDED ==="))
        let reviewHeader = try #require(first.range(of: "=== NEEDS REVIEW ==="))
        #expect(windowsHeader.lowerBound < linuxHeader.lowerBound)
        #expect(linuxHeader.lowerBound < unattendedHeader.lowerBound)
        #expect(unattendedHeader.lowerBound < reviewHeader.lowerBound)
        #expect(first.contains("item \(windows.id) \"Windows 11  [Unloaded]\""))
        #expect(first.contains("item \(linux.id) \"Ubuntu 24.04  [Loaded]\""))
        #expect(first.contains("item \(unattended.id) \"Ubuntu unattended  [Preparing]\""))
        #expect(first.contains("Unverified Windows ISO  [Unavailable — Add and verify in IPXease.]"))
        #expect(first.contains(
            "Mystery install media  [Unavailable — Media family is unknown. Add and verify in IPXease.]"
        ))
        #expect(!first.contains("item \(discovery.id) "))
        #expect(!first.contains(":\(discovery.id)\n"))
        #expect(!first.contains("item \(unknownDiscovery.id) "))
        #expect(!first.contains(":\(unknownDiscovery.id)\n"))
        #expect(unknownDiscovery.selectionCapability == nil)
        #expect(first.contains("item local \"Boot from local disk\""))
        #expect(first.contains("--default \(windows.id) selected"))
        #expect(first.contains("chain http://192.168.50.10:8080/boot/catalogue/select/\(rendererToken(1)).ipxe"))
        for entry in [windows, linux, unattended] {
            let path = try #require(entry.selectionPath)
            let route = try rendererEndpoint().url(for: path)
            #expect(first.contains(":\(entry.id)\nchain \(route) || goto selection_failed\nexit 0\n"))
        }

        for profile in [windows.profile!, linux.profile!, unattended.profile!] {
            #expect(!first.contains(profile.profileID.uuidString))
        }
        #expect(!first.contains("Images/"))
        #expect(!first.contains("Payloads/"))
    }

    @Test("thirty entries are rendered without truncation and with unique labels")
    func thirtyEntryMenu() throws {
        let generationID = rendererUUID(900)
        var entries: [BootCatalogueEntry] = []
        for index in 1...10 {
            entries.append(try rendererProfileEntry(
                index: index,
                generationID: generationID,
                family: .windows,
                title: "Windows \(index)",
                state: .unloaded,
                isDefault: index == 1
            ))
        }
        for index in 11...20 {
            entries.append(try rendererProfileEntry(
                index: index,
                generationID: generationID,
                family: .ubuntu,
                title: "Linux \(index)",
                state: .unloaded
            ))
        }
        for index in 21...30 {
            entries.append(try rendererUnattendedEntry(
                index: index,
                generationID: generationID
            ))
        }
        let catalogue = try BootCatalogueSnapshot(
            generationID: generationID,
            revision: 30,
            entries: entries.reversed()
        )
        let script = try BootCatalogueIPXERenderer.renderMenu(
            endpoint: rendererEndpoint(),
            catalogue: catalogue
        )

        #expect(catalogue.entries.count == 30)
        for entry in catalogue.entries {
            #expect(script.contains("item \(entry.id) "))
            #expect(script.contains("\n:\(entry.id)\n"))
            #expect(script.contains(entry.selectionPath!.rawValue))
        }
        #expect(Set(catalogue.entries.map(\.id)).count == 30)
        #expect(script.components(separatedBy: "=== NEEDS REVIEW ===").count - 1 == 2)
        #expect(script.components(separatedBy: "  [Unloaded]").count - 1 == 40)
        #expect(script.components(separatedBy: "  [Preparing]").count - 1 == 20)
    }

    @Test("first selection retries, exact cache hit chains, and failures return to menu")
    func selectionLifecycle() throws {
        let generationID = rendererUUID(900)
        let entry = try rendererProfileEntry(
            index: 70,
            generationID: generationID,
            family: .ubuntu,
            title: "Ubuntu on demand",
            state: .unloaded,
            isDefault: true
        )
        let endpoint = try rendererEndpoint()
        let returnURL = "http://192.168.50.10:8080/boot/menu.ipxe"
        let selectionURL = try #require(entry.selectionPath).rawValue

        let preparing = try BootCatalogueIPXERenderer.renderSelection(
            endpoint: endpoint,
            entry: entry,
            outcome: .preparing(retryAfterSeconds: 2)
        )
        #expect(preparing.contains("Preparing Ubuntu on demand"))
        #expect(preparing.contains("sleep 2"))
        #expect(preparing.contains("chain \(endpoint.origin)/\(selectionURL) || goto return_to_catalogue\nexit 0\n"))
        #expect(preparing.contains("chain \(returnURL) || exit 1"))

        let identity = try BootCataloguePayloadIdentity(
            profile: entry.profile!,
            preparedPayloadSHA256: rendererDigest("c")
        )
        let bootPath = try ManagedRelativePath("boot/prepared/cache-hit.ipxe")
        let loaded = try BootCatalogueIPXERenderer.renderSelection(
            endpoint: endpoint,
            entry: entry,
            outcome: .loaded(identity: identity, bootScriptPath: bootPath)
        )
        #expect(loaded.contains("Loaded Ubuntu on demand"))
        let preparedURL = "http://192.168.50.10:8080/boot/prepared/cache-hit.ipxe"
        #expect(loaded.contains("chain \(preparedURL) || goto return_to_catalogue\nexit 0\n"))
        #expect(!loaded.contains(identity.preparedPayloadSHA256))

        let failed = try BootCatalogueIPXERenderer.renderSelection(
            endpoint: endpoint,
            entry: entry,
            outcome: .unavailable(reason: "Preparation failed integrity validation.")
        )
        #expect(failed.contains("Unavailable: Preparation failed integrity validation."))
        #expect(failed.contains("goto return_to_catalogue"))
        #expect(failed.contains("chain \(returnURL) || exit 1"))

        let wrong = try BootCataloguePayloadIdentity(
            profileID: rendererUUID(777),
            profileRevision: 1,
            imageID: entry.profile!.media.imageID,
            sourceContentSHA256: entry.profile!.media.contentSHA256,
            preparedPayloadSHA256: rendererDigest("d")
        )
        #expect(throws: BootCataloguePresentationError.self) {
            _ = try BootCatalogueIPXERenderer.renderSelection(
                endpoint: endpoint,
                entry: entry,
                outcome: .loaded(identity: wrong, bootScriptPath: bootPath)
            )
        }
    }

    @Test("firmware mismatch stays visible but disabled in that branch")
    func firmwareMismatchIsVisible() throws {
        let generationID = rendererUUID(900)
        let profile = try BootCatalogueProfileReference(
            profileID: rendererUUID(80),
            revision: 1,
            media: rendererMedia(index: 80),
            mediaFamily: .windows,
            mode: .manual,
            isEnabled: true,
            isDefault: true,
            sortOrder: 0,
            timeoutSeconds: 11,
            allowedFirmware: [.legacyBIOS]
        )
        let entry = try BootCatalogueEntry(
            profile: profile,
            title: "BIOS Windows",
            cacheState: .unloaded,
            selectionCapability: rendererCapability(index: 80, generationID: generationID)
        )
        let script = try BootCatalogueIPXERenderer.renderMenu(
            endpoint: rendererEndpoint(),
            catalogue: BootCatalogueSnapshot(
                generationID: generationID,
                revision: 1,
                entries: [entry]
            )
        )
        let biosStart = try #require(script.range(of: ":menu_pcbios\n"))
        let uefiStart = try #require(script.range(of: ":menu_uefi_x64\n"))
        let unsupportedStart = try #require(script.range(of: ":menu_unsupported\n"))
        let biosBody = script[biosStart.upperBound..<uefiStart.lowerBound]
        let uefiBody = script[uefiStart.upperBound..<unsupportedStart.lowerBound]

        #expect(biosBody.contains("item \(entry.id)"))
        #expect(biosBody.contains("--default \(entry.id)"))
        #expect(uefiBody.contains("BIOS Windows  [Unavailable — Unavailable on UEFI x86-64]"))
        #expect(uefiBody.contains("--default local"))
    }
}

private func rendererProfileEntry(
    index: Int,
    generationID: UUID,
    family: OperatingSystemFamily,
    title: String,
    state: BootCatalogueCacheState,
    isDefault: Bool = false
) throws -> BootCatalogueEntry {
    let profile = try rendererProfileReference(
        index: index,
        family: family,
        isDefault: isDefault
    )
    return try BootCatalogueEntry(
        profile: profile,
        title: title,
        cacheState: state,
        selectionCapability: rendererCapability(index: index, generationID: generationID)
    )
}

private func rendererProfileReference(
    index: Int,
    family: OperatingSystemFamily,
    isDefault: Bool = false
) throws -> BootCatalogueProfileReference {
    try BootCatalogueProfileReference(
        profileID: rendererUUID(index),
        revision: 1,
        media: rendererMedia(index: index),
        mediaFamily: family,
        mode: .manual,
        isEnabled: true,
        isDefault: isDefault,
        sortOrder: index,
        timeoutSeconds: 8,
        allowedFirmware: [.legacyBIOS, .uefiX64]
    )
}

private func rendererUnattendedEntry(
    index: Int,
    generationID: UUID
) throws -> BootCatalogueEntry {
    let automation = try BootCatalogueAutomatedInstallIdentity(
        adapter: .ubuntuAutoinstall,
        recipePackManifestSHA256: rendererDigest("a"),
        configurationBundleSHA256: rendererDigest("b")
    )
    let profile = try BootCatalogueProfileReference(
        profileID: rendererUUID(index),
        revision: 1,
        media: rendererMedia(index: index),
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
        title: index == 3 ? "Ubuntu unattended" : "Unattended \(index)",
        cacheState: .preparing,
        selectionCapability: rendererCapability(index: index, generationID: generationID)
    )
}

private func rendererMedia(index: Int) throws -> BootCatalogueVerifiedMediaIdentity {
    try BootCatalogueVerifiedMediaIdentity(
        imageID: rendererUUID(index + 1_000),
        authority: .managedLibrary,
        contentSHA256: rendererDigest("1"),
        byteCount: Int64(index + 1_000_000)
    )
}

private func rendererCapability(
    index: Int,
    generationID: UUID
) throws -> BootCatalogueSelectionCapability {
    try BootCatalogueSelectionCapability(
        generationID: generationID,
        token: rendererToken(index)
    )
}

private func rendererToken(_ index: Int) -> String {
    String(format: "%064llx", UInt64(index))
}

private func rendererDigest(_ character: Character) -> String {
    String(repeating: String(character), count: 64)
}

private func rendererUUID(_ value: Int) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", value))!
}

private func rendererEndpoint() throws -> HTTPServerEndpoint {
    try HTTPServerEndpoint(address: IPv4Address("192.168.50.10"), port: 8080)
}
