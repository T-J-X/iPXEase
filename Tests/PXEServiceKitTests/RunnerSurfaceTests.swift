import Foundation
import Testing
@testable import PXEServiceKit
import PXECore

@Suite("Runner surface", .serialized)
struct RunnerSurfaceTests {
    private let client = DaemonXPCClientIdentity(
        processIdentifier: 9_001,
        effectiveUserIdentifier: 501
    )
    private let clientAccount = DaemonUserAccount(
        userName: "operator",
        groupName: "staff"
    )

    private var clientContext: RunnerClientContext {
        RunnerClientContext(
            userIdentifier: client.effectiveUserIdentifier,
            primaryGroupIdentifier: 20,
            account: clientAccount,
            homeDirectory: URL(fileURLWithPath: "/Users/operator", isDirectory: true)
        )
    }

    private func startRequest(_ payload: DaemonStartPayload) -> DaemonXPCRequest {
        DaemonXPCRequest(payload: .start(payload))
    }

    private func proxyDHCPOnlyStart(
        account: DaemonUserAccount? = DaemonUserAccount(
            userName: "operator",
            groupName: "staff"
        )
    ) -> DaemonStartPayload {
        DaemonStartPayload(
            interfaceName: "en0",
            address: "192.0.2.2",
            proxyModeOnly: true,
            qualificationCapture: nil,
            proxyDHCPHostedByRunner: false,
            hostsProxyDHCPForUserAccount: account
        )
    }

    @Test("the runner accepts exactly its data-plane kinds")
    func runnerAcceptsDataPlaneKinds() {
        let supported: Set<DaemonXPCRequestKind> = [
            .start, .stop, .heartbeat, .snapshot,
            .launchTestClient, .stopTestClient, .testClientStatus,
            .migrateDataRoot,
            .installMiniTFTPPayload, .clearMiniTFTPPayload,
            .prepareWindowsSMBSession, .completeWindowsSMBSession,
            .revokeWindowsSMBSession,
        ]
        #expect(RunnerSurface.supportedKinds == supported)
        #expect(Set(DaemonXPCRequestKind.allCases.filter(RunnerSurface.supports)) == supported)
    }

    @Test("every control-plane kind is rejected with the runner-only response")
    func controlPlaneKindsAreRejected() {
        for kind in DaemonXPCRequestKind.allCases where !RunnerSurface.supports(kind) {
            let request = DaemonXPCRequest(
                commandID: UUID(),
                correlationID: UUID(),
                issuedAt: Date(),
                deadline: Date().addingTimeInterval(60),
                payload: .snapshot(PXECore.SnapshotRequest())
            )
            let response = RunnerSurface.runnerOnlyResponse(for: request)
            guard case .failure(let error) = response.result else {
                Issue.record("expected a failure for \(kind)")
                continue
            }
            #expect(error.code == "runnerOnly")
        }
    }

    @Test("only embedded and exact runner-only XPC launch forms are accepted")
    func xpcLaunchArgumentsFailClosed() {
        #expect(RunnerSurface.acceptsXPCLaunch(arguments: []))
        #expect(RunnerSurface.acceptsXPCLaunch(arguments: ["--runner-only"]))

        let rejected = [
            ["--runner-only", "--runner-only"],
            ["--runner-only", "extra"],
            ["extra", "--runner-only"],
            ["--runner"],
            [""],
        ]
        for arguments in rejected {
            #expect(!RunnerSurface.acceptsXPCLaunch(arguments: arguments))
        }
    }

    @Test("the privileged runner admits no read-only file-handle route")
    func readOnlyFileHandleRoutesAreRejected() {
        #expect(RunnerSurface.supportedReadOnlyFileHandleKinds.isEmpty)
        for kind in DaemonXPCRequestKind.allCases {
            #expect(!RunnerSurface.supportsReadOnlyFileHandleRoute(kind))
        }
    }

