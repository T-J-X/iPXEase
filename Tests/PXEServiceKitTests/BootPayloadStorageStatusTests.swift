import Darwin
import Foundation
import PXECore
import Security
import Testing
@testable import PXEServiceKit

@Suite("Boot-preparation storage status")
struct BootPayloadStorageStatusTests {
    @Test("status preserves committed charges, pins and pending reservations without eviction")
    func readsTheExistingLedgerWithoutChangingIt() async throws {
        let root = try storageStatusTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let budget = try BootPayloadStorageBudget(
            capacityRoot: root,
            configuredCeilingBytes: 1_024,
            minimumFreeSpaceReserveBytes: 64,
            availableCapacity: { _ in 512 }
        )
        let evictions = StorageStatusCounter()
        try budget.registerEvictor(ownerID: "cache") { _ in
            evictions.increment()
            return true
        }
        try budget.upsertCharge(BootPayloadStorageCharge(
            ownerID: "cache", chargeID: "disposable", kind: .mediaCache,
            physicalBytes: 80, lastAccessedAt: .distantPast, pinCount: 0, isEvictable: true
        ))
        try budget.upsertCharge(BootPayloadStorageCharge(
            ownerID: "publisher", chargeID: "active", kind: .activeGeneration,
            physicalBytes: 120, lastAccessedAt: .distantPast, pinCount: 1, isEvictable: false
        ))
        let reservation = try await budget.reserve(
            ownerID: "publisher", chargeID: "preparing", kind: .preparedGeneration,
            maximumPhysicalBytes: 100
        )
        defer { budget.cancel(reservation) }
        let before = try budget.snapshot()
        let instant = Date(timeIntervalSince1970: 1_800_000_000)

        let status = try BootPayloadStorageStatus.read(from: budget, now: { instant })

        #expect(status.measuredAt == instant)
        #expect(status.capacityRoot == budget.capacityRoot)
        #expect(status.budget == before)
        #expect(status.budget.committedPhysicalBytes == 200)
        #expect(status.budget.pendingMaximumPhysicalBytes == 100)
        #expect(try budget.snapshot() == before)
        #expect(evictions.value == 0)
    }

    @Test("unknown capacity and a measured zero remain distinct", arguments: [nil, Int64(0), Int64(511)])
    func optionalCapacityIsNotInvented(_ capacity: Int64?) throws {
        let root = try storageStatusTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let budget = try BootPayloadStorageBudget(
            capacityRoot: root,
            availableCapacity: { _ in capacity }
        )
        let unknownVolume = storageStatusObservation(volumeURL: nil, uuid: nil)

        let status = try BootPayloadStorageStatus.read(from: budget, volumeProbe: { _ in unknownVolume })

        #expect(status.budget.availableCapacityBytes == capacity)
        #expect(status.budget.minimumFreeSpaceReserveBytes == 10 * 1_024 * 1_024 * 1_024)
        #expect(status.volume.volumeURL == nil)
        #expect(status.volume.uuid == nil)
        #expect(status.volume.isInternal == nil)
        #expect(status.volume.isRemovable == nil)
    }

    @Test("a changed mount or directory rejects the combined snapshot", arguments: StorageStatusIdentityChange.allCases)
    func volumeIdentityChangesFailClosed(_ change: StorageStatusIdentityChange) throws {
        let root = try storageStatusTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let budget = try BootPayloadStorageBudget(capacityRoot: root, availableCapacity: { _ in 512 })
        let original = storageStatusObservation()
        let changed = change.applying(to: original)
        let probes = StorageStatusProbeSequence([original, changed])

        let error = #expect(throws: BootPayloadStorageStatusError.self) {
            try BootPayloadStorageStatus.read(from: budget, volumeProbe: probes.next)
        }

