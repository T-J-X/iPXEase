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
            excludePatterns: ["private*"]
        )
        try source.validateForPersistence()
        let data = try JSONEncoder().encode(LibrarySourceUpsertRequest(source: source))
        let decoded = try JSONDecoder().decode(LibrarySourceUpsertRequest.self, from: data)
        #expect(decoded.source == source)
        #expect(decoded.source.bookmarkSHA256 == LibrarySource.digest(source.bookmarkData))
    }

    @Test("source validation rejects digest substitution, recursion, and path patterns")
    func sourceValidation() {
        var source = LibrarySource(
            name: "Install media",
            bookmarkData: Data("bookmark".utf8),
            folderDisplayHint: "Install Media"
        )
        source.bookmarkSHA256 = String(repeating: "0", count: 64)
        #expect(throws: LibrarySourceContractError.self) { try source.validateForPersistence() }

        source.bookmarkSHA256 = LibrarySource.digest(source.bookmarkData)
        source.isRecursive = true
        #expect(throws: LibrarySourceContractError.self) { try source.validateForPersistence() }

        source.isRecursive = false
        source.includePatterns = ["../*.iso"]
        #expect(throws: LibrarySourceContractError.self) { try source.validateForPersistence() }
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
}
