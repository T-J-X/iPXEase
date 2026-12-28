import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Image Library presentation")
struct ImageLibraryPresentationTests {
    @Test("search covers presented title, source, edition, release, family, and architecture")
    func searchFields() {
        let ubuntu = image(
            id: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!,
            name: "Developer Workstation",
            release: "26.04 LTS",
            family: .ubuntu,
            architecture: "x86_64"
        )
        let editions = "Enterprise LTSC, Professional, Enterprise LTSC"
        let windows = image(
            id: UUID(uuidString: "20000000-0000-0000-0000-000000000001")!,
            name: "Recovery Environment",
            release: "27H2",
            family: .windows,
            architecture: "arm64",
            sourceFilename: "Win11_Recovery_27H2.iso",
            edition: editions,
            metadata: [
                "windows.build": "26100.1742",
                "windows.language": "en-US",
                "windows.editions": editions,
            ]
        )
        let images = [ubuntu, windows]

        #expect(results(images, search: "workstation").map(\.id) == [ubuntu.id])
        #expect(results(images, search: "26.04").map(\.id) == [ubuntu.id])
        #expect(results(images, search: "WINDOWS").map(\.id) == [windows.id])
        #expect(results(images, search: "arm64").map(\.id) == [windows.id])
        #expect(results(images, search: "Win11_Recovery").map(\.id) == [windows.id])
        #expect(results(images, search: "enterprise ltsc").map(\.id) == [windows.id])
        #expect(results(images, search: "professional").map(\.id) == [windows.id])
        #expect(windows.metadataSummary.hasPrefix("Edition details · "))
        #expect(!windows.metadataSummary.contains("Professional"))
        #expect(windows.metadataSummary.contains("arm64"))
        #expect(windows.metadataSummary.contains("26100.1742"))
        #expect(windows.edition == editions)
        #expect(windows.metadata["windows.editions"] == editions)
        var duplicatedRelease = windows
        duplicatedRelease.release = editions
        #expect(!duplicatedRelease.metadataSummary.contains("Professional"))
        #expect(duplicatedRelease.release == editions)
        #expect(results([duplicatedRelease], search: "professional").map(\.id) == [windows.id])
        #expect(results(images, search: "26100.1742").map(\.id) == [windows.id])
        #expect(results(images, search: "   ").count == 2)
    }

    @Test("Only inspected boundaries distinguish one Windows name with a comma from multiple editions")
    func windowsEditionSummary() {
        let name = "Windows 11 Pro, Education"
        var windows = image(id: UUID(), name: "Installer", family: .windows, edition: name)
        WindowsSetupEditions.record([name], in: &windows.metadata)
        #expect(windows.metadataSummary.hasPrefix(name + " · "))
        #expect(windows.metadataStateSummary == "1 observed metadata fact")

        WindowsSetupEditions.record([name, "Windows 11 Home"], in: &windows.metadata)
        windows.edition = windows.metadata["windows.editions"]
        windows.release = windows.edition ?? ""
        #expect(windows.metadataSummary == "2 editions · x86_64")
        #expect(results([windows], search: "Education").map(\.id) == [windows.id])

        windows.edition = nil
        #expect(windows.metadataSummary == "2 editions · x86_64")
        windows.metadata["windows.editionUTF8Lengths"] = "invalid"
        #expect(windows.metadataSummary == "Edition details · x86_64")
    }

    @Test("unknown ISO presentation stays useful without inventing operating-system metadata")
    func unknownISOPresentation() {
        let referenced = image(
            id: UUID(),
            name: "Unrecognised ISO",
            release: "Unknown release",
            family: .custom,
            architecture: "unknown",
            readiness: .actionRequired,
            sourceFilename: "cachyos-desktop-linux-260628.iso",
            isReferencedOnly: true
        )
        let managed = image(
            id: UUID(),
            name: "Unverified ISO",
            release: "Unknown release",
            family: .custom,
            architecture: "unknown",
            readiness: .unsupported,
            sourceFilename: "mystery.iso"
        )

        #expect(referenced.presentationTitle == "cachyos-desktop-linux-260628")
        #expect(referenced.metadataSummary == "Referenced ISO · Metadata pending preparation")
        #expect(managed.presentationTitle == "mystery")
        #expect(managed.metadataSummary == "ISO metadata unavailable")
    }

