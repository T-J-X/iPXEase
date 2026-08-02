import Foundation
import Testing
@testable import PXEStudioApp

@Suite("Image Library presentation")
struct ImageLibraryPresentationTests {
    @Test("search covers name, release, family, and architecture")
    func searchFields() {
        let ubuntu = image(
            id: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!,
            name: "Developer Workstation",
            release: "26.04 LTS",
            family: .ubuntu,
            architecture: "x86_64"
        )
        let windows = image(
            id: UUID(uuidString: "20000000-0000-0000-0000-000000000001")!,
            name: "Recovery Environment",
            release: "27H2",
            family: .windows,
            architecture: "arm64"
        )
        let images = [ubuntu, windows]

        #expect(results(images, search: "workstation").map(\.id) == [ubuntu.id])
        #expect(results(images, search: "26.04").map(\.id) == [ubuntu.id])
        #expect(results(images, search: "WINDOWS").map(\.id) == [windows.id])
        #expect(results(images, search: "arm64").map(\.id) == [windows.id])
        #expect(results(images, search: "   ").count == 2)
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
        importedAt: Date = Date(timeIntervalSince1970: 100)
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
            importedAt: importedAt
        )
    }
}
