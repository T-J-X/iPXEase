import Foundation
import Testing
@testable import PXECore

@Suite("Folder observation permission contracts")
struct FolderReconciliationLifecycleModelsTests {
    @Test("one-time grants bind saved revision/bookmark and expire")
    func oneTimeGrantBinding() throws {
        let time = Date(timeIntervalSince1970: 1_790_760_000)
        let source = LibrarySource(name: "Explicit folder", bookmarkData: Data("grant".utf8),
            folderDisplayHint: "Selected folder", createdAt: time, updatedAt: time, accessPolicy: .askEveryTime)
        let grant = FolderOneTimeAuthorization(source: source, grantedAt: time)
        try grant.requireMatches(source, now: time.addingTimeInterval(300))
        #expect(throws: LibrarySourceContractError.self) { try grant.requireMatches(source, now: time.addingTimeInterval(301)) }
        #expect(throws: LibrarySourceContractError.self) { try grant.requireMatches(source, now: time.addingTimeInterval(-1)) }
        var changed = source
        changed.revision += 1
        #expect(throws: LibrarySourceContractError.self) { try grant.requireMatches(changed, now: time) }
        changed = source
        changed.bookmarkSHA256 = String(repeating: "a", count: 64)
        #expect(throws: LibrarySourceContractError.self) { try grant.requireMatches(changed, now: time) }
        changed = source
        changed.isAccessReleased = true
        #expect(throws: LibrarySourceContractError.self) { try grant.requireMatches(changed, now: time) }
        changed = source
        changed.accessPolicy = .persistedBookmark
        #expect(throws: LibrarySourceContractError.self) { try grant.requireMatches(changed, now: time) }
    }
}