        #expect(error == .volumeChanged)
        #expect(probes.count == 2)
    }

    @Test("a disconnected volume after capacity measurement returns the actual read failure")
    func secondProbeFailureDoesNotReturnStaleTotals() throws {
        let root = try storageStatusTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let budget = try BootPayloadStorageBudget(capacityRoot: root, availableCapacity: { _ in 512 })
        let probes = StorageStatusCounter()
        let observation = storageStatusObservation()

        let error = #expect(throws: StorageStatusFixtureError.self) {
            try BootPayloadStorageStatus.read(from: budget, volumeProbe: { _ in
                probes.increment()
                if probes.value > 1 { throw StorageStatusFixtureError.disconnected }
                return observation
            })
        }

        #expect(error == .disconnected)
        #expect(probes.value == 2)
    }

    @Test("capacity-provider failure is surfaced without a fabricated snapshot")
    func capacityReadFailureIsPreserved() throws {
        let root = try storageStatusTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let budget = try BootPayloadStorageBudget(capacityRoot: root, availableCapacity: { _ in
            throw StorageStatusFixtureError.capacityReadFailed
        })

        let error = #expect(throws: StorageStatusFixtureError.self) {
            try BootPayloadStorageStatus.read(from: budget)
        }

        #expect(error == .capacityReadFailed)
    }

    @Test("a missing or symlink-replaced root fails before consulting capacity", arguments: [false, true])
    func missingOrSubstitutedRootIsNotMeasured(_ useSymlink: Bool) throws {
        let parent = try storageStatusTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: parent) }
        let root = parent.appendingPathComponent("Library", isDirectory: true)
        if useSymlink {
            let target = parent.appendingPathComponent("Replacement", isDirectory: true)
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(at: root, withDestinationURL: target)
        }
        let capacityReads = StorageStatusCounter()
        let budget = try BootPayloadStorageBudget(capacityRoot: root, availableCapacity: { _ in
            capacityReads.increment()
            return 512
        })

        let error = #expect(throws: BootPayloadStorageStatusError.self) {
            try BootPayloadStorageStatus.read(from: budget)
        }

        #expect(error == .storageUnavailable)
        #expect(capacityReads.value == 0)
    }

    @Test("a cancelled read does not query the volume or capacity provider")
    func cancellationDoesNotBeginFilesystemRead() async throws {
        let root = try storageStatusTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let capacityReads = StorageStatusCounter()
        let volumeReads = StorageStatusCounter()
        let budget = try BootPayloadStorageBudget(capacityRoot: root, availableCapacity: { _ in
            capacityReads.increment()
            return 512
        })
        let reader = Task {
            // Cancellation wakes this sleep, leaving the task cancelled before
            // the synchronous read starts. No continuation is retained.
            try? await Task.sleep(for: .seconds(60))
            #expect(throws: CancellationError.self) {
                try BootPayloadStorageStatus.read(from: budget, volumeProbe: { _ in
                    volumeReads.increment()
                    return storageStatusObservation()
                })
            }
        }
        reader.cancel()
        await reader.value

        #expect(capacityReads.value == 0)
        #expect(volumeReads.value == 0)
    }

    @Test("the default probe reports the actual budget volume rather than a source-media label")
    func defaultProbeUsesRealRootMetadata() throws {
        let root = try storageStatusTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let expected = try root.resourceValues(forKeys: [
            .volumeURLKey, .volumeNameKey, .volumeUUIDStringKey,
            .volumeIsInternalKey, .volumeIsRemovableKey,
        ])
        let budget = try BootPayloadStorageBudget(capacityRoot: root, availableCapacity: { _ in 512 })

        let status = try BootPayloadStorageStatus.read(from: budget)

        #expect(status.volume.volumeURL == expected.volume?.standardizedFileURL)
        #expect(status.volume.name == expected.volumeName)
        #expect(status.volume.uuid == expected.volumeUUIDString)
        #expect(status.volume.isInternal == expected.volumeIsInternal)
        #expect(status.volume.isRemovable == expected.volumeIsRemovable)
    }

    @Test("an initialized runtime reads storage without starting or changing durable state")
    func initializedRuntimeReadIsInert() async throws {
        let fixture = try await StorageStatusRuntimeFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtime = fixture.makeRuntime()
        _ = try await runtime.bootPayloadStorageStatus(client: fixture.owner)
        let beforeSnapshot = try await storageStatusServiceSnapshot(runtime, client: fixture.owner)
        let beforeCatalog = try await CatalogStore(catalogURL: fixture.catalogURL).load()
        let beforeAudit = try await fixture.policyStore.auditLog()
        let beforeFiles = try storageStatusFileContents(fixture.baseRoot)
        let sourceBytes = try Data(contentsOf: fixture.userSource)

        let status = try await runtime.bootPayloadStorageStatus(client: fixture.owner)
        let afterFiles = try storageStatusFileContents(fixture.baseRoot)
        let afterSnapshot = try await storageStatusServiceSnapshot(runtime, client: fixture.owner)
        let afterCatalog = try await CatalogStore(catalogURL: fixture.catalogURL).load()
        let afterAudit = try await fixture.policyStore.auditLog()

        #expect(status.capacityRoot == fixture.baseRoot.appendingPathComponent("Library", isDirectory: true).standardizedFileURL)
        #expect(status.budget.minimumFreeSpaceReserveBytes == BootPayloadStorageBudget.defaultMinimumFreeSpaceReserveBytes)
        #expect(beforeFiles == afterFiles)
        #expect(beforeCatalog == afterCatalog)
        #expect(beforeAudit == afterAudit)
        #expect(beforeSnapshot.revision == afterSnapshot.revision)
        #expect(afterSnapshot.state == .stopped)
        #expect(afterSnapshot.configuration == nil)
        #expect(afterSnapshot.services.allSatisfy { $0.lifecycle == .stopped && $0.processIdentifier == nil && $0.bindEndpoints.isEmpty })
        #expect(fixture.identityResolver.calls == 0)
        #expect(try Data(contentsOf: fixture.userSource) == sourceBytes)
    }

    @Test("another account cannot inspect the existing library storage")
    func unauthorizedRuntimeReadIsDenied() async throws {
        let fixture = try await StorageStatusRuntimeFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtime = fixture.makeRuntime()
        // Authorization reads open the existing SQLite policy using its normal
        // WAL configuration. Complete that fixture setup before comparing
        // bytes; the runtime library itself remains uninitialized here.
        let beforeOwner = try await fixture.policy.owner()
        let beforeAudit = try await fixture.policyStore.auditLog()
        let beforeFiles = try storageStatusFileContents(fixture.baseRoot)
        let sourceBytes = try Data(contentsOf: fixture.userSource)
        let other = DaemonXPCClientIdentity(processIdentifier: 8_902, effectiveUserIdentifier: 502)

        let error = await #expect(throws: ServiceError.self) {
            try await runtime.bootPayloadStorageStatus(client: other)
        }
        let afterFiles = try storageStatusFileContents(fixture.baseRoot)
        let afterOwner = try await fixture.policy.owner()
        let afterAudit = try await fixture.policyStore.auditLog()

        #expect(error == .managementOwnerMismatch)
        #expect(afterOwner == beforeOwner)
        #expect(afterAudit == beforeAudit)
        // Preserve every file comparison and name a changed path if this
        // regression fails; avoid hiding the actual dictionary behind `try`.
        for path in Set(beforeFiles.keys).union(afterFiles.keys).sorted() {
            let unchanged = beforeFiles[path] == afterFiles[path]
            #expect(unchanged, "Rejected storage read changed \(path).")
        }
        #expect(try Data(contentsOf: fixture.userSource) == sourceBytes)
        #expect(fixture.identityResolver.calls == 0)
    }

    @Test("a storage read does not create a missing managed library")
    func runtimeReadDoesNotCreateLibrary() async throws {
        let fixture = try await StorageStatusRuntimeFixture.make(createLibrary: false)
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtime = fixture.makeRuntime()
        let libraryRoot = fixture.baseRoot.appendingPathComponent("Library", isDirectory: true)

        let error = await #expect(throws: BootPayloadStorageStatusError.self) {
            try await runtime.bootPayloadStorageStatus(client: fixture.owner)
        }

        #expect(error == .libraryUnavailable)
        #expect(!FileManager.default.fileExists(atPath: libraryRoot.path))
        #expect(fixture.identityResolver.calls == 0)
    }

    @Test("the read remains available while the catalog mutation lane is held")
    func runtimeReadDoesNotJoinMutationQueue() async throws {
        let fixture = try await StorageStatusRuntimeFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let runtime = fixture.makeRuntime()
        _ = try await runtime.bootPayloadStorageStatus(client: fixture.owner)
        try await runtime.beginHeldMutationForTesting()
        let completion = StorageStatusReadCompletion()
        let reader = Task {
            do {
                let status = try await runtime.bootPayloadStorageStatus(client: fixture.owner)
                await completion.finish(.success(status))
            } catch {
                await completion.finish(.failure(error))
            }
        }
        // Bound the assertion and release the held lane before any assertion,
        // cancellation or await of the reader, including a regression failure.
        for _ in 0..<200 {
            if await completion.isFinished { break }
            try? await Task.sleep(for: .milliseconds(10))
        }
        let finishedWhileHeld = await completion.isFinished
        await runtime.endHeldMutationForTesting()
        if !finishedWhileHeld { reader.cancel() }
        await reader.value

        #expect(finishedWhileHeld)
        let result = try #require(await completion.result)
        let status = try result.get()
        #expect(status.capacityRoot == fixture.baseRoot.appendingPathComponent("Library", isDirectory: true).standardizedFileURL)
        #expect(fixture.identityResolver.calls == 0)
    }
}

