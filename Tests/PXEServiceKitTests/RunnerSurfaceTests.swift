import Foundation
import Testing
@testable import PXEServiceKit
import PXECore

@Suite("Runner surface", .serialized)
struct RunnerSurfaceTests {
    @Test("the runner accepts exactly its data-plane kinds")
    func runnerAcceptsDataPlaneKinds() {
        let supported: Set<DaemonXPCRequestKind> = [
            .start, .stop, .heartbeat,
            .launchTestClient, .stopTestClient, .testClientStatus,
            .migrateDataRoot,
            .installMiniTFTPPayload, .clearMiniTFTPPayload,
        ]
        for kind in supported {
            #expect(RunnerSurface.supports(kind), "expected \(kind) to be runner-owned")
        }
    }

    @Test("every control-plane kind is rejected with the runner-only response")
    func controlPlaneKindsAreRejected() {
        let supported = RunnerSurface.supportedKinds
        let allKinds: [DaemonXPCRequestKind] = [
            .snapshot, .listServiceEvents, .listLibrarySources, .listRecipePacks,
            .listDownloads, .listImageLocations, .listCatalogMetadata,
            .mutateCatalogMetadata, .bulkMutateImageMetadata,
            .claimManagementOwner, .start, .stop, .heartbeat, .importImage,
            .attachImageLocation, .reconcileLibrarySourceObservation,
            .prepareReferencedImage, .detachImageLocation,
            .setPrimaryImageLocation, .preflightImageRemoval, .removeImage,
            .upsertLibrarySource, .removeLibrarySource, .commitLibrarySourceScan,
            .pruneLibrarySourceDerivedCache, .installRecipePack,
            .activateRecipePack, .rollbackRecipePack, .removeRecipePack,
            .installUserTrustedDownloadSource, .removeUserTrustedDownloadSource,
            .createDownloadJob, .controlDownloadJob, .listQualificationAuthority,
            .acceptQualificationEvidence, .revokeQualificationEvidence,
            .acceptQualificationCampaign, .revokeQualificationCampaign,
            .launchTestClient, .stopTestClient,
            .testClientStatus, .diagnostics, .migrateDataRoot,
            .installMiniTFTPPayload, .clearMiniTFTPPayload,
        ]
        for kind in allKinds where !supported.contains(kind) {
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
}

@Suite("Data-root migration", .serialized)
struct DataRootMigrationTests {
    private func makeRoot(_ name: String) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-migration-\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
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
        let target = try makeRoot("target")
        let runtime = DaemonServiceRuntime(baseRoot: source)

        let result = try await runtime.migrateDataRoot(
            DaemonDataRootMigrationPayload(
                targetRoot: target,
                targetUserIdentifier: geteuid()
            ),
            client: DaemonXPCClientIdentity(
                processIdentifier: ProcessInfo.processInfo.processIdentifier,
                effectiveUserIdentifier: geteuid()
            )
        )
        #expect(result.copiedFiles.contains("Library/catalog.sqlite3"))
        #expect(result.copiedFiles.contains("Library/catalog.sqlite3-wal"))
        // Relative paths are preserved: the State file lands in State/.
        #expect(result.copiedFiles.contains("State/management.sqlite3"))
        #expect(!result.sourceSHA256.isEmpty)

        let catalogExists = FileManager.default.fileExists(
            atPath: target.appendingPathComponent("Library/catalog.sqlite3").path
        )
        #expect(catalogExists)
        let walExists = FileManager.default.fileExists(
            atPath: target.appendingPathComponent("Library/catalog.sqlite3-wal").path
        )
        #expect(walExists)
        let managementExists = FileManager.default.fileExists(
            atPath: target.appendingPathComponent("State/management.sqlite3").path
        )
        #expect(managementExists)
        let markerExists = FileManager.default.fileExists(
            atPath: target.appendingPathComponent("State/data-root-migration.json").path
        )
        #expect(markerExists)

        // One-shot: the second migration refuses.
        await #expect(throws: ServiceError.self) {
            try await runtime.migrateDataRoot(
                DaemonDataRootMigrationPayload(
                    targetRoot: target,
                    targetUserIdentifier: geteuid()
                ),
                client: DaemonXPCClientIdentity(
                    processIdentifier: ProcessInfo.processInfo.processIdentifier,
                    effectiveUserIdentifier: geteuid()
                )
            )
        }
    }

