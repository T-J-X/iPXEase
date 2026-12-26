import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("App-hosted folder observation authority")
struct RuntimeFolderReconciliationAdmissionTests {
    @Test("another connection cannot read or mutate the new observation lane")
    func exactHostedPeerRequired() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("IPXease-hosted-folder-peer-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let runtime = DaemonServiceRuntime(baseRoot: root)
        // This fixture bypass affects reads only; the exact app-hosted pair must
        // still be checked before the bypass or any new managed-root creation.
        await runtime.disableSensitiveReadAuthorizationForTesting()
        let own = runtime.inProcessClientIdentity
        let other = DaemonXPCClientIdentity(processIdentifier: own.processIdentifier,
            effectiveUserIdentifier: own.effectiveUserIdentifier, connectionGeneration: UUID())
        let time = Date(timeIntervalSince1970: 1_790_760_000)
        let source = LibrarySource(name: "Source", bookmarkData: Data("grant".utf8), folderDisplayHint: "Selected folder",
            createdAt: time, updatedAt: time)
        let authority = try FolderSourceAuthority(source: source, volumeIdentifier: nil, rootDevice: 13, rootFileID: 42)
        let generation = FolderScanGeneration(authority: authority, processedThrough: nil, startedAt: time)
        await #expect(throws: ServiceError.leaseRejected) { try await runtime.hostedFolderSources(client: other) }
        await #expect(throws: ServiceError.leaseRejected) { try await runtime.hostedFolderCheckpoint(sourceID: source.id, client: other) }
        await #expect(throws: ServiceError.leaseRejected) { try await runtime.hostedFolderRunningGeneration(sourceID: source.id, client: other) }
        await #expect(throws: ServiceError.leaseRejected) {
            try await runtime.hostedFolderPage(sourceID: source.id, revision: 1, cursor: nil, query: "", limit: 256, client: other)
        }
        await #expect(throws: ServiceError.leaseRejected) { try await runtime.hostedFolderBegin(generation, oneTime: false, client: other) }
        await #expect(throws: ServiceError.leaseRejected) {
            try await runtime.hostedFolderAppend(.init(generationID: generation.id, sequence: 0, images: [], progress: .init(), isLast: true), client: other)
        }
        await #expect(throws: ServiceError.leaseRejected) { try await runtime.hostedFolderFinish(generation.id, authority: authority, at: time, client: other) }
        await #expect(throws: ServiceError.leaseRejected) { try await runtime.hostedFolderAbort(generation.id, reason: .cancelled, client: other) }
        await #expect(throws: ServiceError.leaseRejected) {
            try await runtime.hostedFolderFailure(.init(sourceID: source.id, startedAt: time, completedAt: time,
                outcome: .failed, availability: .volumeMissing), client: other)
        }
        #expect(FileManager.default.fileExists(atPath: root.path) == false)
        #expect(try await runtime.hostedFolderSources(client: own).isEmpty)
        #expect(FileManager.default.fileExists(atPath: root.path) == false)
    }
}
