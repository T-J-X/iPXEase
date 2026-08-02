import CryptoKit
import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Source-observation runtime", .serialized)
struct SourceObservationRuntimeTests {
    @Test("generic routing rejects reconciliation without a file descriptor")
    func genericRouteRejectsMissingDescriptorWithoutMutation() async throws {
        let fixture = try await SourceObservationRuntimeFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtime = try await fixture.authorizedRuntime()
        let request = fixture.daemonRequest()

        let response = await runtime.handle(request, client: fixture.owner)

        #expect(response.failure?.code == "invalidRequest")
        #expect(response.failure?.message.contains("dedicated read-only file-handle") == true)
        let state = try await fixture.catalogState()
        #expect(state.source.revision == fixture.reconciliation.expectedSourceRevision)
        #expect(state.observation.identity == nil)
    }

    @Test("dedicated descriptor route verifies and commits an unmatched observation")
    func dedicatedRouteCommitsVerifiedIdentity() async throws {
        let fixture = try await SourceObservationRuntimeFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtime = try await fixture.authorizedRuntime()
        let request = fixture.daemonRequest(
            commandID: UUID(uuidString: "9A352881-1744-4010-908B-B6C2A254D29D")!
        )
        let descriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        defer { try? descriptor.close() }

        let response = await runtime.reconcileLibrarySourceObservation(
            request,
            readOnlyFileHandle: descriptor,
            client: fixture.owner
        )
        let result = try sourceObservationRuntimeResult(response, for: request)

        #expect(result.commandID == request.commandID)
        #expect(result.sourceID == fixture.source.id)
        #expect(result.observationID == fixture.observation.id)
        #expect(result.sourceRevision == fixture.reconciliation.expectedSourceRevision + 1)
        #expect(result.disposition == .verifiedUnmatched)
        #expect(result.canonicalImageID == nil)
        #expect(result.imageLocationID == nil)
        #expect(result.verifiedByteCount == Int64(fixture.observedBytes.count))
        #expect(result.contentSHA256 == sourceObservationRuntimeSHA256(fixture.observedBytes))

        let state = try await fixture.catalogState()
        #expect(state.source.revision == result.sourceRevision)
        #expect(state.observation.identity == result.identity)
    }

    @Test("an expired queued reconciliation cannot commit hidden identity state")
    func deadlineExpiryBeforeCommitLeavesCatalogUnchanged() async throws {
        let fixture = try await SourceObservationRuntimeFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtime = try await fixture.authorizedRuntime()
        let issuedAt = Date()
        let request = fixture.daemonRequest(
            issuedAt: issuedAt,
            deadline: issuedAt.addingTimeInterval(2)
        )
        let descriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        defer { try? descriptor.close() }

        try await runtime.beginHeldMutationForTesting()
        let operation = Task {
            await runtime.reconcileLibrarySourceObservation(
                request,
                readOnlyFileHandle: descriptor,
                client: fixture.owner
            )
        }
        guard try await sourceObservationRuntimeWaitForQueuedMutation(runtime) else {
            await runtime.endHeldMutationForTesting()
            _ = await operation.value
            Issue.record("Reconciliation did not reach the held mutation lane")
            return
        }
        while Date() <= request.deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        await runtime.endHeldMutationForTesting()

        let response = await operation.value
        #expect(response.failure?.code == "deadlineExceeded")
        let state = try await fixture.catalogState()
        #expect(state.source.revision == fixture.reconciliation.expectedSourceRevision)
        #expect(state.observation.identity == nil)
    }