    @Test("start admission accepts only the exact authenticated client-bound proxy-DHCP shape")
    func startAdmissionAcceptsExactClientBoundShape() {
        #expect(RunnerSurface.admits(
            startRequest(proxyDHCPOnlyStart()),
            client: client,
            resolvedClientContext: clientContext
        ))
    }

    @Test("start admission rejects missing root and foreign drop accounts")
    func startAdmissionRejectsUntrustedAccounts() {
        #expect(!RunnerSurface.admits(
            startRequest(proxyDHCPOnlyStart(account: nil)),
            client: client,
            resolvedClientContext: clientContext
        ))
        let foreignRootAccountAdmitted = RunnerSurface.admits(
            startRequest(proxyDHCPOnlyStart(account: .init(
                userName: "root",
                groupName: "wheel"
            ))),
            client: client,
            resolvedClientContext: clientContext
        )
        #expect(!foreignRootAccountAdmitted)
        #expect(!RunnerSurface.admits(
            startRequest(proxyDHCPOnlyStart(account: .init(
                userName: "another-user",
                groupName: "staff"
            ))),
            client: client,
            resolvedClientContext: clientContext
        ))
        let rootClientAdmitted = RunnerSurface.admits(
            startRequest(proxyDHCPOnlyStart(account: .init(
                userName: "root",
                groupName: "wheel"
            ))),
            client: .init(processIdentifier: 9_002, effectiveUserIdentifier: 0),
            resolvedClientContext: .init(
                userIdentifier: 0,
                primaryGroupIdentifier: 0,
                account: .init(userName: "root", groupName: "wheel"),
                homeDirectory: URL(fileURLWithPath: "/var/root", isDirectory: true)
            )
        )
        #expect(!rootClientAdmitted)
        #expect(!RunnerSurface.admits(
            startRequest(proxyDHCPOnlyStart()),
            client: client,
            resolvedClientContext: nil
        ))
    }

    @Test("start admission rejects capture full-DHCP and delegated-proxy variants")
    func startAdmissionRejectsExpandedStartShapes() {
        var qualification = proxyDHCPOnlyStart()
        qualification.qualificationCapture = DaemonQualificationCapturePayload(
            imageID: UUID(),
            firmware: .uefiX64
        )
        var fullDHCP = proxyDHCPOnlyStart()
        fullDHCP.proxyModeOnly = false
        var delegatedProxy = proxyDHCPOnlyStart()
        delegatedProxy.proxyDHCPHostedByRunner = true

        for payload in [qualification, fullDHCP, delegatedProxy] {
            #expect(!RunnerSurface.admits(
                startRequest(payload),
                client: client,
                resolvedClientContext: clientContext
            ))
        }
    }

    @Test("migration admission is bound to the authenticated uid and canonical data root")
    func migrationAdmissionIsClientBound() {
        let exact = DaemonXPCRequest(payload: .migrateDataRoot(.init(
            targetRoot: clientContext.dataRoot,
            targetUserIdentifier: client.effectiveUserIdentifier
        )))
        #expect(RunnerSurface.admits(
            exact,
            client: client,
            resolvedClientContext: clientContext
        ))

        let foreignUID = DaemonXPCRequest(payload: .migrateDataRoot(.init(
            targetRoot: clientContext.dataRoot,
            targetUserIdentifier: 502
        )))
        let foreignRoot = DaemonXPCRequest(payload: .migrateDataRoot(.init(
            targetRoot: URL(fileURLWithPath: "/Users/other/Library/Application Support/PXEase"),
            targetUserIdentifier: client.effectiveUserIdentifier
        )))
        for request in [foreignUID, foreignRoot] {
            #expect(!RunnerSurface.admits(
                request,
                client: client,
                resolvedClientContext: clientContext
            ))
        }
    }

    @Test("mini-TFTP admission is bound to the authenticated client's canonical payload root")
    func miniTFTPAdmissionIsClientBound() throws {
        let entry = try MiniTFTPPayloadManifest.Entry(
            relativePath: "undionly.kpxe",
            sha256: String(repeating: "a", count: 64),
            byteCount: 1
        )
        let exact = DaemonXPCRequest(payload: .installMiniTFTPPayload(.init(
            manifest: .init(entries: [entry]),
            payloadRoot: clientContext.miniTFTPPayloadRoot
        )))
        let foreign = DaemonXPCRequest(payload: .installMiniTFTPPayload(.init(
            manifest: .init(entries: [entry]),
            payloadRoot: URL(fileURLWithPath: "/tmp/untrusted-tftp", isDirectory: true)
        )))
        #expect(RunnerSurface.admits(
            exact,
            client: client,
            resolvedClientContext: clientContext
        ))
        #expect(!RunnerSurface.admits(
            foreign,
            client: client,
            resolvedClientContext: clientContext
        ))
    }

    @Test("concurrent account resolution cannot cross-contaminate distinct UIDs")
    func concurrentAccountResolutionIsReentrant() async throws {
        let identity = try ServiceIdentity.currentUser()
        let validUID = UInt32(identity.userID)
        let invalidUID = UInt32.max
        let observations = await withTaskGroup(
            of: (UInt32, RunnerClientContext?).self,
            returning: [(UInt32, RunnerClientContext?)].self
        ) { group in
            for index in 0..<128 {
                let uid = index.isMultiple(of: 2) ? validUID : invalidUID
                group.addTask {
                    (uid, RunnerSurface.resolveClientContext(userIdentifier: uid))
                }
            }
            var values: [(UInt32, RunnerClientContext?)] = []
            for await value in group { values.append(value) }
            return values
        }
        #expect(observations.count == 128)
        for (uid, context) in observations {
            if uid == validUID {
                #expect(context?.userIdentifier == validUID)
                #expect(context?.account.userName == identity.userName)
                #expect(context?.account.groupName == identity.groupName)
            } else {
                #expect(context == nil)
            }
        }
    }

    @Test("disabled Test Boot status and stop never accept a caller evidence path")
    func disabledTestClientPathsAreRejected() {
        let stopped = DaemonXPCRequest(payload: .stopTestClient(.init()))
        let status = DaemonXPCRequest(payload: .testClientStatus(.init()))
        #expect(RunnerSurface.admits(
            stopped,
            client: client,
            resolvedClientContext: nil
        ))
        #expect(RunnerSurface.admits(
            status,
            client: client,
            resolvedClientContext: nil
        ))

        let arbitraryStop = DaemonXPCRequest(payload: .stopTestClient(.init(
            evidenceRoot: "/etc"
        )))
        let arbitraryStatus = DaemonXPCRequest(payload: .testClientStatus(.init(
            evidenceRoot: "/var/root"
        )))
        #expect(!RunnerSurface.admits(
            arbitraryStop,
            client: client,
            resolvedClientContext: nil
        ))
        #expect(!RunnerSurface.admits(
            arbitraryStatus,
            client: client,
            resolvedClientContext: nil
        ))
    }
}