    @Test("referenced attention media exposes preparation without implying publication")
    func referencedPreparationAction() {
        let referenced = image(
            id: UUID(),
            name: "Referenced CachyOS",
            family: .custom,
            readiness: .actionRequired,
            isReferencedOnly: true
        )
        let readyReferenced = image(
            id: UUID(),
            name: "Prepared media",
            readiness: .ready,
            isReferencedOnly: true
        )
        let managed = image(
            id: UUID(),
            name: "Managed review",
            readiness: .actionRequired
        )

        #expect(StudioImagePreparationPresentation.actionTitle == "Review locations & Prepare…")
        #expect(StudioImagePreparationPresentation.detail(for: referenced)?.contains("in place") == true)
        #expect(StudioImagePreparationPresentation.detail(for: readyReferenced) == nil)
        #expect(StudioImagePreparationPresentation.detail(for: managed) == nil)
        #expect(referenced.readiness == .actionRequired)
    }

    @Test("inspected partition layout is visible without becoming a readiness claim")
    func partitionLayoutMetadata() {
        let image = image(
            id: UUID(),
            name: "CachyOS",
            family: .custom,
            readiness: .actionRequired,
            metadata: ["partition.layout": "Hybrid GPT/MBR"]
        )

        #expect(image.metadata["partition.layout"] == "Hybrid GPT/MBR")
        #expect(image.readiness == .actionRequired)
    }

    @Test("CachyOS presents its Arch base without becoming an Arch readiness claim")
    func derivativeBaseMetadata() {
        let image = image(
            id: UUID(),
            name: "CachyOS",
            family: .custom,
            readiness: .actionRequired,
            metadata: [
                "os.baseFamily": "Arch Linux",
                "os.derivative": "CachyOS",
            ]
        )

        #expect(image.metadataSummary.contains("Arch Linux base"))
        #expect(image.metadata["os.derivative"] == "CachyOS")
        #expect(image.readiness == .actionRequired)
        #expect(image.supportedFirmware.isEmpty)
    }

    @Test("observed firmware stays advisory until validated")
    func observedFirmwareDoesNotBecomeReadiness() {
        let image = image(
            id: UUID(),
            name: "Intel VMD recovery media",
            family: .windows,
            readiness: .actionRequired,
            metadata: [
                "firmware.observed": "UEFI x86-64",
                "drivers.observed": "Intel VMD/RST source pending qualification",
            ]
        )

        #expect(image.firmwareSummary == "Observed: UEFI x86-64 · Not validated")
        #expect(image.readiness == .actionRequired)
        #expect(image.supportedFirmware.isEmpty)
        #expect(image.metadata["drivers.observed"]?.contains("VMD/RST") == true)
    }

    @Test("Linux-style media exposes client-decides firmware fallback without claiming validation")
    func clientDecidesFirmwareFallback() {
        let linux = image(
            id: UUID(),
            name: "Debian installer",
            family: .debian,
            readiness: .ready
        )
        let windows = image(
            id: UUID(),
            name: "Windows installer",
            family: .windows,
            readiness: .actionRequired
        )

        #expect(linux.firmwareSummary == "Client decides · BIOS + UEFI fallback")
        #expect(linux.firmwareDetail.contains("client may choose"))
        #expect(windows.firmwareSummary == "Firmware not declared")
        #expect(windows.readiness == .actionRequired)
    }

    @Test("source and metadata presentation distinguishes read-only references and trusted release hints")
    func sourceAndReleaseMetadataPresentation() {
        let image = image(
            id: UUID(),
            name: "Custom Linux",
            family: .custom,
            metadata: [
                "artwork.url": "https://example.com/custom.png",
                "release.channel": "Stable",
                "release.channel.url": "https://example.com/releases",
                "release.latest": "2026.08",
            ],
            isReferencedOnly: true
        )

        #expect(image.sourceKindSummary == "Reference in place · read-only")
        #expect(image.metadataStateSummary == "4 observed metadata facts")
        #expect(image.artworkURL?.scheme == "https")
        #expect(image.releaseChannelURL?.host == "example.com")
        #expect(image.latestReleaseSummary == "2026.08")
    }