    @Test("a scan changing the observation after hashing prevents reconciliation commit")
    func fingerprintChangeAfterHashingLeavesNoHiddenCommit() async throws {
        let fixture = try await SourceObservationRuntimeFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtime = try await fixture.authorizedRuntime()
        let request = fixture.daemonRequest()
        let descriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        defer { try? descriptor.close() }

        try await runtime.beginHeldMutationForTesting()
        let operation = Task {
            await runtime.reconcileLibrarySourceObservation(
                request,
                readOnlyFileHandle: descriptor,
                client: fixture.owner
            )
        }
        guard try await sourceObservationRuntimeWaitForQueuedMutation(runtime) else {
            await runtime.endHeldMutationForTesting()
            _ = await operation.value
            Issue.record("Reconciliation did not reach the held mutation lane")
            return
        }

        var changedObservation = fixture.observation
        changedObservation.byteCount += 1
        changedObservation.modificationDate = changedObservation.modificationDate.addingTimeInterval(1)
        let changedAt = Date()
        try await CatalogStore(catalogURL: fixture.catalogURL).commitLibrarySourceScan(.init(
            sourceID: fixture.source.id,
            expectedSourceRevision: fixture.reconciliation.expectedSourceRevision,
            startedAt: changedAt,
            completedAt: changedAt,
            outcome: .completed,
            availability: .available,
            images: [changedObservation],
            visitedEntryCount: 1
        ))
        await runtime.endHeldMutationForTesting()

        let response = await operation.value
        #expect(response.failure?.code == "invalidRequest")
        #expect(response.failure?.message.contains("changed while its bytes were being verified") == true)
        let state = try await fixture.catalogState()
        #expect(state.source.revision == fixture.reconciliation.expectedSourceRevision + 1)
        #expect(state.observation.observationFingerprintSHA256 == changedObservation.observationFingerprintSHA256)
        #expect(state.observation.identity == nil)
    }

    @Test("in-place mutation after hashing is rejected before catalog commit")
    func inPlaceMutationAfterHashingLeavesNoHiddenCommit() async throws {
        let fixture = try await SourceObservationRuntimeFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtime = try await fixture.authorizedRuntime()
        let request = fixture.daemonRequest()
        let descriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        defer { try? descriptor.close() }

        try await runtime.beginHeldMutationForTesting()
        let operation = Task {
            await runtime.reconcileLibrarySourceObservation(
                request,
                readOnlyFileHandle: descriptor,
                client: fixture.owner
            )
        }
        guard try await sourceObservationRuntimeWaitForQueuedMutation(runtime) else {
            await runtime.endHeldMutationForTesting()
            _ = await operation.value
            Issue.record("Reconciliation did not reach the held mutation lane")
            return
        }

        let mutationDescriptor = open(fixture.observedISO.path, O_WRONLY | O_CLOEXEC)
        #expect(mutationDescriptor >= 0)
        var changedByte = fixture.observedBytes[0] ^ 0xFF
        let writeCount = withUnsafeBytes(of: &changedByte) { bytes in
            pwrite(mutationDescriptor, bytes.baseAddress, 1, 0)
        }
        #expect(writeCount == 1)
        #expect(fsync(mutationDescriptor) == 0)
        if mutationDescriptor >= 0 { close(mutationDescriptor) }
        await runtime.endHeldMutationForTesting()

        let response = await operation.value
        #expect(response.failure?.code == "importFailed")
        let state = try await fixture.catalogState()
        #expect(state.source.revision == fixture.reconciliation.expectedSourceRevision)
        #expect(state.observation.identity == nil)
    }

    @Test("atomic path replacement after hashing is rejected before catalog commit")
    func atomicReplacementAfterHashingLeavesNoHiddenCommit() async throws {
        let fixture = try await SourceObservationRuntimeFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtime = try await fixture.authorizedRuntime()
        let request = fixture.daemonRequest()
        let descriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        defer { try? descriptor.close() }

        try await runtime.beginHeldMutationForTesting()
        let operation = Task {
            await runtime.reconcileLibrarySourceObservation(
                request,
                readOnlyFileHandle: descriptor,
                client: fixture.owner
            )
        }
        guard try await sourceObservationRuntimeWaitForQueuedMutation(runtime) else {
            await runtime.endHeldMutationForTesting()
            _ = await operation.value
            Issue.record("Reconciliation did not reach the held mutation lane")
            return
        }

        let replacement = fixture.observedISO
            .deletingLastPathComponent()
            .appendingPathComponent("replacement.iso")
        try fixture.observedBytes.write(to: replacement)
        #expect(rename(replacement.path, fixture.observedISO.path) == 0)
        await runtime.endHeldMutationForTesting()

        let response = await operation.value
        #expect(response.failure?.code == "importFailed")
        let state = try await fixture.catalogState()
        #expect(state.source.revision == fixture.reconciliation.expectedSourceRevision)
        #expect(state.observation.identity == nil)
    }