    @Test("migration refuses an empty legacy root")
    func migrationRefusesEmptyRoot() async throws {
        let source = try makeRoot("empty-source")
        let target = try makeRoot("empty-target")
        let runtime = DaemonServiceRuntime(baseRoot: source)
        await #expect(throws: ServiceError.self) {
            try await runtime.migrateDataRoot(
                DaemonDataRootMigrationPayload(
                    targetRoot: target,
                    targetUserIdentifier: geteuid()
                ),
                client: DaemonXPCClientIdentity(
                    processIdentifier: ProcessInfo.processInfo.processIdentifier,
                    effectiveUserIdentifier: geteuid()
                )
            )
        }
    }

    @Test("migration refuses populated targets before copying any file")
    func migrationRefusesPopulatedTargetWithoutPartialCopy() async throws {
        let source = try makeRoot("populated-source")
        try seedLegacyCatalog(at: source)
        let target = try makeRoot("populated-target")
        let state = target.appendingPathComponent("State", isDirectory: true)
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true)
        let management = state.appendingPathComponent("management.sqlite3")
        let retained = Data("existing-user-state".utf8)
        try retained.write(to: management)
        try Data("legacy-management".utf8).write(
            to: source.appendingPathComponent("State/management.sqlite3")
        )
        let runtime = DaemonServiceRuntime(baseRoot: source)

        await #expect(throws: ServiceError.self) {
            try await runtime.migrateDataRoot(
                DaemonDataRootMigrationPayload(
                    targetRoot: target,
                    targetUserIdentifier: geteuid()
                ),
                client: DaemonXPCClientIdentity(
                    processIdentifier: ProcessInfo.processInfo.processIdentifier,
                    effectiveUserIdentifier: geteuid()
                )
            )
        }
        #expect(try Data(contentsOf: management) == retained)
        #expect(!FileManager.default.fileExists(
            atPath: target.appendingPathComponent("Library/catalog.sqlite3").path
        ))
        #expect(!FileManager.default.fileExists(
            atPath: target.appendingPathComponent("State/data-root-migration.json").path
        ))
    }

    @Test("migration adopts the data root it creates to the operator account")
    func migrationAdoptsCreatedRootToOperator() async throws {
        let source = try makeRoot("ownership-source")
        try seedLegacyCatalog(at: source)
        let parent = try makeRoot("ownership-parent")
        // The parent deliberately carries a foreign group (admin) so a root
        // created with the daemon-process defaults is distinguishable from
        // the adopted phase-C shape: the migration must adopt the root it
        // creates to the operator account.
        let chgrp = Process()
        chgrp.executableURL = URL(fileURLWithPath: "/usr/bin/chgrp")
        chgrp.arguments = ["admin", parent.path]
        try chgrp.run()
        chgrp.waitUntilExit()
        #expect(chgrp.terminationStatus == 0)
        let target = parent.appendingPathComponent("PXEase", isDirectory: true)
        #expect(!FileManager.default.fileExists(atPath: target.path))
        let runtime = DaemonServiceRuntime(baseRoot: source)

        let result = try await runtime.migrateDataRoot(
            DaemonDataRootMigrationPayload(
                targetRoot: target,
                targetUserIdentifier: geteuid()
            ),
            client: DaemonXPCClientIdentity(
                processIdentifier: ProcessInfo.processInfo.processIdentifier,
                effectiveUserIdentifier: geteuid()
            )
        )
        #expect(result.copiedFiles.contains("Library/catalog.sqlite3"))
        // The created data root and its State directory belong to the
        // operator account with the phase-C group (staff), not to the
        // daemon-process defaults.
        let staffGID = getgrnam("staff")?.pointee.gr_gid ?? 20
        for url in [
            target,
            target.appendingPathComponent("State", isDirectory: true),
            target.appendingPathComponent("Library", isDirectory: true),
        ] {
            var metadata = stat()
            #expect(lstat(url.path, &metadata) == 0)
            #expect(metadata.st_uid == geteuid())
            #expect(metadata.st_gid == staffGID)
        }
        // The operator-visible marker follows the same adoption.
        let marker = target.appendingPathComponent("State/data-root-migration.json")
        var markerMetadata = stat()
        #expect(lstat(marker.path, &markerMetadata) == 0)
        #expect(markerMetadata.st_uid == geteuid())
    }
}
