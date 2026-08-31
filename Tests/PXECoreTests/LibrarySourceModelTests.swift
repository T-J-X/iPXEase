import Foundation
import Testing
@testable import PXECore

@Suite("Library source contracts")
struct LibrarySourceModelTests {
    @Test("opaque source and scan contracts round-trip without authority paths")
    func sourceContractRoundTrip() throws {
        let source = LibrarySource(
            name: "Install media",
            bookmarkData: Data("bookmark".utf8),
            folderDisplayHint: "Install Media",
            includePatterns: ["*.iso", "linux-??.ISO"],
            excludePatterns: ["private*"],
            sortOrder: 4
        )
        try source.validateForPersistence()
        let data = try JSONEncoder().encode(LibrarySourceUpsertRequest(source: source))
        let decoded = try JSONDecoder().decode(LibrarySourceUpsertRequest.self, from: data)
        #expect(decoded.source == source)
        #expect(decoded.source.bookmarkSHA256 == LibrarySource.digest(source.bookmarkData))
    }

    @Test("source ordering is optional for old payloads and rejects negative positions")
    func sourceOrderingCompatibility() throws {
        var source = LibrarySource(
            name: "Install media",
            bookmarkData: Data("bookmark".utf8),
            folderDisplayHint: "Install Media",
            sortOrder: 2
        )
        let encoded = try JSONEncoder().encode(source)
        var legacyObject = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        legacyObject.removeValue(forKey: "sortOrder")
        let legacyData = try JSONSerialization.data(withJSONObject: legacyObject)
        let decoded = try JSONDecoder().decode(LibrarySource.self, from: legacyData)
        #expect(decoded.sortOrder == nil)

        source.sortOrder = -1
        #expect(throws: LibrarySourceContractError.self) {
            try source.validateForPersistence()
        }
    }

    @Test("source validation accepts bounded recursion and rejects digest substitution and unsafe patterns")
    func sourceValidation() throws {
        var source = LibrarySource(
            name: "Install media",
            bookmarkData: Data("bookmark".utf8),
            folderDisplayHint: "Install Media"
        )
        source.bookmarkSHA256 = String(repeating: "0", count: 64)
        #expect(throws: LibrarySourceContractError.self) { try source.validateForPersistence() }

        source.bookmarkSHA256 = LibrarySource.digest(source.bookmarkData)
        source.isRecursive = true
        try source.validateForPersistence()

        source.isRecursive = false
        source.includePatterns = ["../*.iso"]
        #expect(throws: LibrarySourceContractError.self) { try source.validateForPersistence() }
    }

    @Test("source access policy defaults safely and released sources cannot claim availability")
    func sourceAccessPolicyDefaultsAndReleaseTruth() throws {
        let source = LibrarySource(
            name: "Fixture",
            bookmarkData: Data("opaque-bookmark".utf8),
            folderDisplayHint: "/Volumes/Fixture"
        )
        #expect(source.accessPolicy == .persistedBookmark)
        #expect(!source.isAccessReleased)
        let encoded = try JSONEncoder().encode(source)
        var decoded = try JSONDecoder().decode(LibrarySource.self, from: encoded)
        #expect(decoded == source)

        decoded.accessPolicy = .askEveryTime
        decoded.isAccessReleased = true
        decoded.availability = .permissionDenied
        try decoded.validateForPersistence()
        decoded.availability = .available
        #expect(throws: LibrarySourceContractError.self) {
            try decoded.validateForPersistence()
        }
    }

    @Test("nested discovery paths and bulk per-target results are bounded and exact")
    func recursivePathAndBulkContracts() throws {
        let sourceID = UUID()
        let discovered = DiscoveredLibraryImage(
            id: UUID(),
            sourceID: sourceID,
            relativePath: "Linux/Ubuntu/desktop.iso",
            filename: "desktop.iso",
            byteCount: 42,
            modificationDate: Date()
        )
        try discovered.validateForPersistence()

        var unsafe = discovered
        unsafe.relativePath = "Linux/../desktop.iso"
        #expect(throws: LibrarySourceContractError.self) { try unsafe.validateForPersistence() }

        let first = UUID()
        let second = UUID()
        let request = ImageMetadataBulkRequest(
            imageIDs: [first, second],
            categoryMode: .add,
            categoryIDs: [UUID()],
            tagMode: .replace,
            tagIDs: []
        )
        try request.validate()
        let result = ImageMetadataBulkResult(
            commandID: UUID(),
            catalogRevision: 9,
            outcomes: [
                .init(imageID: first, status: .succeeded, categoryCount: 1),
                .init(imageID: second, status: .failed, message: "Image unavailable"),
            ]
        )
        try result.validate(for: request)

        var reordered = result
        reordered.outcomes.reverse()
        #expect(throws: LibrarySourceContractError.self) { try reordered.validate(for: request) }
    }

    @Test("scan results reject duplicate relative metadata and failed-result payloads")
    func scanResultValidation() {
        let sourceID = UUID()
        let image = DiscoveredLibraryImage(
            id: UUID(),
            sourceID: sourceID,
            relativePath: "linux.iso",
            filename: "linux.iso",
            byteCount: 1,
            modificationDate: Date()
        )
        let duplicate = DiscoveredLibraryImage(
            id: UUID(),
            sourceID: sourceID,
            relativePath: "LINUX.ISO",
            filename: "LINUX.ISO",
            byteCount: 1,
            modificationDate: Date()
        )
        let started = Date()
        let duplicateResult = LibrarySourceScanResult(
            sourceID: sourceID,
            startedAt: started,
            completedAt: started,
            outcome: .completed,
            availability: .available,
            images: [image, duplicate]
        )
        #expect(throws: LibrarySourceContractError.self) { try duplicateResult.validateForPersistence() }

        let failedWithImage = LibrarySourceScanResult(
            sourceID: sourceID,
            startedAt: started,
            completedAt: started,
            outcome: .failed,
            availability: .failed,
            images: [image]
        )
        #expect(throws: LibrarySourceContractError.self) { try failedWithImage.validateForPersistence() }
    }

    @Test("legacy observations decode unavailable and inspected evidence binds the committed scan revision")
    func discoveryInspectionCompatibilityAndBinding() throws {
        let sourceID = UUID()
        var image = DiscoveredLibraryImage(
            id: UUID(),
            sourceID: sourceID,
            relativePath: "media.iso",
            filename: "media.iso",
            byteCount: 4_096,
            modificationDate: Date(timeIntervalSince1970: 1_900_000_000)
        )
        let encoded = try JSONEncoder().encode(image)
        var legacyObject = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        legacyObject.removeValue(forKey: "discoveryInspection")
        let legacyData = try JSONSerialization.data(withJSONObject: legacyObject)
        let legacy = try JSONDecoder().decode(DiscoveredLibraryImage.self, from: legacyData)
        #expect(legacy.discoveryInspection == .unavailable)

        image.discoveryInspection = .inspected(
            family: .linux,
            sourceRevision: 2,
            observationFingerprintSHA256: image.observationFingerprintSHA256
        )
        try image.validateForPersistence()
        let scan = LibrarySourceScanResult(
            sourceID: sourceID,
            expectedSourceRevision: 1,
            startedAt: Date(timeIntervalSince1970: 1_900_000_001),
            completedAt: Date(timeIntervalSince1970: 1_900_000_002),
            outcome: .completed,
            availability: .available,
            images: [image]
        )
        try scan.validateForPersistence()

        var staleRevision = image
        staleRevision.discoveryInspection = .inspected(
            family: .linux,
            sourceRevision: 1,
            observationFingerprintSHA256: staleRevision.observationFingerprintSHA256
        )
        var staleScan = scan
        staleScan.images = [staleRevision]
        #expect(throws: LibrarySourceContractError.self) {
            try staleScan.validateForPersistence()
        }

        var changed = image
        changed.byteCount += 1
        #expect(throws: LibrarySourceContractError.self) {
            try changed.validateForPersistence()
        }
    }

    @Test("legacy ISO evidence defaults exact Windows path facts to false")
    func legacyISOEvidenceDefaultsWindowsFacts() throws {
        let evidence = ISOEvidenceBundle(
            filename: "fixture.iso",
            volumeLabel: "FIXTURE",
            iso9660: true,
            elTorito: .init(bios: true, uefi: false),
            efiFiles: [],
            interestingFiles: [:],
            observedStrings: [],
            kernelCandidates: ["CASPER/VMLINUZ"],
            initrdCandidates: ["CASPER/INITRD"]
        )
        let encoded = try JSONEncoder().encode(evidence)
        var legacyObject = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        legacyObject.removeValue(forKey: "windowsMedia")
        let legacyData = try JSONSerialization.data(withJSONObject: legacyObject)
        let decoded = try JSONDecoder().decode(ISOEvidenceBundle.self, from: legacyData)
        #expect(decoded.windowsMedia == .none)
        #expect(decoded.kernelCandidates == evidence.kernelCandidates)
        #expect(decoded.initrdCandidates == evidence.initrdCandidates)
    }
}