    @Test("duplicate command replay returns the cached result without reading another descriptor")
    func duplicateCommandReplayDoesNotReverifyOrMutate() async throws {
        let fixture = try await SourceObservationRuntimeFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtime = try await fixture.authorizedRuntime()
        let request = fixture.daemonRequest(
            commandID: UUID(uuidString: "1114BA40-823D-43D8-ACF4-59A8A625D326")!
        )
        let descriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        let first = await runtime.reconcileLibrarySourceObservation(
            request,
            readOnlyFileHandle: descriptor,
            client: fixture.owner
        )
        try descriptor.close()
        let firstResult = try sourceObservationRuntimeResult(first, for: request)

        let decoyURL = fixture.parentRoot.appendingPathComponent("descriptor-decoy.iso")
        try Data("not the selected source observation".utf8).write(to: decoyURL)
        let decoyDescriptor = try FileHandle(forReadingFrom: decoyURL)
        defer { try? decoyDescriptor.close() }
        let replay = await runtime.reconcileLibrarySourceObservation(
            request,
            readOnlyFileHandle: decoyDescriptor,
            client: fixture.owner
        )

        #expect(replay == first)
        #expect(try sourceObservationRuntimeResult(replay, for: request) == firstResult)
        let state = try await fixture.catalogState()
        #expect(state.source.revision == firstResult.sourceRevision)
        #expect(state.observation.identity == firstResult.identity)
    }

    @Test("durable replay survives runtime restart and mutable source deletion")
    func durableReplaySurvivesRestartAndSourceDeletion() async throws {
        let fixture = try await SourceObservationRuntimeFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtimeA = try await fixture.authorizedRuntime()
        let request = fixture.daemonRequest(
            commandID: UUID(uuidString: "4411B28C-77DA-4714-8BA5-E0AABAB4C8B2")!
        )
        let descriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        let first = await runtimeA.reconcileLibrarySourceObservation(
            request,
            readOnlyFileHandle: descriptor,
            client: fixture.owner
        )
        try descriptor.close()
        let firstResult = try sourceObservationRuntimeResult(first, for: request)

        let removed = try await CatalogStore(catalogURL: fixture.catalogURL).removeLibrarySource(
            id: fixture.source.id,
            expectedRevision: firstResult.sourceRevision
        )
        #expect(removed)

        let decoyURL = fixture.parentRoot.appendingPathComponent("restart-decoy.iso")
        try Data("receipt replay must not read this descriptor".utf8).write(to: decoyURL)
        let decoyDescriptor = try FileHandle(forReadingFrom: decoyURL)
        defer { try? decoyDescriptor.close() }
        let runtimeB = DaemonServiceRuntime(
            baseRoot: fixture.baseRoot,
            managementPolicy: fixture.policy
        )
        let replay = await runtimeB.reconcileLibrarySourceObservation(
            request,
            readOnlyFileHandle: decoyDescriptor,
            client: fixture.owner
        )

        #expect(try sourceObservationRuntimeResult(replay, for: request) == firstResult)
        #expect(replay.completedAt == first.completedAt)
        #expect(try await CatalogStore(catalogURL: fixture.catalogURL).listLibrarySources().isEmpty)
        #expect(try await CatalogStore(catalogURL: fixture.catalogURL)
            .listDiscoveredLibraryImages(sourceID: fixture.source.id).isEmpty)
    }

    @Test("durable receipts reject command collisions and stale new commands")
    func durableReceiptRejectsCollisionAndDifferentCommand() async throws {
        let fixture = try await SourceObservationRuntimeFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtimeA = try await fixture.authorizedRuntime()
        let commandID = UUID(uuidString: "07CEEBFA-4BCC-4597-A3D8-808FE9A5BD94")!
        let request = fixture.daemonRequest(commandID: commandID)
        let descriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        _ = await runtimeA.reconcileLibrarySourceObservation(
            request,
            readOnlyFileHandle: descriptor,
            client: fixture.owner
        )
        try descriptor.close()

        var collidingPayload = fixture.reconciliation
        collidingPayload.bookmarkData = Data("different-bookmark-authority".utf8)
        collidingPayload.bookmarkSHA256 = OpaqueBookmarkGrant.digest(collidingPayload.bookmarkData)
        let collisionRequest = DaemonXPCRequest(
            commandID: commandID,
            payload: .reconcileLibrarySourceObservation(collidingPayload)
        )
        let decoyDescriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        defer { try? decoyDescriptor.close() }
        let runtimeB = DaemonServiceRuntime(
            baseRoot: fixture.baseRoot,
            managementPolicy: fixture.policy
        )
        let collision = await runtimeB.reconcileLibrarySourceObservation(
            collisionRequest,
            readOnlyFileHandle: decoyDescriptor,
            client: fixture.owner
        )
        #expect(collision.failure?.code == "duplicateCommand")

        let differentCommand = fixture.daemonRequest(commandID: UUID())
        let runtimeC = DaemonServiceRuntime(
            baseRoot: fixture.baseRoot,
            managementPolicy: fixture.policy
        )
        let stale = await runtimeC.reconcileLibrarySourceObservation(
            differentCommand,
            readOnlyFileHandle: decoyDescriptor,
            client: fixture.owner
        )
        #expect(stale.failure?.code == "invalidRequest")
        let state = try await fixture.catalogState()
        #expect(state.source.revision == fixture.reconciliation.expectedSourceRevision + 1)
    }
}