private enum StorageStatusFixtureError: Error, Equatable {
    case disconnected
    case capacityReadFailed
    case unexpectedSnapshot
    case serviceStartupUnexpected
}

enum StorageStatusIdentityChange: CaseIterable, Sendable {
    case mountURL
    case uuid
    case device
    case inode
    case filesystem

    func applying(to original: BootPayloadStorageRootObservation) -> BootPayloadStorageRootObservation {
        BootPayloadStorageRootObservation(
            volume: BootPayloadStorageVolumeObservation(
                volumeURL: self == .mountURL ? URL(fileURLWithPath: "/Volumes/Replaced") : original.volume.volumeURL,
                name: original.volume.name,
                uuid: self == .uuid ? "replacement-volume" : original.volume.uuid,
                isInternal: original.volume.isInternal,
                isRemovable: original.volume.isRemovable
            ),
            directoryDevice: self == .device ? 99 : original.directoryDevice,
            directoryInode: self == .inode ? 99 : original.directoryInode,
            filesystemIdentifier: self == .filesystem ? "replacement-filesystem" : original.filesystemIdentifier
        )
    }
}

private func storageStatusObservation(
    volumeURL: URL? = URL(fileURLWithPath: "/Volumes/Managed"),
    uuid: String? = "managed-volume"
) -> BootPayloadStorageRootObservation {
    BootPayloadStorageRootObservation(
        volume: BootPayloadStorageVolumeObservation(
            volumeURL: volumeURL, name: nil, uuid: uuid, isInternal: nil, isRemovable: nil
        ),
        directoryDevice: 1,
        directoryInode: 2,
        filesystemIdentifier: "managed-filesystem"
    )
}

