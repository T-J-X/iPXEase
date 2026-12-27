import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Hosted Windows reinspection admission")
struct DaemonWindowsReinspectionTests {
    @Test("another connection or process cannot enter the app-hosted recheck", arguments: [false, true])
    func rejectsOtherHostedIdentity(changeProcess: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let hosted = fixture.runtime.inProcessClientIdentity
        let other = DaemonXPCClientIdentity(
            processIdentifier: changeProcess ? hosted.processIdentifier + 1 : hosted.processIdentifier,
            effectiveUserIdentifier: hosted.effectiveUserIdentifier,
            connectionGeneration: changeProcess ? hosted.connectionGeneration : UUID()
        )
        await #expect(throws: ServiceError.leaseRejected) {
            try await fixture.runtime.reinspectManagedWindowsImage(
                imageID: UUID(), expectedCatalogRevision: 1, client: other
            )
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.root.path).isEmpty)
    }

    @Test("maintenance blocks direct writes but allows a scan to abort its unfinished generation")
    func maintenanceReservesHostedWork() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let runtime = fixture.runtime
        let client = runtime.inProcessClientIdentity
        _ = try await fixture.policy.claimInitialOwner(operationID: UUID(), proof: Fixture.proof, client: client)

        let source = LibrarySource(name: "Test", bookmarkData: Data("inert".utf8), folderDisplayHint: "Test")
        _ = try await runtime.executeInProcess(DaemonXPCRequest(payload: .upsertLibrarySource(.init(source: source))))
        let sources = try await runtime.hostedFolderSources(client: client)
        let stored = try #require(sources.first { $0.id == source.id })
        let authority = try FolderSourceAuthority(source: stored, volumeIdentifier: nil, rootDevice: 13, rootFileID: 42)
        let generation = FolderScanGeneration(authority: authority, processedThrough: nil, startedAt: Date())
        _ = try await runtime.hostedFolderBegin(generation, oneTime: false, client: client)

        // A missing candidate fails locally, before any file transfer or worker call.
        // Its admission must be released before the subsequent maintenance Stop.
        let missing = UUID()
        let digest = String(repeating: "0", count: 64)
        await #expect(throws: WindowsServicingError.invalidSelection) {
            try await runtime.discardWindowsServicingCandidate(id: missing, expectedSHA256: digest, client: client)
        }
        let stop = DaemonXPCRequest(payload: .stop(.init(
            reason: "helperMaintenance", gracePeriod: 1, holdForMaintenance: true
        )))
        _ = try await runtime.executeInProcess(stop)

        let busy = ServiceError.busy(retryAfterMilliseconds: 250)
        await #expect(throws: busy) {
            try await runtime.reinspectManagedWindowsImage(imageID: UUID(), expectedCatalogRevision: 1, client: client)
        }
        await #expect(throws: busy) {
            try await runtime.hostedFolderAppend(.init(
                generationID: generation.id, sequence: 0, images: [], progress: .init(), isLast: true
            ), client: client)
        }
        let other = DaemonXPCClientIdentity(processIdentifier: client.processIdentifier,
            effectiveUserIdentifier: client.effectiveUserIdentifier, connectionGeneration: UUID())
        await #expect(throws: ServiceError.leaseRejected) {
            try await runtime.hostedFolderAbort(generation.id, reason: .cancelled, client: other)
        }
        let pending = try await runtime.hostedFolderRunningGeneration(sourceID: stored.id, client: client)
        #expect(pending?.id == generation.id)
        #expect(pending?.nextPageSequence == 0)
        try await runtime.hostedFolderAbort(generation.id, reason: .cancelled, client: client)
        #expect(try await runtime.hostedFolderRunningGeneration(sourceID: stored.id, client: client) == nil)
        await #expect(throws: busy) {
            try await runtime.discardWindowsServicingCandidate(id: missing, expectedSHA256: digest, client: client)
        }
    }

    @Test("an owner transfer rejects a recheck already waiting for mutation admission")
    func revalidatesQueuedOwner() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let client = fixture.runtime.inProcessClientIdentity
        _ = try await fixture.policy.claimInitialOwner(operationID: UUID(), proof: Fixture.proof, client: client)
        try await fixture.runtime.beginHeldMutationForTesting()
        let recheck = Task {
            try await fixture.runtime.reinspectManagedWindowsImage(
                imageID: UUID(), expectedCatalogRevision: 1, client: client
            )
        }
        do {
            try await waitForMutationWaiter(fixture.runtime)
            _ = try await fixture.policy.claimInitialOwner(
                operationID: UUID(), proof: Fixture.proof,
                client: DaemonXPCClientIdentity(
                    processIdentifier: client.processIdentifier + 1,
                    effectiveUserIdentifier: client.effectiveUserIdentifier + 1
                )
            )
            await fixture.runtime.endHeldMutationForTesting()
            await #expect(throws: ServiceError.managementOwnerMismatch) { try await recheck.value }
            #expect(!FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("Library").path))
        } catch {
            recheck.cancel()
            await fixture.runtime.endHeldMutationForTesting()
            _ = try? await recheck.value
            throw error
        }
    }

    @Test("cancelling a queued recheck cannot create a library or inspect media")
    func cancelledQueueDoesNotInspect() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try await fixture.runtime.beginHeldMutationForTesting()
        let recheck = Task {
            try await fixture.runtime.reinspectManagedWindowsImage(
                imageID: UUID(), expectedCatalogRevision: 1,
                client: fixture.runtime.inProcessClientIdentity
            )
        }
        do {
            try await waitForMutationWaiter(fixture.runtime)
            recheck.cancel()
            await fixture.runtime.endHeldMutationForTesting()
            await #expect(throws: CancellationError.self) { try await recheck.value }
            #expect(!FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("Library").path))
        } catch {
            recheck.cancel()
            await fixture.runtime.endHeldMutationForTesting()
            _ = try? await recheck.value
            throw error
        }
    }

    @Test("an owned hardware capture blocks media mutation even before any client appears")
    func rejectsActiveCapture() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let libraryRoot = fixture.root.appendingPathComponent("Library", isDirectory: true)
        try FileManager.default.createDirectory(at: libraryRoot, withIntermediateDirectories: true)
        let runner = UnusedRunner()
        try await fixture.runtime.configureAutomaticWindowsNeighborForTesting(
            scope: nil,
            binding: IPv4InterfaceBinding(
                interfaceName: "en7", address: "192.0.2.80", network: "192.0.2.0",
                netmask: "255.255.255.0", prefixLength: 24
            ),
            deploymentRun: DeploymentRunIdentity(
                serviceInstanceID: UUID(), publicationGenerationID: UUID(), catalogRevision: 1
            ),
            runner: runner
        )
        await #expect(throws: ServiceError.busy(retryAfterMilliseconds: 500)) {
            try await fixture.runtime.reinspectManagedWindowsImage(
                imageID: UUID(), expectedCatalogRevision: 1,
                client: fixture.runtime.inProcessClientIdentity
            )
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: libraryRoot.path).isEmpty)
        #expect(await runner.callCount == 0)
    }

    private func waitForMutationWaiter(_ runtime: DaemonServiceRuntime) async throws {
        let deadline = ContinuousClock().now.advanced(by: .seconds(2))
        while await runtime.mutationWaiterCountForTesting() == 0 {
            guard ContinuousClock().now < deadline else { throw Timeout() }
            try await Task.sleep(for: .milliseconds(1))
        }
        #expect(await runtime.mutationWaiterCountForTesting() == 1)
    }

    private struct Timeout: Error {}

    private struct Fixture: Sendable {
        static let proof = Data([0x45])
        let root: URL
        let policy: ManagementOwnerPolicy
        let runtime: DaemonServiceRuntime

        init() throws {
            root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
                .appendingPathComponent("IPXeaseReinspectionAdmission-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            policy = ManagementOwnerPolicy(
                store: ManagementPolicyStore(databaseURL: root.appendingPathComponent("State/management.sqlite3")),
                verifier: FixtureVerifier(), accountResolver: FixtureAccounts()
            )
            runtime = DaemonServiceRuntime(baseRoot: root, managementPolicy: policy)
        }

        func remove() { try? FileManager.default.removeItem(at: root) }
    }

    private struct FixtureVerifier: ManagementAuthorizationVerifying {
        func verifyInitialOwnerProof(_ proof: Data, callerUserIdentifier: UInt32) throws -> String {
            guard proof == Fixture.proof else { throw ServiceError.managementOwnerMismatch }
            return "inert-reinspection-owner-proof"
        }
    }

    private struct FixtureAccounts: LocalAccountIdentityResolving {
        func accountIdentifier(for userIdentifier: UInt32) throws -> UUID {
            switch userIdentifier {
            case geteuid(): UUID(uuidString: "654D5F82-C988-4145-A9F6-A7825B777DA7")!
            case geteuid() + 1: UUID(uuidString: "6C8D6E13-DA69-49F0-8CCE-9C97B360D88A")!
            default: throw ServiceError.managementOwnerMismatch
            }
        }
    }

    private actor UnusedRunner: CommandRunning {
        private(set) var callCount = 0
        func run(executable: URL, arguments: [String], timeout: Duration) async throws -> CommandResult {
            callCount += 1
            throw ServiceError.invalidConfiguration("An admission test must never invoke a command.")
        }
    }
}