private struct SourceObservationRuntimeFixture {
    let parentRoot: URL
    let baseRoot: URL
    let catalogURL: URL
    let observedISO: URL
    let observedBytes: Data
    let source: LibrarySource
    let observation: DiscoveredLibraryImage
    let reconciliation: LibrarySourceObservationReconciliationRequest
    let policy: ManagementOwnerPolicy
    let owner: DaemonXPCClientIdentity

    static func make() async throws -> Self {
        let parentRoot = FileManager.default.temporaryDirectory.appendingPathComponent(
            "PXESourceObservationRuntimeTests-\(UUID().uuidString)",
            isDirectory: true
        )
        let baseRoot = parentRoot.appendingPathComponent("Runtime", isDirectory: true)
        let libraryRoot = baseRoot.appendingPathComponent("Library", isDirectory: true)
        _ = try ManagedLibrary(root: libraryRoot, mounter: nil)

        let sourceRoot = parentRoot.appendingPathComponent("User ISOs", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceRoot, withIntermediateDirectories: true)
        let observedISO = sourceRoot.appendingPathComponent("observed.iso")
        let observedBytes = Data((0..<65_793).map { UInt8(truncatingIfNeeded: $0 &* 29) })
        try observedBytes.write(to: observedISO)
        let sourceBookmark = try sourceObservationRuntimeBookmark(for: sourceRoot)
        let source = LibrarySource(
            id: UUID(uuidString: "7B329A89-E73A-4AFD-BEED-C3B4E443BDF7")!,
            name: "Runtime observed ISOs",
            bookmarkData: sourceBookmark,
            folderDisplayHint: sourceRoot.lastPathComponent,
            availability: .available
        )
        let observation = try sourceObservationRuntimeObservation(
            id: UUID(uuidString: "40F339F8-5E31-4818-B1A9-7796C6949D97")!,
            sourceID: source.id,
            fileURL: observedISO
        )
        let catalogURL = libraryRoot.appendingPathComponent("catalog.sqlite3")
        let store = CatalogStore(catalogURL: catalogURL)
        try await store.upsertLibrarySource(source)
        let scanAt = Date()
        try await store.commitLibrarySourceScan(.init(
            sourceID: source.id,
            expectedSourceRevision: source.revision,
            startedAt: scanAt,
            completedAt: scanAt,
            outcome: .completed,
            availability: .available,
            images: [observation],
            visitedEntryCount: 1
        ))
        let persistedSource = try #require(
            try await store.listLibrarySources().first { $0.id == source.id }
        )
        let persistedObservation = try #require(
            try await store.listDiscoveredLibraryImages(sourceID: source.id).first { $0.id == observation.id }
        )
        let reconciliation = LibrarySourceObservationReconciliationRequest(
            sourceID: source.id,
            observationID: observation.id,
            expectedSourceRevision: persistedSource.revision,
            bookmarkData: try sourceObservationRuntimeBookmark(for: observedISO)
        )
        let policy = ManagementOwnerPolicy(
            store: ManagementPolicyStore(
                databaseURL: baseRoot.appendingPathComponent("State/management.sqlite3")
            ),
            verifier: SourceObservationRuntimeAuthorizationVerifier(),
            accountResolver: SourceObservationRuntimeAccountResolver()
        )
        return Self(
            parentRoot: parentRoot,
            baseRoot: baseRoot,
            catalogURL: catalogURL,
            observedISO: observedISO,
            observedBytes: observedBytes,
            source: persistedSource,
            observation: persistedObservation,
            reconciliation: reconciliation,
            policy: policy,
            owner: DaemonXPCClientIdentity(
                processIdentifier: 9_301,
                effectiveUserIdentifier: 501
            )
        )
    }

    func authorizedRuntime() async throws -> DaemonServiceRuntime {
        _ = try await policy.claimInitialOwner(
            operationID: UUID(),
            proof: sourceObservationRuntimeAuthorizationProof,
            client: owner
        )
        return DaemonServiceRuntime(baseRoot: baseRoot, managementPolicy: policy)
    }

    func daemonRequest(
        commandID: UUID = UUID(),
        issuedAt: Date = Date(),
        deadline: Date? = nil
    ) -> DaemonXPCRequest {
        DaemonXPCRequest(
            commandID: commandID,
            issuedAt: issuedAt,
            deadline: deadline,
            payload: .reconcileLibrarySourceObservation(reconciliation)
        )
    }

    func catalogState() async throws -> (source: LibrarySource, observation: DiscoveredLibraryImage) {
        let store = CatalogStore(catalogURL: catalogURL)
        let currentSource = try #require(
            try await store.listLibrarySources().first { $0.id == source.id }
        )
        let currentObservation = try #require(
            try await store.listDiscoveredLibraryImages(sourceID: source.id).first { $0.id == observation.id }
        )
        return (currentSource, currentObservation)
    }
}