private actor MigrationCopyGate {
    private var observedFirstChunk = false
    private var firstChunkWaiter: CheckedContinuation<Void, Never>?
    private var releaseWaiter: CheckedContinuation<Void, Never>?

    func waitForFirstChunk() async {
        if observedFirstChunk { return }
        await withCheckedContinuation { continuation in
            firstChunkWaiter = continuation
        }
    }

    func pauseAfterFirstChunk() async {
        guard !observedFirstChunk else { return }
        observedFirstChunk = true
        firstChunkWaiter?.resume()
        firstChunkWaiter = nil
        await withCheckedContinuation { continuation in
            releaseWaiter = continuation
        }
    }

    func release() {
        releaseWaiter?.resume()
        releaseWaiter = nil
    }
}

@Suite("Data-root migration", .serialized)
struct DataRootMigrationTests {
    private struct DestinationFixture {
        let home: URL
        let context: RunnerClientContext

        var target: URL { context.dataRoot }
        var client: DaemonXPCClientIdentity {
            .init(
                processIdentifier: ProcessInfo.processInfo.processIdentifier,
                effectiveUserIdentifier: context.userIdentifier
            )
        }
    }

    private func makeRoot(_ name: String) throws -> URL {
        // Foundation canonicalizes /private/var back to macOS's public /var
        // symlink spelling. These no-follow tests therefore use a unique
        // client-owned cache root beneath the real /Users tree.
        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches", isDirectory: true)
            .appendingPathComponent("pxe-migration-\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func makeDestination(_ name: String) throws -> DestinationFixture {
        let home = try makeRoot("\(name)-home")
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent(
                "Library/Application Support",
                isDirectory: true
            ),
            withIntermediateDirectories: true
        )
        let identity = try ServiceIdentity.currentUser()
        return DestinationFixture(
            home: home,
            context: RunnerClientContext(
                userIdentifier: UInt32(identity.userID),
                primaryGroupIdentifier: UInt32(identity.groupID),
                account: .init(
                    userName: identity.userName,
                    groupName: identity.groupName
                ),
                homeDirectory: home
            )
        )
    }

