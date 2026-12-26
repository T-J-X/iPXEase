import Foundation
import PXECore
import Testing

@Suite("Folder reconciliation contracts")
struct FolderReconcilerModelsTests {
    @Test("event IDs above SQLite Int64 remain exact decimal strings")
    func unsignedCursorRoundTrip() throws {
        let cursor = FolderEventCursor(volumeHistoryID: UUID(), eventID: UInt64.max - 1)
        let bytes = try JSONEncoder().encode(cursor)
        #expect(String(decoding: bytes, as: UTF8.self).contains("\"18446744073709551614\""))
        #expect(try JSONDecoder().decode(FolderEventCursor.self, from: bytes) == cursor)
    }

    @Test("zero and SinceNow sentinel are not durable processed cursors", arguments: [UInt64(0), UInt64.max])
    func invalidCursor(_ eventID: UInt64) {
        #expect(throws: LibrarySourceContractError.self) {
            try FolderEventCursor(volumeHistoryID: UUID(), eventID: eventID).validate()
        }
    }

    @Test("noncanonical decimal event IDs fail rather than being rounded or normalized", arguments: ["01", "-1", "+1", "1.0", "18446744073709551616"])
    func malformedCursor(_ decimal: String) throws {
        let bytes = try JSONSerialization.data(withJSONObject: ["volumeHistoryID": UUID().uuidString, "eventID": decimal])
        #expect(throws: LibrarySourceContractError.self) { try JSONDecoder().decode(FolderEventCursor.self, from: bytes) }
    }

    @Test("source settings and bookmark identity fence scan authority")
    func sourceConfigurationFence() throws {
        let source = modelSource()
        let authority = try FolderSourceAuthority(source: source, volumeIdentifier: "volume", rootDevice: 7, rootFileID: 42)
        try authority.requireMatches(source)
        var changed = source
        changed.excludePatterns = ["Private*.iso"]
        #expect(throws: LibrarySourceContractError.self) { try authority.requireMatches(changed) }
        changed = source
        changed.isAccessReleased = true
        changed.availability = .permissionDenied
        #expect(throws: LibrarySourceContractError.self) { try authority.requireMatches(changed) }
        changed = source
        changed.revision += 1
        #expect(throws: LibrarySourceContractError.self) { try authority.requireMatches(changed) }
    }

    @Test("cursor continuation requires the committed revision, live root and unchanged volume history")
    func historyContinuationFence() throws {
        var source = modelSource()
        let history = UUID()
        let original = try FolderSourceAuthority(source: source, volumeIdentifier: "volume", rootDevice: 7, rootFileID: 42)
        let checkpoint = try FolderReconciliationCheckpoint(authority: original, receipt: .init(
            generationID: UUID(), sourceID: source.id, sourceRevision: 2, progress: .init(),
            processedThrough: .init(volumeHistoryID: history, eventID: 500), completedAt: .init(timeIntervalSince1970: 100)))
        source.revision = 2
        let live = try FolderSourceAuthority(source: source, volumeIdentifier: "volume", rootDevice: 7, rootFileID: 42)
        #expect(try checkpoint.canContinueEventHistory(source: source, liveAuthority: live, volumeHistoryID: history))
        #expect(try !checkpoint.canContinueEventHistory(source: source, liveAuthority: live, volumeHistoryID: UUID()))
        let replaced = try FolderSourceAuthority(source: source, volumeIdentifier: "volume", rootDevice: 7, rootFileID: 43)
        #expect(try !checkpoint.canContinueEventHistory(source: source, liveAuthority: replaced, volumeHistoryID: history))
        source.excludePatterns = ["Private*.iso"]
        let changed = try FolderSourceAuthority(source: source, volumeIdentifier: "volume", rootDevice: 7, rootFileID: 42)
        #expect(try !checkpoint.canContinueEventHistory(source: source, liveAuthority: changed, volumeHistoryID: history))
    }

    @Test("progress cannot hide observations or move backwards")
    func progressFence() throws {
        let prior = FolderScanProgress(visitedEntries: 10, skippedEntries: 8, discoveredImages: 2)
        try FolderScanProgress(visitedEntries: 14, skippedEntries: 11, discoveredImages: 3).requireAdvances(prior, pageImageCount: 1)
        #expect(throws: LibrarySourceContractError.self) {
            try FolderScanProgress(visitedEntries: 9, skippedEntries: 6, discoveredImages: 3).requireAdvances(prior, pageImageCount: 1)
        }
        #expect(throws: LibrarySourceContractError.self) {
            try FolderScanProgress(visitedEntries: 14, skippedEntries: 10, discoveredImages: 4).requireAdvances(prior, pageImageCount: 1)
        }
        #expect(throws: LibrarySourceContractError.self) {
            try FolderScanProgress(visitedEntries: 2, skippedEntries: 2, discoveredImages: 1).validate()
        }
    }

    @Test("inspection and source identity are validated before staging")
    func pageBindingFence() throws {
        let source = modelSource()
        let authority = try FolderSourceAuthority(source: source, volumeIdentifier: nil, rootDevice: 7, rootFileID: 42)
        var image = DiscoveredLibraryImage(id: UUID(), sourceID: source.id, relativePath: "test.iso", filename: "test.iso",
            byteCount: 1, modificationDate: .init(timeIntervalSince1970: 100), discoveredAt: .init(timeIntervalSince1970: 101))
        image.discoveryInspection = .inspected(family: .linux, sourceRevision: 99,
            observationFingerprintSHA256: image.observationFingerprintSHA256)
        let invalid = FolderScanPage(generationID: UUID(), sequence: 0, images: [image],
            progress: .init(visitedEntries: 1, discoveredImages: 1), isLast: true)
        #expect(throws: LibrarySourceContractError.self) { try invalid.validatedBytes(authority: authority) }
    }
}

private func modelSource() -> LibrarySource {
    .init(name: "Media", bookmarkData: Data("read-only-grant".utf8), folderDisplayHint: "Selected folder")
}