private let sourceObservationRuntimeAuthorizationProof = Data(repeating: 0xB4, count: 32)

private struct SourceObservationRuntimeAuthorizationVerifier: ManagementAuthorizationVerifying {
    func verifyInitialOwnerProof(_ proof: Data, callerUserIdentifier: UInt32) throws -> String {
        guard proof == sourceObservationRuntimeAuthorizationProof, callerUserIdentifier == 501 else {
            throw ServiceError.invalidConfiguration("Synthetic source-observation authorization rejected.")
        }
        return "test-source-observation-runtime"
    }
}

private struct SourceObservationRuntimeAccountResolver: LocalAccountIdentityResolving {
    func accountIdentifier(for userIdentifier: UInt32) throws -> UUID {
        guard userIdentifier == 501 else { throw ServiceError.managementOwnerMismatch }
        return UUID(uuidString: "FB263C22-6BE3-4C00-8A22-14DAE0772726")!
    }
}

private func sourceObservationRuntimeResult(
    _ response: DaemonXPCResponse,
    for request: DaemonXPCRequest
) throws -> LibrarySourceObservationReconciliationResult {
    guard case .librarySourceObservationReconciled(let result) = try response.successPayload(for: request) else {
        throw SourceObservationRuntimeTestError.unexpectedResponse
    }
    return result
}

private func sourceObservationRuntimeWaitForQueuedMutation(
    _ runtime: DaemonServiceRuntime
) async throws -> Bool {
    for _ in 0..<400 {
        if await runtime.mutationWaiterCountForTesting() == 1 { return true }
        try await Task.sleep(for: .milliseconds(5))
    }
    return false
}

private func sourceObservationRuntimeBookmark(for url: URL) throws -> Data {
    try url.bookmarkData(
        options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
        includingResourceValuesForKeys: nil,
        relativeTo: nil
    )
}

private func sourceObservationRuntimeObservation(
    id: UUID,
    sourceID: UUID,
    fileURL: URL
) throws -> DiscoveredLibraryImage {
    let values = try fileURL.resourceValues(forKeys: [
        .fileSizeKey,
        .contentModificationDateKey,
        .fileResourceIdentifierKey,
        .volumeIdentifierKey,
    ])
    return DiscoveredLibraryImage(
        id: id,
        sourceID: sourceID,
        relativePath: fileURL.lastPathComponent,
        filename: fileURL.lastPathComponent,
        byteCount: Int64(try #require(values.fileSize)),
        modificationDate: try #require(values.contentModificationDate),
        fileResourceIdentifier: sourceObservationRuntimeArchive(values.fileResourceIdentifier),
        volumeIdentifier: sourceObservationRuntimeArchive(values.volumeIdentifier),
        discoveredAt: Date()
    )
}

private func sourceObservationRuntimeArchive(
    _ identifier: (any NSCopying & NSSecureCoding & NSObjectProtocol)?
) -> Data? {
    guard let identifier else { return nil }
    return try? NSKeyedArchiver.archivedData(
        withRootObject: identifier,
        requiringSecureCoding: true
    )
}

private func sourceObservationRuntimeSHA256(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

private enum SourceObservationRuntimeTestError: Error {
    case unexpectedResponse
}