private final class StorageStatusCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func increment() { lock.withLock { count += 1 } }
}

private final class StorageStatusProbeSequence: @unchecked Sendable {
    private let lock = NSLock()
    private let values: [BootPayloadStorageRootObservation]
    private var index = 0
    init(_ values: [BootPayloadStorageRootObservation]) { self.values = values }
    var count: Int { lock.withLock { index } }
    func next(_ root: URL) throws -> BootPayloadStorageRootObservation {
        lock.withLock {
            let value = values[min(index, values.count - 1)]
            index += 1
            return value
        }
    }
}

private actor StorageStatusReadCompletion {
    private(set) var result: Result<BootPayloadStorageStatus, any Error>?
    var isFinished: Bool { result != nil }
    func finish(_ result: Result<BootPayloadStorageStatus, any Error>) { self.result = result }
}

private final class StorageStatusUnavailableIdentityResolver: ServiceIdentityResolving, @unchecked Sendable {
    private let count = StorageStatusCounter()
    var calls: Int { count.value }
    func resolve() throws -> ServiceIdentity {
        count.increment()
        throw StorageStatusFixtureError.serviceStartupUnexpected
    }
}

private let storageStatusOwnerProof = Data(repeating: 0x98, count: MemoryLayout<AuthorizationExternalForm>.size)