    private func migrate(
        runtime: DaemonServiceRuntime,
        destination: DestinationFixture,
        targetRoot: URL? = nil,
        targetUserIdentifier: UInt32? = nil
    ) async throws -> PXECore.DataRootMigrationResult {
        try await runtime.migrateDataRoot(
            DaemonDataRootMigrationPayload(
                targetRoot: targetRoot ?? destination.target,
                targetUserIdentifier: targetUserIdentifier
                    ?? destination.context.userIdentifier
            ),
            client: destination.client,
            resolvedClientContext: destination.context
        )
    }

    private func seedLegacyCatalog(at root: URL) throws {
        let catalogURL = root.appendingPathComponent("catalog.sqlite3")
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("State", isDirectory: true),
            withIntermediateDirectories: true
        )
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        process.arguments = [catalogURL.path, "CREATE TABLE images(id TEXT PRIMARY KEY, name TEXT); INSERT INTO images VALUES('1','seed');"]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        // A SQLite WAL peer uses a hyphen separator, not a dot.
        let walPeer = catalogURL.path + "-wal"
        try Data("wal-peer".utf8).write(to: URL(fileURLWithPath: walPeer))
    }

    @Test("migration copies the catalog and writes the marker once")
    func migrationCopiesCatalogAndWritesMarker() async throws {
        let source = try makeRoot("source")
        try seedLegacyCatalog(at: source)
        try FileManager.default.createDirectory(
            at: source.appendingPathComponent("State", isDirectory: true),
            withIntermediateDirectories: true
        )
        let managementURL = source.appendingPathComponent("State/management.sqlite3")
        try Data("management-peer".utf8).write(to: managementURL)
        let destination = try makeDestination("success")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }
        let runtime = DaemonServiceRuntime(baseRoot: source)

        let result = try await migrate(runtime: runtime, destination: destination)
        #expect(result.copiedFiles.contains("Library/catalog.sqlite3"))
        #expect(result.copiedFiles.contains("Library/catalog.sqlite3-wal"))
        // Relative paths are preserved: the State file lands in State/.
        #expect(result.copiedFiles.contains("State/management.sqlite3"))
        #expect(!result.sourceSHA256.isEmpty)

        let catalogExists = FileManager.default.fileExists(
            atPath: destination.target.appendingPathComponent("Library/catalog.sqlite3").path
        )
        #expect(catalogExists)
        let walExists = FileManager.default.fileExists(
            atPath: destination.target.appendingPathComponent("Library/catalog.sqlite3-wal").path
        )
        #expect(walExists)
        let managementExists = FileManager.default.fileExists(
            atPath: destination.target.appendingPathComponent("State/management.sqlite3").path
        )
        #expect(managementExists)
        let markerExists = FileManager.default.fileExists(
            atPath: destination.target.appendingPathComponent("State/data-root-migration.json").path
        )
        #expect(markerExists)

        // One-shot: the second migration refuses.
        await #expect(throws: ServiceError.self) {
            try await migrate(runtime: runtime, destination: destination)
        }
    }

    @Test("migration refuses an empty legacy root")
    func migrationRefusesEmptyRoot() async throws {
        let source = try makeRoot("empty-source")
        let destination = try makeDestination("empty")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }
        let runtime = DaemonServiceRuntime(baseRoot: source)
        await #expect(throws: ServiceError.self) {
            try await migrate(runtime: runtime, destination: destination)
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
    }

    @Test("mid-copy cancellation rolls back the exclusive destination")
    func migrationCancellationRollsBack() async throws {
        let source = try makeRoot("cancel-source")
        try seedLegacyCatalog(at: source)
        let destination = try makeDestination("cancel")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }
        let runtime = DaemonServiceRuntime(baseRoot: source)
        let gate = MigrationCopyGate()
        let task = Task {
            try await runtime.migrateDataRoot(
                DaemonDataRootMigrationPayload(
                    targetRoot: destination.target,
                    targetUserIdentifier: destination.context.userIdentifier
                ),
                client: destination.client,
                resolvedClientContext: destination.context,
                copyChunkHook: { _ in
                    await gate.pauseAfterFirstChunk()
                }
            )
        }

        await gate.waitForFirstChunk()
        task.cancel()
        await gate.release()
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
    }

    @Test("mid-copy source ancestor replacement cannot redirect the transaction")
    func migrationSourceAncestorReplacementDoesNotRedirect() async throws {
        let source = try makeRoot("source-swap")
        let retainedSource = source.deletingLastPathComponent().appendingPathComponent(
            "pxe-migration-retained-\(UUID().uuidString)",
            isDirectory: true
        )
        let replacement = try makeRoot("source-swap-replacement")
        let destination = try makeDestination("source-swap")
        let originalData = Data(repeating: 0x41, count: (1 << 20) * 3)
        let replacementData = Data(repeating: 0x42, count: originalData.count)
        try originalData.write(to: source.appendingPathComponent("catalog.sqlite3"))
        try replacementData.write(
            to: replacement.appendingPathComponent("catalog.sqlite3")
        )
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: retainedSource)
            try? FileManager.default.removeItem(at: replacement)
            try? FileManager.default.removeItem(at: destination.home)
        }

        let runtime = DaemonServiceRuntime(baseRoot: source)
        let gate = MigrationCopyGate()
        let task = Task {
            try await runtime.migrateDataRoot(
                DaemonDataRootMigrationPayload(
                    targetRoot: destination.target,
                    targetUserIdentifier: destination.context.userIdentifier
                ),
                client: destination.client,
                resolvedClientContext: destination.context,
                copyChunkHook: { _ in
                    await gate.pauseAfterFirstChunk()
                }
            )
        }

        await gate.waitForFirstChunk()
        try FileManager.default.moveItem(at: source, to: retainedSource)
        try FileManager.default.createSymbolicLink(
            at: source,
            withDestinationURL: replacement
        )
        await gate.release()

        let result = try await task.value
        #expect(result.copiedFiles == ["Library/catalog.sqlite3"])
        let copied = try Data(contentsOf: destination.target.appendingPathComponent(
            "Library/catalog.sqlite3"
        ))
        #expect(copied == originalData)
        #expect(copied != replacementData)
    }

    @Test("same-size source mutation aborts and rolls back the transaction")
    func migrationSourceMutationRollsBack() async throws {
        let source = try makeRoot("source-mutation")
        let destination = try makeDestination("source-mutation")
        let catalog = source.appendingPathComponent("catalog.sqlite3")
        let originalData = Data(repeating: 0x31, count: (1 << 20) * 3)
        let changedData = Data(repeating: 0x32, count: originalData.count)
        try originalData.write(to: catalog)
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }

        let runtime = DaemonServiceRuntime(baseRoot: source)
        let gate = MigrationCopyGate()
        let task = Task {
            try await runtime.migrateDataRoot(
                DaemonDataRootMigrationPayload(
                    targetRoot: destination.target,
                    targetUserIdentifier: destination.context.userIdentifier
                ),
                client: destination.client,
                resolvedClientContext: destination.context,
                copyChunkHook: { _ in
                    await gate.pauseAfterFirstChunk()
                }
            )
        }

        await gate.waitForFirstChunk()
        try changedData.write(to: catalog)
        await gate.release()
        await #expect(throws: ServiceError.self) {
            try await task.value
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
    }

    @Test("migration refuses populated targets before copying any file")
    func migrationRefusesPopulatedTargetWithoutPartialCopy() async throws {
        let source = try makeRoot("populated-source")
        try seedLegacyCatalog(at: source)
        let destination = try makeDestination("populated")
        let state = destination.target.appendingPathComponent("State", isDirectory: true)
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }
        let management = state.appendingPathComponent("management.sqlite3")
        let retained = Data("existing-user-state".utf8)
        try retained.write(to: management)
        try Data("legacy-management".utf8).write(
            to: source.appendingPathComponent("State/management.sqlite3")
        )
        let runtime = DaemonServiceRuntime(baseRoot: source)

        await #expect(throws: ServiceError.self) {
            try await migrate(runtime: runtime, destination: destination)
        }
        #expect(try Data(contentsOf: management) == retained)
        #expect(!FileManager.default.fileExists(
            atPath: destination.target.appendingPathComponent("Library/catalog.sqlite3").path
        ))
        #expect(!FileManager.default.fileExists(
            atPath: destination.target.appendingPathComponent("State/data-root-migration.json").path
        ))
    }

    @Test("migration rejects uid path and every pre-existing destination before writing")
    func migrationRejectsMismatchedAuthorityAndExistingDestination() async throws {
        let source = try makeRoot("authority-source")
        try seedLegacyCatalog(at: source)
        let destination = try makeDestination("authority")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }
        let runtime = DaemonServiceRuntime(baseRoot: source)

        await #expect(throws: ServiceError.self) {
            try await migrate(
                runtime: runtime,
                destination: destination,
                targetUserIdentifier: destination.context.userIdentifier + 1
            )
        }
        await #expect(throws: ServiceError.self) {
            try await migrate(
                runtime: runtime,
                destination: destination,
                targetRoot: destination.home.appendingPathComponent("foreign/PXEase")
            )
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))

        try FileManager.default.createDirectory(
            at: destination.target,
            withIntermediateDirectories: false
        )
        await #expect(throws: ServiceError.self) {
            try await migrate(runtime: runtime, destination: destination)
        }
        #expect((try FileManager.default.contentsOfDirectory(
            atPath: destination.target.path
        )).isEmpty)
    }

    @Test("migration rejects symlinked ancestors target and child directories")
    func migrationRejectsSymlinkShapes() async throws {
        let source = try makeRoot("symlink-source")
        try seedLegacyCatalog(at: source)
        let destination = try makeDestination("symlink")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }
        let runtime = DaemonServiceRuntime(baseRoot: source)
        let external = try makeRoot("symlink-external")
        defer { try? FileManager.default.removeItem(at: external) }

        try FileManager.default.createSymbolicLink(
            at: destination.target,
            withDestinationURL: external
        )
        await #expect(throws: ServiceError.self) {
            try await migrate(runtime: runtime, destination: destination)
        }
        #expect((try FileManager.default.contentsOfDirectory(atPath: external.path)).isEmpty)
        try FileManager.default.removeItem(at: destination.target)

        let library = destination.home.appendingPathComponent("Library")
        let realLibrary = destination.home.appendingPathComponent("RealLibrary")
        try FileManager.default.moveItem(at: library, to: realLibrary)
        try FileManager.default.createSymbolicLink(
            at: library,
            withDestinationURL: realLibrary
        )
        await #expect(throws: ServiceError.self) {
            try await migrate(runtime: runtime, destination: destination)
        }

        let childContainer = try makeRoot("symlink-children")
        defer { try? FileManager.default.removeItem(at: childContainer) }
        let childDescriptor = Darwin.open(
            childContainer.path,
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        #expect(childDescriptor >= 0)
        defer { if childDescriptor >= 0 { Darwin.close(childDescriptor) } }
        for name in ["State", "Library"] {
            let link = childContainer.appendingPathComponent(name)
            try FileManager.default.createSymbolicLink(
                at: link,
                withDestinationURL: external
            )
            #expect(throws: ServiceError.self) {
                _ = try DaemonServiceRuntime.createMigrationDirectory(
                    named: name,
                    in: childDescriptor,
                    context: destination.context
                )
            }
        }
    }

    @Test("migration adopts the data root it creates to the operator account")
    func migrationAdoptsCreatedRootToOperator() async throws {
        let source = try makeRoot("ownership-source")
        try seedLegacyCatalog(at: source)
        let destination = try makeDestination("ownership")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        let runtime = DaemonServiceRuntime(baseRoot: source)

        let result = try await migrate(runtime: runtime, destination: destination)
        #expect(result.copiedFiles.contains("Library/catalog.sqlite3"))
        for url in [
            destination.target,
            destination.target.appendingPathComponent("State", isDirectory: true),
            destination.target.appendingPathComponent("Library", isDirectory: true),
        ] {
            var metadata = stat()
            #expect(lstat(url.path, &metadata) == 0)
            #expect(metadata.st_uid == destination.context.userIdentifier)
            #expect(metadata.st_gid == destination.context.primaryGroupIdentifier)
            #expect(metadata.st_mode & mode_t(0o7777) == mode_t(0o700))
        }
        let marker = destination.target.appendingPathComponent("State/data-root-migration.json")
        var markerMetadata = stat()
        #expect(lstat(marker.path, &markerMetadata) == 0)
        #expect(markerMetadata.st_uid == destination.context.userIdentifier)
        #expect(markerMetadata.st_gid == destination.context.primaryGroupIdentifier)
        #expect(markerMetadata.st_mode & mode_t(0o7777) == mode_t(0o600))
    }
}