    @Test("artwork and release hints reject credential-bearing URLs")
    func unsafeRemoteMetadataIsIgnored() {
        let image = image(
            id: UUID(),
            name: "Custom Linux",
            family: .custom,
            metadata: [
                "artwork.url": "https://user:password@example.com/custom.png",
                "release.channel.url": "http://example.com/releases",
            ]
        )

        #expect(image.artworkURL == nil)
        #expect(image.releaseChannelURL == nil)
    }

    @Test("filters distinguish ready images from every attention state")
    func filters() {
        let ready = image(id: UUID(), name: "Ready", readiness: .ready)
        let importing = image(id: UUID(), name: "Importing", readiness: .importing)
        let unsupported = image(id: UUID(), name: "Unsupported", readiness: .unsupported)
        let actionRequired = image(id: UUID(), name: "Action", readiness: .actionRequired)
        let images = [ready, importing, unsupported, actionRequired]

        #expect(results(images, filter: .all).count == 4)
        #expect(results(images, filter: .ready).map(\.id) == [ready.id])
        #expect(Set(results(images, filter: .attention).map(\.id)) == Set([
            importing.id,
            unsupported.id,
            actionRequired.id,
        ]))
    }

    @Test("every sort is deterministic and uses identity as its final tie breaker")
    func sorts() {
        let lowID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let highID = UUID(uuidString: "ffffffff-ffff-ffff-ffff-ffffffffffff")!
        let older = image(
            id: highID,
            name: "Zulu",
            sizeBytes: 1_024,
            readiness: .ready,
            importedAt: Date(timeIntervalSince1970: 10)
        )
        let newer = image(
            id: lowID,
            name: "Alpha",
            sizeBytes: 8_192,
            readiness: .actionRequired,
            importedAt: Date(timeIntervalSince1970: 20)
        )

        #expect(results([older, newer], sort: .name).map(\.id) == [newer.id, older.id])
        #expect(results([older, newer], sort: .newest).map(\.id) == [newer.id, older.id])
        #expect(results([older, newer], sort: .size).map(\.id) == [newer.id, older.id])
        #expect(results([older, newer], sort: .readiness).map(\.id) == [newer.id, older.id])

        let tiedHigh = image(id: highID, name: "Same")
        let tiedLow = image(id: lowID, name: "Same")
        for sort in StudioImageLibrarySort.allCases {
            #expect(results([tiedHigh, tiedLow], sort: sort).map(\.id) == [lowID, highID])
        }
    }

    @Test("name sorting follows the title shown to the user")
    func nameSortUsesPresentationTitle() {
        let zulu = image(
            id: UUID(uuidString: "30000000-0000-0000-0000-000000000001")!,
            name: "Unverified ISO",
            release: "Unknown release",
            family: .custom,
            architecture: "unknown",
            sourceFilename: "zulu-rescue.iso"
        )
        let alpha = image(
            id: UUID(uuidString: "40000000-0000-0000-0000-000000000001")!,
            name: "Unverified ISO",
            release: "Unknown release",
            family: .custom,
            architecture: "unknown",
            sourceFilename: "alpha-rescue.iso"
        )

        #expect(results([zulu, alpha], sort: .name).map(\.id) == [alpha.id, zulu.id])
    }

    private func results(
        _ images: [StudioBootImage],
        search: String = "",
        filter: StudioImageLibraryFilter = .all,
        sort: StudioImageLibrarySort = .name
    ) -> [StudioBootImage] {
        StudioImageLibraryQuery.results(
            in: images,
            searchText: search,
            filter: filter,
            sort: sort
        )
    }

    private func image(
        id: UUID,
        name: String,
        release: String = "26.04",
        family: StudioImageFamily = .ubuntu,
        architecture: String = "x86_64",
        sizeBytes: Int64 = 4_096,
        readiness: StudioImageReadiness = .ready,
        importedAt: Date = Date(timeIntervalSince1970: 100),
        sourceFilename: String = "",
        edition: String? = nil,
        metadata: [String: String] = [:],
        isReferencedOnly: Bool = false
    ) -> StudioBootImage {
        StudioBootImage(
            id: id,
            name: name,
            release: release,
            family: family,
            architecture: architecture,
            sizeBytes: sizeBytes,
            readiness: readiness,
            secureBoot: false,
            checksum: String(repeating: "a", count: 64),
            importedAt: importedAt,
            sourceFilename: sourceFilename,
            edition: edition,
            metadata: metadata,
            isReferencedOnly: isReferencedOnly
        )
    }
}