private struct StorageStatusAuthorizationVerifier: ManagementAuthorizationVerifying {
    func verifyInitialOwnerProof(_ proof: Data, callerUserIdentifier: UInt32) throws -> String {
        guard proof == storageStatusOwnerProof, callerUserIdentifier == 501 else {
            throw ServiceError.managementOwnerMismatch
        }
        return "storage-status-fixture-owner"
    }
}

private struct StorageStatusAccountResolver: LocalAccountIdentityResolving {
    func accountIdentifier(for userIdentifier: UInt32) throws -> UUID {
        switch userIdentifier {
        case 501: UUID(uuidString: "35B8656D-0FD1-4B49-8ECD-A8AB9B7F9920")!
        case 502: UUID(uuidString: "09636AC2-BD40-4917-BD83-DF7F0D8E816F")!
        default: throw ServiceError.managementOwnerMismatch
        }
    }
}

private struct StorageStatusRuntimeFixture {
    let parentRoot: URL
    let baseRoot: URL
    let catalogURL: URL
    let userSource: URL
    let owner: DaemonXPCClientIdentity
    let policyStore: ManagementPolicyStore
    let policy: ManagementOwnerPolicy
    let identityResolver: StorageStatusUnavailableIdentityResolver

    static func make(createLibrary: Bool = true) async throws -> Self {
        let parentRoot = try storageStatusTemporaryRoot()
        let baseRoot = parentRoot.appendingPathComponent("Runtime", isDirectory: true)
        let libraryRoot = baseRoot.appendingPathComponent("Library", isDirectory: true)
        let catalogURL = libraryRoot.appendingPathComponent("catalog.sqlite3")
        let owner = DaemonXPCClientIdentity(processIdentifier: 8_901, effectiveUserIdentifier: 501)
        let policyStore = ManagementPolicyStore(databaseURL: baseRoot.appendingPathComponent("State/management.sqlite3"))
        let policy = ManagementOwnerPolicy(
            store: policyStore,
            verifier: StorageStatusAuthorizationVerifier(),
            accountResolver: StorageStatusAccountResolver()
        )
        _ = try await policy.claimInitialOwner(operationID: UUID(), proof: storageStatusOwnerProof, client: owner)
        if createLibrary {
            _ = try ManagedLibrary(root: libraryRoot, mounter: nil)
            try await CatalogStore(catalogURL: catalogURL).save(ImageCatalog(revision: 41))
        }
        let preferencesURL = baseRoot.appendingPathComponent("State/preferences.json")
        try Data("{\"schemaVersion\":3,\"storageFixture\":true}".utf8).write(to: preferencesURL)
        let userSource = parentRoot.appendingPathComponent("user-owned.iso")
        try Data("read-only user-owned source".utf8).write(to: userSource)
        return Self(
            parentRoot: parentRoot,
            baseRoot: baseRoot,
            catalogURL: catalogURL,
            userSource: userSource,
            owner: owner,
            policyStore: policyStore,
            policy: policy,
            identityResolver: StorageStatusUnavailableIdentityResolver()
        )
    }

    func makeRuntime() -> DaemonServiceRuntime {
        DaemonServiceRuntime(baseRoot: baseRoot, serviceIdentityResolver: identityResolver, managementPolicy: policy)
    }
}

private func storageStatusTemporaryRoot() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("PXEStorageStatus-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

private func storageStatusServiceSnapshot(
    _ runtime: DaemonServiceRuntime,
    client: DaemonXPCClientIdentity
) async throws -> PXECore.ServiceSnapshot {
    let request = DaemonXPCRequest(payload: .snapshot(.init()))
    let response = await runtime.handle(request, client: client)
    guard case .snapshot(let snapshot) = try response.successPayload(for: request) else {
        throw StorageStatusFixtureError.unexpectedSnapshot
    }
    return snapshot
}

private func storageStatusFileContents(_ root: URL) throws -> [String: Data] {
    var files: [String: Data] = [:]
    let enumerator = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey]))
    for case let url as URL in enumerator {
        if try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
            files[String(url.path.dropFirst(root.path.count + 1))] = try Data(contentsOf: url)
        }
    }
    return files
}
