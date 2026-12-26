import Darwin
import Foundation
import SQLite3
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
            .localTestClientBridgeCapabilities, .prepareLocalTestClientBridge,
            .registerLocalTestClientBridge, .revokeLocalTestClientBridge,
            .localTestClientBridgeStatus,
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

private actor MigrationGate {
    private var observedPause = false
    private var released = false
    private var pauseWaiter: CheckedContinuation<Void, Never>?
    private var releaseWaiter: CheckedContinuation<Void, Never>?

    func waitUntilPaused() async {
        if observedPause { return }
        await withCheckedContinuation { continuation in
            pauseWaiter = continuation
        }
    }

    func pause() async {
        guard !observedPause else { return }
        observedPause = true
        pauseWaiter?.resume()
        pauseWaiter = nil
        if released { return }
        await withCheckedContinuation { continuation in
            releaseWaiter = continuation
        }
    }

    func release() {
        released = true
        releaseWaiter?.resume()
        releaseWaiter = nil
    }
}

@Suite("Data-root migration", .serialized)
struct DataRootMigrationTests {
    private enum SQLiteFixtureRole {
        case catalog
        case management
        case serviceEvents
    }

    private struct DestinationFixture {
        let home: URL
        let context: RunnerClientContext
        let privateMigrationRoot: URL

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
        let privateMigrationRoot = home.appendingPathComponent(
            ".helper-private-migration",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: privateMigrationRoot,
            withIntermediateDirectories: false
        )
        guard chmod(privateMigrationRoot.path, mode_t(0o700)) == 0 else {
            throw MigrationFixtureError(
                description: "could not seal the helper-private migration test root"
            )
        }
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
            ),
            privateMigrationRoot: privateMigrationRoot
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
            resolvedClientContext: destination.context,
            privateMigrationRoot: destination.privateMigrationRoot
        )
    }

    private struct MigrationFixtureError: Error, CustomStringConvertible {
        let description: String
    }

    private final class LiveSQLiteSession: @unchecked Sendable {
        let process: Process
        let input: Pipe
        private let termination: DispatchSemaphore
        private let stateLock = NSLock()
        private var stopResult: Bool?

        init(
            process: Process,
            input: Pipe,
            termination: DispatchSemaphore
        ) {
            self.process = process
            self.input = input
            self.termination = termination
        }

        func stop() -> Bool {
            stateLock.lock()
            defer { stateLock.unlock() }
            if let stopResult { return stopResult }

            if process.isRunning {
                try? input.fileHandleForWriting.write(
                    contentsOf: Data("ROLLBACK;\n.quit\n".utf8)
                )
            }
            try? input.fileHandleForWriting.close()

            if waitForTermination(milliseconds: 500) {
                stopResult = true
                return true
            }

            if process.isRunning { process.terminate() }
            let didTerminate = waitForTermination(milliseconds: 2_000)
            stopResult = didTerminate
            return didTerminate
        }

        private func waitForTermination(milliseconds: Int) -> Bool {
            if !process.isRunning { return true }
            return termination.wait(
                timeout: .now() + .milliseconds(milliseconds)
            ) == .success || !process.isRunning
        }

        deinit { _ = stop() }
    }

    private func executeSQLite(
        _ sql: String,
        on database: OpaquePointer
    ) throws {
        var message: UnsafeMutablePointer<CChar>?
        let status = sqlite3_exec(database, sql, nil, nil, &message)
        defer { if let message { sqlite3_free(message) } }
        guard status == SQLITE_OK else {
            throw MigrationFixtureError(
                description: message.map { String(cString: $0) }
                    ?? String(cString: sqlite3_errmsg(database))
            )
        }
    }

    private func catalogFixtureRevision(for value: String) -> UInt64 {
        var hash: UInt64 = 1_469_598_103_934_665_603
        for byte in value.utf8 {
            hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211
        }
        return max(1, hash & UInt64(Int64.max))
    }

    private func seedSQLiteDatabase(
        at url: URL,
        role: SQLiteFixtureRole,
        value: String,
        payloadByteCount: Int = 0,
        persistentWAL: Bool = false
    ) async throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        switch role {
        case .catalog:
            try await CatalogStore(catalogURL: url).save(ImageCatalog(
                revision: catalogFixtureRevision(for: value)
            ))
        case .management:
            try await ManagementPolicyStore(databaseURL: url).insertInitialOwner(
                ManagementOwner(
                    userIdentifier: UInt32(geteuid()),
                    accountIdentifier: UUID(),
                    establishedAt: Date(timeIntervalSince1970: 1_700_000_000),
                    establishedByProcessIdentifier: max(1, ProcessInfo.processInfo.processIdentifier),
                    authorizationKind: value
                )
            )
        case .serviceEvents:
            _ = try await ServiceEventJournal(databaseURL: url).append(
                .log(level: .information, message: value),
                timestamp: Date(timeIntervalSince1970: 1_700_000_000)
            )
        }

        var database: OpaquePointer?
        guard sqlite3_open_v2(
            url.path,
            &database,
            SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX,
            nil
        ) == SQLITE_OK,
        let database else {
            if let database { sqlite3_close_v2(database) }
            throw MigrationFixtureError(description: "could not create SQLite fixture")
        }
        defer { sqlite3_close_v2(database) }
        try executeSQLite("PRAGMA journal_mode=DELETE;", on: database)
        if payloadByteCount > 0 {
            try executeSQLite(
                """
                CREATE TABLE migration_fixture_padding(payload BLOB NOT NULL);
                INSERT INTO migration_fixture_padding(payload) VALUES(zeroblob(\(payloadByteCount)));
                DROP TABLE migration_fixture_padding;
                """,
                on: database
            )
        }
        if persistentWAL {
            try executeSQLite(
                "PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0;",
                on: database
            )
            var persist: Int32 = 1
            guard sqlite3_file_control(
                database,
                "main",
                SQLITE_FCNTL_PERSIST_WAL,
                &persist
            ) == SQLITE_OK else {
                throw MigrationFixtureError(description: "could not persist WAL fixture")
            }
            switch role {
            case .catalog:
                try executeSQLite(
                    "BEGIN IMMEDIATE; UPDATE catalog_metadata SET updated_at = updated_at + 1 WHERE singleton = 1; COMMIT;",
                    on: database
                )
            case .management:
                try executeSQLite(
                    "BEGIN IMMEDIATE; UPDATE management_owner SET established_at = established_at + 1 WHERE singleton = 1; COMMIT;",
                    on: database
                )
            case .serviceEvents:
                try executeSQLite(
                    "BEGIN IMMEDIATE; UPDATE journal_metadata SET updated_at = updated_at + 1 WHERE singleton = 1; COMMIT;",
                    on: database
                )
            }
        }
        if persistentWAL {
            #expect(FileManager.default.fileExists(atPath: url.path + "-wal"))
            #expect((try Data(contentsOf: URL(fileURLWithPath: url.path + "-wal"))).count > 32)
        }
    }

    private func seedLegacyCatalog(
        at root: URL,
        value: String = "seed",
        payloadByteCount: Int = 0,
        persistentWAL: Bool = true
    ) async throws {
        let catalogURL = root.appendingPathComponent("catalog.sqlite3")
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("State", isDirectory: true),
            withIntermediateDirectories: true
        )
        try await seedSQLiteDatabase(
            at: catalogURL,
            role: .catalog,
            value: value,
            payloadByteCount: payloadByteCount,
            persistentWAL: persistentWAL
        )
    }

    private func scalarText(_ sql: String, at url: URL) throws -> String {
        var database: OpaquePointer?
        guard sqlite3_open_v2(
            url.path,
            &database,
            SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX,
            nil
        ) == SQLITE_OK,
        let database else {
            if let database { sqlite3_close_v2(database) }
            throw MigrationFixtureError(description: "could not open migrated SQLite fixture")
        }
        defer { sqlite3_close_v2(database) }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw MigrationFixtureError(description: "could not prepare migrated SQLite query")
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW,
              let text = sqlite3_column_text(statement, 0) else {
            throw MigrationFixtureError(description: "migrated SQLite query returned no scalar")
        }
        let value = String(cString: text)
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw MigrationFixtureError(description: "migrated SQLite query returned multiple rows")
        }
        return value
    }

    private func setSQLiteUserVersion(_ version: Int32, at url: URL) throws {
        var database: OpaquePointer?
        guard sqlite3_open_v2(
            url.path,
            &database,
            SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX,
            nil
        ) == SQLITE_OK,
        let database else {
            if let database { sqlite3_close_v2(database) }
            throw MigrationFixtureError(description: "could not open SQLite version fixture")
        }
        defer { sqlite3_close_v2(database) }
        try executeSQLite("PRAGMA user_version=\(version);", on: database)
    }

    private func installHotRollbackJournalArtifact(at databaseURL: URL) throws {
        var database: OpaquePointer?
        guard sqlite3_open_v2(
            databaseURL.path,
            &database,
            SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX,
            nil
        ) == SQLITE_OK,
        let database else {
            if let database { sqlite3_close_v2(database) }
            throw MigrationFixtureError(description: "could not open rollback-journal fixture")
        }
        defer { sqlite3_close_v2(database) }
        try executeSQLite(
            "PRAGMA journal_mode=DELETE; PRAGMA synchronous=FULL; BEGIN IMMEDIATE; UPDATE catalog_metadata SET updated_at = updated_at + 1 WHERE singleton = 1;",
            on: database
        )
        let journalURL = URL(fileURLWithPath: databaseURL.path + "-journal")
        let journal = try Data(contentsOf: journalURL)
        guard journal.count > 512 else {
            throw MigrationFixtureError(description: "rollback-journal fixture was not hot")
        }
        try executeSQLite("ROLLBACK;", on: database)
        try journal.write(to: journalURL)
    }

    private func createRawSQLiteDatabase(at url: URL, sql: String) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        var database: OpaquePointer?
        guard sqlite3_open_v2(
            url.path,
            &database,
            SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX,
            nil
        ) == SQLITE_OK,
        let database else {
            if let database { sqlite3_close_v2(database) }
            throw MigrationFixtureError(description: "could not create raw SQLite fixture")
        }
        defer { sqlite3_close_v2(database) }
        try executeSQLite(sql, on: database)
        guard chmod(url.path, mode_t(0o600)) == 0 else {
            throw MigrationFixtureError(description: "could not secure raw SQLite fixture")
        }
    }

    private func mutateSQLiteDatabase(at url: URL, sql: String) throws {
        var database: OpaquePointer?
        guard sqlite3_open_v2(
            url.path,
            &database,
            SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX,
            nil
        ) == SQLITE_OK,
        let database else {
            if let database { sqlite3_close_v2(database) }
            throw MigrationFixtureError(description: "could not mutate SQLite fixture")
        }
        defer { sqlite3_close_v2(database) }
        try executeSQLite(sql, on: database)
    }

    private func replaceWithEmptySQLiteDatabase(at url: URL) throws {
        try FileManager.default.removeItem(at: url)
        try createRawSQLiteDatabase(
            at: url,
            sql: "VACUUM; PRAGMA user_version=0;"
        )
    }

    private func createMalformedManagementDatabase(at url: URL) throws {
        try createRawSQLiteDatabase(
            at: url,
            sql: """
            CREATE TABLE management_owner(
                singleton INTEGER NOT NULL,
                user_id INTEGER NOT NULL,
                account_uuid TEXT,
                established_at REAL NOT NULL,
                established_by_pid INTEGER NOT NULL,
                authorization_kind TEXT NOT NULL
            );
            CREATE TABLE privileged_operation_audit(
                sequence INTEGER,
                operation_id TEXT NOT NULL,
                operation TEXT NOT NULL,
                caller_uid INTEGER NOT NULL,
                caller_pid INTEGER NOT NULL,
                target TEXT NOT NULL,
                decision TEXT NOT NULL,
                detail TEXT NOT NULL,
                occurred_at REAL NOT NULL
            );
            PRAGMA user_version=2;
            """
        )
    }

    private func createCommentImpersonatingManagementDatabase(at url: URL) throws {
        try createRawSQLiteDatabase(
            at: url,
            sql: """
            CREATE TABLE management_owner(
                singleton INTEGER PRIMARY KEY NOT NULL,
                user_id INTEGER NOT NULL,
                account_uuid TEXT,
                established_at REAL NOT NULL,
                established_by_pid INTEGER NOT NULL,
                authorization_kind TEXT NOT NULL,
                CHECK ('check(singleton=1) check(user_id>0) check(established_by_pid>0) check(length(authorization_kind)between1and256) check(account_uuidisnullorlength(account_uuid)=36)' <> '')
            ) WITHOUT ROWID;
            CREATE TABLE privileged_operation_audit(
                sequence INTEGER PRIMARY KEY,
                operation_id TEXT NOT NULL UNIQUE,
                operation TEXT NOT NULL,
                caller_uid INTEGER NOT NULL,
                caller_pid INTEGER NOT NULL,
                target TEXT NOT NULL,
                decision TEXT NOT NULL,
                detail TEXT NOT NULL,
                occurred_at REAL NOT NULL,
                CHECK ('sequenceintegerprimarykeyautoincrement check(length(operation)between1and128) check(length(target)<=512) check(decisionin(''allowed'',''denied'')) check(length(detail)<=1024)' <> '')
            );
            PRAGMA user_version=2;
            """
        )
    }

    private func createLegacyManagementDatabaseV1(at url: URL) throws {
        try createRawSQLiteDatabase(
            at: url,
            sql: """
            CREATE TABLE management_owner (
                singleton INTEGER PRIMARY KEY NOT NULL CHECK (singleton = 1),
                user_id INTEGER NOT NULL CHECK (user_id > 0),
                established_at REAL NOT NULL,
                established_by_pid INTEGER NOT NULL CHECK (established_by_pid > 0),
                authorization_kind TEXT NOT NULL CHECK (length(authorization_kind) BETWEEN 1 AND 256)
            ) WITHOUT ROWID;
            CREATE TABLE privileged_operation_audit (
                sequence INTEGER PRIMARY KEY AUTOINCREMENT,
                operation_id TEXT NOT NULL UNIQUE,
                operation TEXT NOT NULL CHECK (length(operation) BETWEEN 1 AND 128),
                caller_uid INTEGER NOT NULL,
                caller_pid INTEGER NOT NULL,
                target TEXT NOT NULL CHECK (length(target) <= 512),
                decision TEXT NOT NULL CHECK (decision IN ('allowed', 'denied')),
                detail TEXT NOT NULL CHECK (length(detail) <= 1024),
                occurred_at REAL NOT NULL
            );
            PRAGMA user_version=1;
            """
        )
    }

    private func createMalformedServiceEventDatabase(at url: URL) throws {
        try createRawSQLiteDatabase(
            at: url,
            sql: """
            CREATE TABLE journal_metadata(
                singleton INTEGER,
                schema_version INTEGER NOT NULL,
                journal_id TEXT NOT NULL,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL
            );
            CREATE TABLE service_event(
                sequence INTEGER,
                timestamp REAL NOT NULL,
                payload BLOB NOT NULL
            );
            INSERT INTO journal_metadata(
                singleton, schema_version, journal_id, created_at, updated_at
            ) VALUES(1, 1, '\(UUID().uuidString)', 1700000000, 1700000000);
            PRAGMA user_version=1;
            """
        )
    }

    private func createCommentImpersonatingServiceEventDatabase(at url: URL) throws {
        try createRawSQLiteDatabase(
            at: url,
            sql: """
            CREATE TABLE journal_metadata(
                singleton INTEGER PRIMARY KEY,
                schema_version INTEGER NOT NULL,
                journal_id TEXT NOT NULL,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                CHECK ('check(singleton=1) check(schema_version=1)' <> '')
            );
            CREATE TABLE service_event(
                sequence INTEGER PRIMARY KEY,
                timestamp REAL NOT NULL,
                payload BLOB NOT NULL,
                CHECK ('sequenceintegerprimarykeyautoincrement check(sequence>0) check(length(payload)>0andlength(payload)<=\(PXECore.ServiceEvent.maximumEncodedPayloadBytes))' <> '')
            );
            INSERT INTO journal_metadata(
                singleton, schema_version, journal_id, created_at, updated_at
            ) VALUES(1, 1, '\(UUID().uuidString)', 1700000000, 1700000000);
            PRAGMA user_version=1;
            """
        )
    }

    private func addACL(_ rule: String, to url: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/chmod")
        process.arguments = ["+a", rule, url.path]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw MigrationFixtureError(description: "could not add ACL fixture")
        }
    }

    private func clearExtendedACL(at url: URL) {
        guard let emptyACL = acl_init(0) else { return }
        defer { acl_free(UnsafeMutableRawPointer(emptyACL)) }
        _ = acl_set_file(url.path, ACL_TYPE_EXTENDED, emptyACL)
    }

    private func setSourceExtendedAttribute(at url: URL) throws {
        let name = "com.pxease.migration-test"
        let value = Data("source-provenance".utf8)
        let status = value.withUnsafeBytes {
            setxattr(url.path, name, $0.baseAddress, $0.count, 0, 0)
        }
        guard status == 0 else {
            throw MigrationFixtureError(description: "could not add source xattr fixture")
        }
    }

    private func targetHasExtendedACL(_ url: URL) -> Bool {
        let descriptor = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else { return true }
        defer { Darwin.close(descriptor) }
        errno = 0
        guard let acl = acl_get_fd_np(descriptor, ACL_TYPE_EXTENDED) else {
            return !(errno == ENOENT || errno == ENOTSUP)
        }
        defer { acl_free(UnsafeMutableRawPointer(acl)) }
        var entry: acl_entry_t?
        errno = 0
        return !(acl_get_entry(acl, ACL_FIRST_ENTRY.rawValue, &entry) == -1
            && errno == EINVAL)
    }

    private func hasExtendedAttribute(_ name: String, at url: URL) -> Bool {
        getxattr(url.path, name, nil, 0, 0, 0) >= 0
    }

    private func hiddenStagingEntries(for destination: DestinationFixture) throws -> [String] {
        try hiddenStagingEntries(
            in: destination.target.deletingLastPathComponent()
        )
    }

    private func hiddenStagingEntries(in parent: URL) throws -> [String] {
        return try FileManager.default.contentsOfDirectory(atPath: parent.path)
            .filter { $0.hasPrefix(".PXEase.migration-") }
    }

    private func privateMigrationWorkspaceEntries(
        for destination: DestinationFixture
    ) throws -> [String] {
        try FileManager.default.contentsOfDirectory(
            atPath: destination.privateMigrationRoot.path
        ).filter { $0.hasPrefix(".migration-") }
    }

    private func externalSQLiteWriterIsBlocked(at databaseURL: URL) throws -> Bool {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        process.arguments = [
            databaseURL.path,
            "PRAGMA busy_timeout=0; BEGIN IMMEDIATE; UPDATE catalog_metadata SET updated_at = updated_at + 1 WHERE singleton = 1; ROLLBACK;",
        ]
        process.standardOutput = output
        process.standardError = output
        try process.run()
        process.waitUntilExit()
        let message = String(
            decoding: output.fileHandleForReading.readDataToEndOfFile(),
            as: UTF8.self
        ).lowercased()
        return process.terminationStatus != 0 && message.contains("locked")
    }

    private func processOpenVnodePaths() throws -> Set<String> {
        let requiredBytes = proc_pidinfo(
            getpid(),
            PROC_PIDLISTFDS,
            0,
            nil,
            0
        )
        guard requiredBytes >= 0 else {
            throw MigrationFixtureError(description: "could not size process descriptor inventory")
        }
        let stride = MemoryLayout<proc_fdinfo>.stride
        var bytes = [UInt8](
            repeating: 0,
            count: Int(requiredBytes) + (stride * 16)
        )
        let loadedBytes = bytes.withUnsafeMutableBytes { buffer in
            proc_pidinfo(
                getpid(),
                PROC_PIDLISTFDS,
                0,
                buffer.baseAddress,
                Int32(buffer.count)
            )
        }
        guard loadedBytes >= 0, loadedBytes % Int32(stride) == 0 else {
            throw MigrationFixtureError(description: "could not read process descriptor inventory")
        }
        let descriptors = bytes.withUnsafeBytes { buffer in
            Array(buffer.bindMemory(to: proc_fdinfo.self).prefix(Int(loadedBytes) / stride))
        }
        var paths = Set<String>()
        for descriptor in descriptors where descriptor.proc_fdtype == PROX_FDTYPE_VNODE {
            var information = vnode_fdinfowithpath()
            let expectedBytes = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
            let result = proc_pidfdinfo(
                getpid(),
                descriptor.proc_fd,
                PROC_PIDFDVNODEPATHINFO,
                &information,
                expectedBytes
            )
            // Another parallel test may close an unrelated descriptor between
            // inventory and inspection. A leaked migration descriptor remains
            // open and therefore cannot hide behind this benign race.
            guard result == expectedBytes else { continue }
            var pathBuffer = information.pvip.vip_path
            let capacity = MemoryLayout.size(ofValue: pathBuffer)
            let path = withUnsafePointer(to: &pathBuffer) { pointer in
                pointer.withMemoryRebound(to: CChar.self, capacity: capacity) {
                    String(cString: $0)
                }
            }
            guard !path.isEmpty else { continue }
            paths.insert(URL(fileURLWithPath: path).standardizedFileURL.path)
        }
        return paths
    }

    private func expectUnexpectedSchemaObjectRejected(
        name: String,
        role: SQLiteFixtureRole,
        mutationSQL: String
    ) async throws {
        let source = try makeRoot("\(name)-source")
        let databaseURL: URL
        switch role {
        case .management:
            databaseURL = source.appendingPathComponent("State/management.sqlite3")
        case .serviceEvents:
            databaseURL = source.appendingPathComponent("State/service-events.sqlite3")
        case .catalog:
            throw MigrationFixtureError(
                description: "the schema-object regression requires management or event authority"
            )
        }
        try await seedSQLiteDatabase(
            at: databaseURL,
            role: role,
            value: name,
            persistentWAL: false
        )
        try mutateSQLiteDatabase(at: databaseURL, sql: mutationSQL)
        let destination = try makeDestination(name)
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }

        await #expect(throws: ServiceError.self) {
            try await migrate(
                runtime: DaemonServiceRuntime(baseRoot: source),
                destination: destination
            )
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
        #expect(try privateMigrationWorkspaceEntries(for: destination).isEmpty)
    }

    private func expectSequenceAuthorityRejected(
        name: String,
        role: SQLiteFixtureRole,
        mutationSQL: String
    ) async throws {
        let source = try makeRoot("\(name)-source")
        let databaseURL: URL
        let setupSQL: String
        switch role {
        case .management:
            databaseURL = source.appendingPathComponent("State/management.sqlite3")
            setupSQL = """
                INSERT INTO privileged_operation_audit(
                    operation_id, operation, caller_uid, caller_pid,
                    target, decision, detail, occurred_at
                ) VALUES
                    ('\(UUID().uuidString)', 'probe', 1, 1, 'target', 'allowed', 'one', 0),
                    ('\(UUID().uuidString)', 'probe', 1, 1, 'target', 'allowed', 'two', 0);
                """
        case .serviceEvents:
            databaseURL = source.appendingPathComponent("State/service-events.sqlite3")
            setupSQL = "INSERT INTO service_event(timestamp, payload) VALUES(0, x'01');"
        case .catalog:
            throw MigrationFixtureError(
                description: "catalog v23 has no AUTOINCREMENT sequence authority"
            )
        }
        try await seedSQLiteDatabase(
            at: databaseURL,
            role: role,
            value: name,
            persistentWAL: false
        )
        try mutateSQLiteDatabase(
            at: databaseURL,
            sql: setupSQL + "\n" + mutationSQL
        )
        let destination = try makeDestination(name)
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }

        do {
            _ = try await migrate(
                runtime: DaemonServiceRuntime(baseRoot: source),
                destination: destination
            )
            Issue.record("Invalid sqlite_sequence authority was accepted")
        } catch let error as ServiceError {
            guard case .catalogCorrupt = error else {
                Issue.record("Sequence authority failed with the wrong error: \(error)")
                return
            }
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
        #expect(try privateMigrationWorkspaceEntries(for: destination).isEmpty)
    }

    private func expectUnexpectedCatalogSchemaRejected(
        name: String,
        mutationSQL: String
    ) async throws {
        let source = try makeRoot("\(name)-source")
        let catalog = source.appendingPathComponent("catalog.sqlite3")
        try await seedSQLiteDatabase(
            at: catalog,
            role: .catalog,
            value: name,
            persistentWAL: false
        )
        try mutateSQLiteDatabase(at: catalog, sql: mutationSQL)
        let destination = try makeDestination(name)
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }

        do {
            _ = try await migrate(
                runtime: DaemonServiceRuntime(baseRoot: source),
                destination: destination
            )
            Issue.record("Unexpected catalog schema authority was accepted")
        } catch let error as ServiceError {
            guard case .catalogCorrupt = error else {
                Issue.record("Catalog schema authority failed with the wrong error: \(error)")
                return
            }
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
        #expect(try privateMigrationWorkspaceEntries(for: destination).isEmpty)
    }

    private func startLiveSQLiteSession(
        at databaseURL: URL,
        sql: String
    ) async throws -> LiveSQLiteSession {
        let process = Process()
        let input = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        process.arguments = [databaseURL.path]
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let termination = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in termination.signal() }
        try process.run()
        let session = LiveSQLiteSession(
            process: process,
            input: input,
            termination: termination
        )
        do {
            try input.fileHandleForWriting.write(contentsOf: Data((sql + "\n").utf8))
            for _ in 0..<100 {
                if migrationWriteLockConflicts(at: databaseURL) { return session }
                try await Task.sleep(for: .milliseconds(20))
            }
        } catch {
            if !session.stop() {
                Issue.record("Live SQLite fixture did not terminate after setup failed")
            }
            throw error
        }
        guard session.stop() else {
            throw MigrationFixtureError(
                description: "SQLite fixture cleanup did not terminate its child"
            )
        }
        throw MigrationFixtureError(description: "SQLite fixture did not retain its live lock")
    }

    private func migrationWriteLockConflicts(at url: URL) -> Bool {
        let descriptor = Darwin.open(url.path, O_RDWR | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else { return false }
        defer { Darwin.close(descriptor) }
        var lock = flock()
        lock.l_type = Int16(F_WRLCK)
        lock.l_whence = Int16(SEEK_SET)
        lock.l_start = 0
        lock.l_len = 0
        lock.l_pid = 0
        if fcntl(descriptor, F_SETLK, &lock) != 0 {
            return errno == EACCES || errno == EAGAIN
        }
        lock.l_type = Int16(F_UNLCK)
        _ = fcntl(descriptor, F_SETLK, &lock)
        return false
    }

    @Test("migration normalizes a real WAL snapshot and writes a provenance receipt once")
    func migrationCopiesCatalogAndWritesMarker() async throws {
        let source = try makeRoot("source")
        try await seedLegacyCatalog(at: source)
        let catalogSource = source.appendingPathComponent("catalog.sqlite3")
        try addACL("everyone deny delete", to: catalogSource)
        try setSourceExtendedAttribute(at: catalogSource)
        try await seedSQLiteDatabase(
            at: source.appendingPathComponent("State/management.sqlite3"),
            role: .management,
            value: "management",
            persistentWAL: false
        )
        let destination = try makeDestination("success")
        defer {
            clearExtendedACL(at: catalogSource)
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }
        let runtime = DaemonServiceRuntime(baseRoot: source)

        let result = try await migrate(runtime: runtime, destination: destination)
        #expect(result.disposition == .migrated)
        #expect(result.copiedFiles == [
            "Library/catalog.sqlite3",
            "State/management.sqlite3",
        ])
        #expect(result.sourceSHA256.count == 64)

        let migratedCatalog = destination.target.appendingPathComponent(
            "Library/catalog.sqlite3"
        )
        #expect(try scalarText(
            "SELECT revision FROM catalog_metadata WHERE singleton = 1",
            at: migratedCatalog
        ) == String(catalogFixtureRevision(for: "seed")))
        #expect(try scalarText("PRAGMA integrity_check", at: migratedCatalog) == "ok")
        #expect(!FileManager.default.fileExists(atPath: migratedCatalog.path + "-wal"))
        #expect(!FileManager.default.fileExists(atPath: migratedCatalog.path + "-shm"))
        let management = destination.target.appendingPathComponent("State/management.sqlite3")
        #expect(try scalarText(
            "SELECT authorization_kind FROM management_owner WHERE singleton = 1",
            at: management
        ) == "management")

        let marker = destination.target.appendingPathComponent(
            "State/data-root-migration.json"
        )
        let markerObject = try #require(
            JSONSerialization.jsonObject(with: Data(contentsOf: marker)) as? [String: Any]
        )
        #expect(markerObject["version"] as? Int == 3)
        #expect(markerObject["sourceRootPath"] as? String == source.path)
        #expect(markerObject["sourceSHA256"] as? String == result.sourceSHA256)
        let databases = try #require(markerObject["databases"] as? [[String: Any]])
        #expect(databases.count == 2)
        let catalogReceipt = try #require(databases.first {
            $0["destinationDatabase"] as? String == "Library/catalog.sqlite3"
        })
        #expect(catalogReceipt["logicalSHA256"] as? String == result.sourceSHA256)
        #expect(catalogReceipt["sqliteUserVersion"] as? Int == Int(CatalogStore.databaseSchemaVersion))
        let managementReceipt = try #require(databases.first {
            $0["destinationDatabase"] as? String == "State/management.sqlite3"
        })
        #expect(
            managementReceipt["sqliteUserVersion"] as? Int
                == Int(ManagementPolicyStore.databaseSchemaVersion)
        )
        let sourceFiles = try #require(catalogReceipt["sourceFiles"] as? [[String: Any]])
        let walReceipt = try #require(sourceFiles.first {
            (($0["source"] as? [String: Any])?["relativePath"] as? String)
                == "catalog.sqlite3-wal"
        })
        #expect((walReceipt["sha256"] as? String)?.count == 64)
        let baseReceipt = try #require(sourceFiles.first {
            (($0["source"] as? [String: Any])?["relativePath"] as? String)
                == "catalog.sqlite3"
        })
        let sourceObject = try #require(baseReceipt["source"] as? [String: Any])
        #expect(sourceObject["extendedACLSHA256"] as? String != nil)
        let sourceAttributes = try #require(
            sourceObject["extendedAttributes"] as? [[String: Any]]
        )
        #expect(sourceAttributes.contains {
            $0["name"] as? String == "com.pxease.migration-test"
        })
        #expect(!targetHasExtendedACL(destination.target))
        #expect(!targetHasExtendedACL(migratedCatalog))
        #expect(!hasExtendedAttribute(
            "com.pxease.migration-test",
            at: migratedCatalog
        ))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)

        // One-shot: the second migration refuses.
        await #expect(throws: ServiceError.self) {
            try await migrate(runtime: runtime, destination: destination)
        }
    }

    @Test("migration reports an empty trusted legacy root as explicitly absent")
    func migrationRefusesEmptyRoot() async throws {
        let source = try makeRoot("empty-source")
        let destination = try makeDestination("empty")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }
        let runtime = DaemonServiceRuntime(baseRoot: source)
        let result = try await migrate(runtime: runtime, destination: destination)
        #expect(result.disposition == .legacyRootAbsent)
        #expect(result.copiedFiles.isEmpty)
        #expect(result.sourceSHA256.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
    }

    @Test("unknown legacy residue is corrupt rather than explicitly absent")
    func migrationRejectsUnknownResidueAsAbsent() async throws {
        let source = try makeRoot("unknown-residue-source")
        try Data("retained legacy state".utf8).write(
            to: source.appendingPathComponent("unexpected-state.bin")
        )
        let destination = try makeDestination("unknown-residue")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }

        await #expect(throws: ServiceError.self) {
            try await migrate(
                runtime: DaemonServiceRuntime(baseRoot: source),
                destination: destination
            )
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
    }

    @Test("an orphaned hot rollback journal is corrupt rather than explicitly absent")
    func migrationRejectsOrphanedRollbackJournalAsAbsent() async throws {
        let source = try makeRoot("orphan-journal-source")
        try await seedLegacyCatalog(at: source, persistentWAL: false)
        let catalog = source.appendingPathComponent("catalog.sqlite3")
        try installHotRollbackJournalArtifact(at: catalog)
        try FileManager.default.removeItem(at: catalog)
        let destination = try makeDestination("orphan-journal")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }

        await #expect(throws: ServiceError.self) {
            try await migrate(
                runtime: DaemonServiceRuntime(baseRoot: source),
                destination: destination
            )
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
    }

    @Test("a management-only legacy root migrates with a logical fallback digest")
    func migrationSupportsManagementOnlyRoot() async throws {
        let source = try makeRoot("management-only-source")
        try await seedSQLiteDatabase(
            at: source.appendingPathComponent("State/management.sqlite3"),
            role: .management,
            value: "management-only"
        )
        let destination = try makeDestination("management-only")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }
        let result = try await migrate(
            runtime: DaemonServiceRuntime(baseRoot: source),
            destination: destination
        )
        #expect(result.disposition == .migrated)
        #expect(result.copiedFiles == ["State/management.sqlite3"])
        #expect(result.sourceSHA256.count == 64)
        #expect(try scalarText(
            "SELECT authorization_kind FROM management_owner WHERE singleton = 1",
            at: destination.target.appendingPathComponent("State/management.sqlite3")
        ) == "management-only")
        #expect(try scalarText(
            "SELECT count(*) FROM sqlite_sequence",
            at: destination.target.appendingPathComponent("State/management.sqlite3")
        ) == "0")
        #expect(try privateMigrationWorkspaceEntries(for: destination).isEmpty)
    }

    @Test("a supported management v1 schema migrates without changing the published user version")
    func migrationSupportsLegacyManagementSchema() async throws {
        let source = try makeRoot("management-v1-source")
        try createLegacyManagementDatabaseV1(
            at: source.appendingPathComponent("State/management.sqlite3")
        )
        let destination = try makeDestination("management-v1")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }

        let result = try await migrate(
            runtime: DaemonServiceRuntime(baseRoot: source),
            destination: destination
        )
        let migrated = destination.target.appendingPathComponent(
            "State/management.sqlite3"
        )
        #expect(result.copiedFiles == ["State/management.sqlite3"])
        #expect(try scalarText("PRAGMA user_version", at: migrated) == "1")
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
    }

    @Test("a real service-event journal migrates with exact sequence authority")
    func migrationSupportsServiceEventJournal() async throws {
        let source = try makeRoot("service-event-source")
        try await seedSQLiteDatabase(
            at: source.appendingPathComponent("State/service-events.sqlite3"),
            role: .serviceEvents,
            value: "migrated service event"
        )
        let destination = try makeDestination("service-event")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }

        let result = try await migrate(
            runtime: DaemonServiceRuntime(baseRoot: source),
            destination: destination
        )
        let migrated = destination.target.appendingPathComponent(
            "State/service-events.sqlite3"
        )
        #expect(result.copiedFiles == ["State/service-events.sqlite3"])
        #expect(try scalarText("PRAGMA user_version", at: migrated) == "2")
        #expect(try scalarText("SELECT count(*) FROM service_event", at: migrated) == "1")
        #expect(try scalarText(
            "SELECT seq FROM sqlite_sequence WHERE name = 'service_event'",
            at: migrated
        ) == "1")
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
        #expect(try privateMigrationWorkspaceEntries(for: destination).isEmpty)
    }

    @Test("migration reports a missing final legacy root as explicitly absent")
    func migrationReportsMissingLegacyRoot() async throws {
        let source = try makeRoot("missing-source")
        try FileManager.default.removeItem(at: source)
        let destination = try makeDestination("missing")
        defer { try? FileManager.default.removeItem(at: destination.home) }
        let result = try await migrate(
            runtime: DaemonServiceRuntime(baseRoot: source),
            destination: destination
        )
        #expect(result.disposition == .legacyRootAbsent)
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
    }

    @Test("migration rejects a real orphaned WAL peer as corrupt, not absent")
    func migrationRejectsOrphanedWAL() async throws {
        let source = try makeRoot("orphan-wal-source")
        try await seedLegacyCatalog(at: source)
        try FileManager.default.removeItem(
            at: source.appendingPathComponent("catalog.sqlite3")
        )
        let destination = try makeDestination("orphan-wal")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }
        await #expect(throws: ServiceError.self) {
            try await migrate(
                runtime: DaemonServiceRuntime(baseRoot: source),
                destination: destination
            )
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
    }

    @Test("migration rejects a rollback journal even when its fixed base exists")
    func migrationRejectsBaseWithRollbackJournal() async throws {
        let source = try makeRoot("base-journal-source")
        try await seedLegacyCatalog(at: source, persistentWAL: false)
        try installHotRollbackJournalArtifact(
            at: source.appendingPathComponent("catalog.sqlite3")
        )
        let destination = try makeDestination("base-journal")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }

        await #expect(throws: ServiceError.self) {
            try await migrate(
                runtime: DaemonServiceRuntime(baseRoot: source),
                destination: destination
            )
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
    }

    @Test("migration rejects corrupt SQLite without publishing a marker")
    func migrationRejectsCorruptSQLite() async throws {
        let source = try makeRoot("corrupt-source")
        try Data("not-a-sqlite-database".utf8).write(
            to: source.appendingPathComponent("catalog.sqlite3")
        )
        let destination = try makeDestination("corrupt")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }
        await #expect(throws: ServiceError.self) {
            try await migrate(
                runtime: DaemonServiceRuntime(baseRoot: source),
                destination: destination
            )
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
    }

    @Test("catalog migration rejects a management database with a valid management version")
    func migrationRejectsWrongCatalogRole() async throws {
        let source = try makeRoot("wrong-catalog-role-source")
        try await seedSQLiteDatabase(
            at: source.appendingPathComponent("catalog.sqlite3"),
            role: .management,
            value: "wrong-role"
        )
        let destination = try makeDestination("wrong-catalog-role")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }

        await #expect(throws: ServiceError.self) {
            try await migrate(
                runtime: DaemonServiceRuntime(baseRoot: source),
                destination: destination
            )
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
    }

    @Test("management migration rejects a catalog database with a valid catalog version")
    func migrationRejectsWrongManagementRole() async throws {
        let source = try makeRoot("wrong-management-role-source")
        try await seedSQLiteDatabase(
            at: source.appendingPathComponent("State/management.sqlite3"),
            role: .catalog,
            value: "wrong-role"
        )
        let destination = try makeDestination("wrong-management-role")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }

        await #expect(throws: ServiceError.self) {
            try await migrate(
                runtime: DaemonServiceRuntime(baseRoot: source),
                destination: destination
            )
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
    }

    @Test("catalog migration rejects a future schema version before publication")
    func migrationRejectsFutureCatalogVersion() async throws {
        let source = try makeRoot("future-catalog-source")
        try await seedLegacyCatalog(at: source, persistentWAL: false)
        try setSQLiteUserVersion(
            CatalogStore.databaseSchemaVersion + 1,
            at: source.appendingPathComponent("catalog.sqlite3")
        )
        let destination = try makeDestination("future-catalog")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }

        await #expect(throws: ServiceError.self) {
            try await migrate(
                runtime: DaemonServiceRuntime(baseRoot: source),
                destination: destination
            )
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
    }

    @Test("management migration rejects a future schema version before publication")
    func migrationRejectsFutureManagementVersion() async throws {
        let source = try makeRoot("future-management-source")
        let management = source.appendingPathComponent("State/management.sqlite3")
        try await seedSQLiteDatabase(
            at: management,
            role: .management,
            value: "future-version"
        )
        try setSQLiteUserVersion(
            ManagementPolicyStore.databaseSchemaVersion + 1,
            at: management
        )
        let destination = try makeDestination("future-management")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }

        await #expect(throws: ServiceError.self) {
            try await migrate(
                runtime: DaemonServiceRuntime(baseRoot: source),
                destination: destination
            )
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
    }

    @Test("schema authority validates the normalized publication candidate")
    func migrationRejectsTamperedNormalizedCandidate() async throws {
        let source = try makeRoot("normalized-authority-source")
        try await seedLegacyCatalog(at: source, persistentWAL: false)
        let destination = try makeDestination("normalized-authority")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }
        let runtime = DaemonServiceRuntime(baseRoot: source)

        await #expect(throws: ServiceError.self) {
            try await runtime.migrateDataRoot(
                DaemonDataRootMigrationPayload(
                    targetRoot: destination.target,
                    targetUserIdentifier: destination.context.userIdentifier
                ),
                client: destination.client,
                resolvedClientContext: destination.context,
                privateMigrationRoot: destination.privateMigrationRoot,
                normalizedDatabaseHook: { url, sourceDatabase in
                    guard sourceDatabase == "catalog.sqlite3" else { return }
                    try setSQLiteUserVersion(0, at: url)
                }
            )
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
    }

    @Test("service-event authority checks observed version before configuring the normalized candidate")
    func migrationRejectsEmptyServiceEventNormalizedCandidate() async throws {
        let source = try makeRoot("service-event-v0-authority-source")
        try await seedSQLiteDatabase(
            at: source.appendingPathComponent("State/service-events.sqlite3"),
            role: .serviceEvents,
            value: "durable service event"
        )
        let destination = try makeDestination("service-event-v0-authority")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }
        let runtime = DaemonServiceRuntime(baseRoot: source)

        await #expect(throws: ServiceError.self) {
            try await runtime.migrateDataRoot(
                DaemonDataRootMigrationPayload(
                    targetRoot: destination.target,
                    targetUserIdentifier: destination.context.userIdentifier
                ),
                client: destination.client,
                resolvedClientContext: destination.context,
                privateMigrationRoot: destination.privateMigrationRoot,
                normalizedDatabaseHook: { url, sourceDatabase in
                    guard sourceDatabase == "State/service-events.sqlite3" else { return }
                    try replaceWithEmptySQLiteDatabase(at: url)
                }
            )
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
    }

    @Test("service-event migration authority never creates an expected-v1 file")
    func serviceEventMigrationAuthorityRequiresExistingFile() async throws {
        let source = try makeRoot("missing-service-event-authority")
        let state = source.appendingPathComponent("State", isDirectory: true)
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: false)
        let missing = state.appendingPathComponent("service-events.sqlite3")
        defer { try? FileManager.default.removeItem(at: source) }

        await #expect(throws: ServiceError.self) {
            try await ServiceEventJournal(databaseURL: missing)
                .validateDataRootMigrationAuthority(expectedUserVersion: 1)
        }
        #expect(!FileManager.default.fileExists(atPath: missing.path))
    }

    @Test("management migration rejects same-name columns without operational constraints")
    func migrationRejectsManagementLookalikeSchema() async throws {
        let source = try makeRoot("management-lookalike-source")
        try createMalformedManagementDatabase(
            at: source.appendingPathComponent("State/management.sqlite3")
        )
        let destination = try makeDestination("management-lookalike")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }

        await #expect(throws: ServiceError.self) {
            try await migrate(
                runtime: DaemonServiceRuntime(baseRoot: source),
                destination: destination
            )
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
    }

    @Test("service-event migration rejects same-name columns without sequence authority")
    func migrationRejectsServiceEventLookalikeSchema() async throws {
        let source = try makeRoot("service-event-lookalike-source")
        try createMalformedServiceEventDatabase(
            at: source.appendingPathComponent("State/service-events.sqlite3")
        )
        let destination = try makeDestination("service-event-lookalike")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }

        await #expect(throws: ServiceError.self) {
            try await migrate(
                runtime: DaemonServiceRuntime(baseRoot: source),
                destination: destination
            )
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
    }

    @Test("helper-private SQLite authority ignores a renamed and symlink-replaced client staging path")
    func migrationSQLiteAuthorityNeverUsesClientStagingPath() async throws {
        let source = try makeRoot("private-sqlite-source")
        try await seedLegacyCatalog(at: source, value: "descriptor-authority", persistentWAL: false)
        let destination = try makeDestination("private-sqlite")
        let canonicalParent = destination.target.deletingLastPathComponent()
        let retainedStaging = canonicalParent.appendingPathComponent(
            ".retained-client-staging",
            isDirectory: true
        )
        let attackerRoot = try makeRoot("private-sqlite-attacker")
        let attackerScratch = attackerRoot.appendingPathComponent("Scratch", isDirectory: true)
        let attackerAuthority = attackerScratch.appendingPathComponent(
            "database-0.authority.sqlite3"
        )
        try await seedSQLiteDatabase(
            at: attackerAuthority,
            role: .management,
            value: "attacker-controlled-role",
            persistentWAL: false
        )
        let attackerBytes = try Data(contentsOf: attackerAuthority)
        let attackerEntriesBefore = try FileManager.default.contentsOfDirectory(
            atPath: attackerScratch.path
        ).sorted()
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
            try? FileManager.default.removeItem(at: attackerRoot)
        }

        let result = try await DaemonServiceRuntime(baseRoot: source).migrateDataRoot(
            DaemonDataRootMigrationPayload(
                targetRoot: destination.target,
                targetUserIdentifier: destination.context.userIdentifier
            ),
            client: destination.client,
            resolvedClientContext: destination.context,
            privateMigrationRoot: destination.privateMigrationRoot,
            normalizedDatabaseHook: { _, sourceDatabase in
                guard sourceDatabase == "catalog.sqlite3" else { return }
                let stagingNames = try FileManager.default.contentsOfDirectory(
                    atPath: canonicalParent.path
                ).filter { $0.hasPrefix(".PXEase.migration-") }
                guard stagingNames.count == 1, let stagingName = stagingNames.first else {
                    throw MigrationFixtureError(
                        description: "could not locate the client-controlled staging root"
                    )
                }
                let stagingURL = canonicalParent.appendingPathComponent(stagingName)
                try FileManager.default.moveItem(at: stagingURL, to: retainedStaging)
                try FileManager.default.createSymbolicLink(
                    at: stagingURL,
                    withDestinationURL: attackerRoot
                )
            },
            afterSQLiteAuthorityHook: {
                let stagingNames = try FileManager.default.contentsOfDirectory(
                    atPath: canonicalParent.path
                ).filter { $0.hasPrefix(".PXEase.migration-") }
                guard stagingNames.count == 1, let stagingName = stagingNames.first else {
                    throw MigrationFixtureError(
                        description: "the substituted client staging path disappeared"
                    )
                }
                let stagingURL = canonicalParent.appendingPathComponent(stagingName)
                let bytesAfterAuthority = try Data(contentsOf: attackerAuthority)
                let attackerEntries = try FileManager.default.contentsOfDirectory(
                    atPath: attackerScratch.path
                ).sorted()
                try FileManager.default.removeItem(at: stagingURL)
                try FileManager.default.moveItem(at: retainedStaging, to: stagingURL)
                guard bytesAfterAuthority == attackerBytes,
                      attackerEntries == attackerEntriesBefore else {
                    throw MigrationFixtureError(
                        description: "SQLite authority followed the client-substituted staging path"
                    )
                }
            }
        )

        #expect(result.copiedFiles == ["Library/catalog.sqlite3"])
        #expect(try scalarText(
            "SELECT revision FROM catalog_metadata WHERE singleton = 1",
            at: destination.target.appendingPathComponent("Library/catalog.sqlite3")
        ) == String(catalogFixtureRevision(for: "descriptor-authority")))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
        #expect(try privateMigrationWorkspaceEntries(for: destination).isEmpty)
    }

    @Test("canonical management DDL rejects constraints impersonated by string literals")
    func migrationRejectsManagementDDLImpersonation() async throws {
        let source = try makeRoot("management-ddl-impersonation-source")
        try createCommentImpersonatingManagementDatabase(
            at: source.appendingPathComponent("State/management.sqlite3")
        )
        let destination = try makeDestination("management-ddl-impersonation")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }

        await #expect(throws: ServiceError.self) {
            try await migrate(
                runtime: DaemonServiceRuntime(baseRoot: source),
                destination: destination
            )
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
        #expect(try privateMigrationWorkspaceEntries(for: destination).isEmpty)
    }

    @Test("canonical service-event DDL rejects constraints impersonated by string literals")
    func migrationRejectsServiceEventDDLImpersonation() async throws {
        let source = try makeRoot("event-ddl-impersonation-source")
        try createCommentImpersonatingServiceEventDatabase(
            at: source.appendingPathComponent("State/service-events.sqlite3")
        )
        let destination = try makeDestination("event-ddl-impersonation")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }

        await #expect(throws: ServiceError.self) {
            try await migrate(
                runtime: DaemonServiceRuntime(baseRoot: source),
                destination: destination
            )
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
        #expect(try privateMigrationWorkspaceEntries(for: destination).isEmpty)
    }

    @Test("migration rejects destructive triggers and extra or partial indexes")
    func migrationRejectsUnexpectedOperationalSchemaObjects() async throws {
        try await expectUnexpectedSchemaObjectRejected(
            name: "management-destructive-trigger",
            role: .management,
            mutationSQL: """
            CREATE TRIGGER destructive_audit
            AFTER INSERT ON privileged_operation_audit
            BEGIN
                DELETE FROM privileged_operation_audit WHERE sequence = NEW.sequence;
            END;
            """
        )
        try await expectUnexpectedSchemaObjectRejected(
            name: "management-partial-index",
            role: .management,
            mutationSQL: """
            CREATE UNIQUE INDEX unexpected_partial_audit
            ON privileged_operation_audit(target)
            WHERE decision = 'allowed';
            """
        )
        try await expectUnexpectedSchemaObjectRejected(
            name: "event-destructive-trigger",
            role: .serviceEvents,
            mutationSQL: """
            CREATE TRIGGER destructive_event
            AFTER INSERT ON service_event
            BEGIN
                DELETE FROM service_event WHERE sequence = NEW.sequence;
            END;
            """
        )
        try await expectUnexpectedSchemaObjectRejected(
            name: "event-partial-index",
            role: .serviceEvents,
            mutationSQL: """
            CREATE UNIQUE INDEX unexpected_partial_event
            ON service_event(timestamp)
            WHERE sequence > 0;
            """
        )
    }

    @Test("migration rejects malformed sqlite_sequence authority in both durable stores")
    func migrationRejectsMalformedSequenceAuthority() async throws {
        for (roleName, role, expectedName) in [
            ("management", SQLiteFixtureRole.management, "privileged_operation_audit"),
            ("event", SQLiteFixtureRole.serviceEvents, "service_event"),
        ] {
            try await expectSequenceAuthorityRejected(
                name: "\(roleName)-sequence-null-name",
                role: role,
                mutationSQL: "UPDATE sqlite_sequence SET name = NULL WHERE name = '\(expectedName)';"
            )
            try await expectSequenceAuthorityRejected(
                name: "\(roleName)-sequence-zero",
                role: role,
                mutationSQL: "UPDATE sqlite_sequence SET seq = 0 WHERE name = '\(expectedName)';"
            )
            try await expectSequenceAuthorityRejected(
                name: "\(roleName)-sequence-missing",
                role: role,
                mutationSQL: "DELETE FROM sqlite_sequence WHERE name = '\(expectedName)';"
            )
            try await expectSequenceAuthorityRejected(
                name: "\(roleName)-sequence-stale",
                role: role,
                mutationSQL: "UPDATE sqlite_sequence SET seq = 1 WHERE name = '\(expectedName)';"
            )
            try await expectSequenceAuthorityRejected(
                name: "\(roleName)-sequence-extra",
                role: role,
                mutationSQL: "INSERT INTO sqlite_sequence(name, seq) VALUES('unexpected_sequence', 1);"
            )
        }
    }

    @Test("catalog v23 rejects every additive or malformed operational schema object")
    func migrationRejectsUnexpectedCatalogSchemaInventory() async throws {
        try await expectUnexpectedCatalogSchemaRejected(
            name: "catalog-destructive-trigger",
            mutationSQL: """
            CREATE TRIGGER unexpected_catalog_delete
            AFTER INSERT ON canonical_image
            BEGIN
                DELETE FROM canonical_image WHERE id = NEW.id;
            END;
            """
        )
        try await expectUnexpectedCatalogSchemaRejected(
            name: "catalog-partial-index",
            mutationSQL: """
            CREATE UNIQUE INDEX unexpected_catalog_partial
            ON canonical_image(display_name)
            WHERE state = 'ready';
            """
        )
        try await expectUnexpectedCatalogSchemaRejected(
            name: "catalog-token-framing-unit-separator",
            mutationSQL: """
            PRAGMA foreign_keys = OFF;
            ALTER TABLE image_observed_firmware
                RENAME TO image_observed_firmware_original;
            CREATE TABLE image_observed_firmware (
                canonical_image_id TEXT NOT NULL,
                firmware TEXT NOT NULL CHECK (
                    firmware IN ('bios\u{001F},\u{001F}string:uefiX64')
                ),
                PRIMARY KEY(canonical_image_id, firmware),
                FOREIGN KEY(canonical_image_id)
                    REFERENCES canonical_image(id) ON DELETE CASCADE
            ) WITHOUT ROWID;
            DROP TABLE image_observed_firmware_original;
            """
        )
        try await expectUnexpectedCatalogSchemaRejected(
            name: "catalog-view",
            mutationSQL: "CREATE VIEW unexpected_catalog_view AS SELECT id FROM canonical_image;"
        )
        try await expectUnexpectedCatalogSchemaRejected(
            name: "catalog-table",
            mutationSQL: "CREATE TABLE unexpected_catalog_table(id INTEGER PRIMARY KEY AUTOINCREMENT);"
        )
        try await expectUnexpectedCatalogSchemaRejected(
            name: "catalog-missing-index",
            mutationSQL: "DROP INDEX canonical_image_content_sha256;"
        )
        try await expectUnexpectedCatalogSchemaRejected(
            name: "catalog-wrong-foreign-key",
            mutationSQL: """
            PRAGMA foreign_keys = OFF;
            ALTER TABLE image_firmware RENAME TO image_firmware_original;
            CREATE TABLE image_firmware (
                canonical_image_id TEXT NOT NULL,
                firmware TEXT NOT NULL CHECK (firmware IN ('bios', 'uefiX64')),
                PRIMARY KEY(canonical_image_id, firmware),
                FOREIGN KEY(canonical_image_id) REFERENCES canonical_image(id) ON DELETE SET NULL
            ) WITHOUT ROWID;
            DROP TABLE image_firmware_original;
            """
        )
    }

    @Test("published migration remains client-inaccessible until final descriptor exposure")
    func migrationDefersTopLevelOwnershipExposure() async throws {
        let source = try makeRoot("deferred-exposure-source")
        try await seedLegacyCatalog(at: source, persistentWAL: false)
        let destination = try makeDestination("deferred-exposure")
        let oracleUser = destination.context.userIdentifier == UInt32.max
            ? destination.context.userIdentifier - 1
            : destination.context.userIdentifier + 1
        let oracleGroup = destination.context.primaryGroupIdentifier == UInt32.max
            ? destination.context.primaryGroupIdentifier - 1
            : destination.context.primaryGroupIdentifier + 1
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }

        let result = try await DaemonServiceRuntime(baseRoot: source).migrateDataRoot(
            DaemonDataRootMigrationPayload(
                targetRoot: destination.target,
                targetUserIdentifier: destination.context.userIdentifier
            ),
            client: destination.client,
            resolvedClientContext: destination.context,
            privateMigrationRoot: destination.privateMigrationRoot,
            beforeFinalExposureHook: { publishedURL, authority in
                var metadata = stat()
                #expect(lstat(publishedURL.path, &metadata) == 0)
                #expect(metadata.st_uid == geteuid())
                #expect(metadata.st_gid == getegid())
                #expect(metadata.st_mode & mode_t(0o7777) == mode_t(0o700))
                #expect(authority.helperUserIdentifier == UInt32(geteuid()))
                #expect(authority.clientUserIdentifier == oracleUser)
                #expect(!authority.clientCanTraverse)
                #expect(!authority.clientCanMutate)
            },
            accessOracleClientIdentity: (
                userIdentifier: oracleUser,
                groupIdentifier: oracleGroup
            )
        )

        #expect(result.copiedFiles == ["Library/catalog.sqlite3"])
        var publishedMetadata = stat()
        #expect(lstat(destination.target.path, &publishedMetadata) == 0)
        #expect(publishedMetadata.st_uid == destination.context.userIdentifier)
        #expect(publishedMetadata.st_gid == destination.context.primaryGroupIdentifier)
        #expect(publishedMetadata.st_mode & mode_t(0o7777) == mode_t(0o700))
    }

    @Test("final exposure rehash rejects a staged database mutation")
    func migrationRejectsPreExposureDatabaseMutation() async throws {
        let source = try makeRoot("pre-exposure-mutation-source")
        try await seedLegacyCatalog(at: source, persistentWAL: false)
        let destination = try makeDestination("pre-exposure-mutation")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }

        await #expect(throws: ServiceError.self) {
            try await DaemonServiceRuntime(baseRoot: source).migrateDataRoot(
                DaemonDataRootMigrationPayload(
                    targetRoot: destination.target,
                    targetUserIdentifier: destination.context.userIdentifier
                ),
                client: destination.client,
                resolvedClientContext: destination.context,
                privateMigrationRoot: destination.privateMigrationRoot,
                beforeFinalExposureHook: { publishedURL, _ in
                    let catalog = publishedURL.appendingPathComponent("Library/catalog.sqlite3")
                    let descriptor = Darwin.open(
                        catalog.path,
                        O_WRONLY | O_CLOEXEC | O_NOFOLLOW
                    )
                    guard descriptor >= 0 else {
                        throw MigrationFixtureError(
                            description: "could not open the staged catalog mutation fixture"
                        )
                    }
                    defer { Darwin.close(descriptor) }
                    let byte = [UInt8](repeating: 0x41, count: 1)
                    guard lseek(descriptor, 128, SEEK_SET) == 128,
                          byte.withUnsafeBytes({
                              Darwin.write(descriptor, $0.baseAddress, $0.count)
                          }) == 1,
                          fsync(descriptor) == 0 else {
                        throw MigrationFixtureError(
                            description: "could not mutate the staged catalog fixture"
                        )
                    }
                }
            )
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
    }

    @Test("final exposure byte comparison rejects a staged receipt mutation")
    func migrationRejectsPreExposureReceiptMutation() async throws {
        let source = try makeRoot("pre-exposure-receipt-mutation-source")
        try await seedLegacyCatalog(at: source, persistentWAL: false)
        let destination = try makeDestination("pre-exposure-receipt-mutation")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }

        await #expect(throws: ServiceError.self) {
            try await DaemonServiceRuntime(baseRoot: source).migrateDataRoot(
                DaemonDataRootMigrationPayload(
                    targetRoot: destination.target,
                    targetUserIdentifier: destination.context.userIdentifier
                ),
                client: destination.client,
                resolvedClientContext: destination.context,
                privateMigrationRoot: destination.privateMigrationRoot,
                beforeFinalExposureHook: { publishedURL, _ in
                    let receipt = publishedURL.appendingPathComponent(
                        "State/data-root-migration.json"
                    )
                    let descriptor = Darwin.open(
                        receipt.path,
                        O_WRONLY | O_CLOEXEC | O_NOFOLLOW
                    )
                    guard descriptor >= 0 else {
                        throw MigrationFixtureError(
                            description: "could not open the staged receipt mutation fixture"
                        )
                    }
                    defer { Darwin.close(descriptor) }
                    let byte = [UInt8](repeating: 0x5b, count: 1)
                    guard byte.withUnsafeBytes({
                        Darwin.pwrite(descriptor, $0.baseAddress, $0.count, 0)
                    }) == 1,
                    fsync(descriptor) == 0 else {
                        throw MigrationFixtureError(
                            description: "could not mutate the staged receipt fixture"
                        )
                    }
                }
            )
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
        #expect(try privateMigrationWorkspaceEntries(for: destination).isEmpty)
    }

    @Test("a published helper-owned crash tree is revalidated and exposed on retry")
    func migrationRecoversPublishedPreExposureCrash() async throws {
        let source = try makeRoot("published-crash-source")
        try await seedLegacyCatalog(at: source, persistentWAL: false)
        let destination = try makeDestination("published-crash")
        let runtime = DaemonServiceRuntime(baseRoot: source)
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }

        await #expect(throws: Error.self) {
            try await runtime.migrateDataRoot(
                DaemonDataRootMigrationPayload(
                    targetRoot: destination.target,
                    targetUserIdentifier: destination.context.userIdentifier
                ),
                client: destination.client,
                resolvedClientContext: destination.context,
                privateMigrationRoot: destination.privateMigrationRoot,
                simulatePublishedCrashBeforeExposure: true
            )
        }
        #expect(FileManager.default.fileExists(atPath: destination.target.path))

        let recovered = try await runtime.migrateDataRoot(
            DaemonDataRootMigrationPayload(
                targetRoot: destination.target,
                targetUserIdentifier: destination.context.userIdentifier
            ),
            client: destination.client,
            resolvedClientContext: destination.context,
            privateMigrationRoot: destination.privateMigrationRoot,
            recoverSameIdentityPublishedRoot: true
        )
        #expect(recovered.copiedFiles == ["Library/catalog.sqlite3"])
        #expect(try scalarText(
            "PRAGMA integrity_check",
            at: destination.target.appendingPathComponent("Library/catalog.sqlite3")
        ) == "ok")
        #expect(try privateMigrationWorkspaceEntries(for: destination).isEmpty)
    }

    @Test("migration reaps a validated helper-private crash workspace")
    func migrationReapsPrivateCrashWorkspace() async throws {
        let source = try makeRoot("private-crash-source")
        try await seedLegacyCatalog(at: source, persistentWAL: false)
        let destination = try makeDestination("private-crash")
        let stale = destination.privateMigrationRoot.appendingPathComponent(
            ".migration-\(UUID().uuidString.lowercased())",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: stale, withIntermediateDirectories: false)
        #expect(chmod(stale.path, mode_t(0o700)) == 0)
        let artifact = stale.appendingPathComponent("database-0.sqlite3-journal")
        try Data("stale-private-journal".utf8).write(to: artifact)
        #expect(chmod(artifact.path, mode_t(0o600)) == 0)
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }

        let result = try await migrate(
            runtime: DaemonServiceRuntime(baseRoot: source),
            destination: destination
        )
        #expect(result.copiedFiles == ["Library/catalog.sqlite3"])
        #expect(try privateMigrationWorkspaceEntries(for: destination).isEmpty)
    }

    @Test("migration rejects an unsealed injected private workspace root")
    func migrationRejectsUnsafePrivateWorkspaceRoot() async throws {
        let source = try makeRoot("unsafe-private-root-source")
        try await seedLegacyCatalog(at: source, persistentWAL: false)
        let destination = try makeDestination("unsafe-private-root")
        #expect(chmod(destination.privateMigrationRoot.path, mode_t(0o755)) == 0)
        defer {
            _ = chmod(destination.privateMigrationRoot.path, mode_t(0o700))
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }

        await #expect(throws: ServiceError.self) {
            try await migrate(
                runtime: DaemonServiceRuntime(baseRoot: source),
                destination: destination
            )
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
        #expect(try privateMigrationWorkspaceEntries(for: destination).isEmpty)
    }

    @Test("unsafe late SQLite peers do not leak earlier source descriptors across retries")
    func migrationClosesLocallyOpenedDescriptorsOnPeerFailure() async throws {
        let source = try makeRoot("unsafe-peer-descriptor-source")
        try await seedLegacyCatalog(at: source, persistentWAL: false)
        let catalog = source.appendingPathComponent("catalog.sqlite3")
        try FileManager.default.createSymbolicLink(
            at: URL(fileURLWithPath: catalog.path + "-wal"),
            withDestinationURL: catalog
        )
        let destination = try makeDestination("unsafe-peer-descriptor")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }
        let runtime = DaemonServiceRuntime(baseRoot: source)
        let exactSourcePath = source.standardizedFileURL.path

        func hasOpenSourceDescriptor() throws -> Bool {
            try processOpenVnodePaths().contains {
                $0 == exactSourcePath || $0.hasPrefix(exactSourcePath + "/")
            }
        }

        #expect(try !hasOpenSourceDescriptor())

        for _ in 0..<32 {
            await #expect(throws: ServiceError.self) {
                try await migrate(runtime: runtime, destination: destination)
            }
        }

        #expect(try !hasOpenSourceDescriptor())
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
    }

    @Test("migration rejects a live SQLite reader")
    func migrationRejectsLiveSQLiteReader() async throws {
        let source = try makeRoot("reader-source")
        try await seedLegacyCatalog(at: source, persistentWAL: false)
        let sourceDatabase = source.appendingPathComponent("catalog.sqlite3")
        let session = try await startLiveSQLiteSession(
            at: sourceDatabase,
            sql: "BEGIN; SELECT count(*) FROM catalog_metadata;"
        )
        defer {
            if !session.stop() {
                Issue.record("Live SQLite reader fixture did not terminate")
            }
        }
        let destination = try makeDestination("reader")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }
        do {
            _ = try await migrate(
                runtime: DaemonServiceRuntime(baseRoot: source),
                destination: destination
            )
            Issue.record("A live SQLite reader was accepted")
        } catch let error as ServiceError {
            #expect(error == .busy(retryAfterMilliseconds: 500))
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
    }

    @Test("migration rejects a live SQLite WAL writer")
    func migrationRejectsLiveSQLiteWriter() async throws {
        let source = try makeRoot("writer-source")
        try await seedLegacyCatalog(at: source)
        let sourceDatabase = source.appendingPathComponent("catalog.sqlite3")
        let session = try await startLiveSQLiteSession(
            at: sourceDatabase,
            sql: "PRAGMA journal_mode=WAL; BEGIN IMMEDIATE; UPDATE catalog_metadata SET updated_at = updated_at + 1 WHERE singleton = 1;"
        )
        defer {
            if !session.stop() {
                Issue.record("Live SQLite writer fixture did not terminate")
            }
        }
        let destination = try makeDestination("writer")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }
        do {
            _ = try await migrate(
                runtime: DaemonServiceRuntime(baseRoot: source),
                destination: destination
            )
            Issue.record("A live SQLite writer was accepted")
        } catch let error as ServiceError {
            #expect(error == .busy(retryAfterMilliseconds: 500))
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
    }

    @Test("live SQLite fixture teardown is bounded when graceful stdin is ignored")
    func liveSQLiteFixtureTeardownIsBounded() throws {
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        let termination = DispatchSemaphore(value: 0)
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c",
            "printf 'ready\\n'; while :; do read ignored || :; done",
        ]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { _ in termination.signal() }
        try process.run()

        let session = LiveSQLiteSession(
            process: process,
            input: input,
            termination: termination
        )
        let readiness = try output.fileHandleForReading.read(upToCount: 6)
        #expect(readiness == Data("ready\n".utf8))
        let clock = ContinuousClock()
        let started = clock.now
        #expect(session.stop())
        #expect(started.duration(to: clock.now) < .seconds(4))
        #expect(!process.isRunning)
        #expect(process.terminationReason == .uncaughtSignal)
        #expect(process.terminationStatus == SIGTERM)
    }

    @Test("same-process concurrent migration is single-flight and retains source lock authority")
    func migrationIsSingleFlightWithinRuntime() async throws {
        let source = try makeRoot("single-flight-source")
        try await seedLegacyCatalog(
            at: source,
            payloadByteCount: (1 << 20) * 3,
            persistentWAL: false
        )
        let sourceDatabase = source.appendingPathComponent("catalog.sqlite3")
        let destination = try makeDestination("single-flight")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }
        let runtime = DaemonServiceRuntime(baseRoot: source)
        let gate = MigrationGate()
        let first = Task {
            try await runtime.migrateDataRoot(
                DaemonDataRootMigrationPayload(
                    targetRoot: destination.target,
                    targetUserIdentifier: destination.context.userIdentifier
                ),
                client: destination.client,
                resolvedClientContext: destination.context,
                privateMigrationRoot: destination.privateMigrationRoot,
                copyChunkHook: { _ in await gate.pause() }
            )
        }

        await gate.waitUntilPaused()
        do {
            _ = try await migrate(runtime: runtime, destination: destination)
            Issue.record("A reentrant same-process migration entered a second transaction")
        } catch let error as ServiceError {
            #expect(error == .busy(retryAfterMilliseconds: 500))
        }
        let lockSurvivedDuplicateAdmission =
            (try? externalSQLiteWriterIsBlocked(at: sourceDatabase)) ?? false
        await gate.release()

        let result = try await first.value
        #expect(lockSurvivedDuplicateAdmission)
        #expect(result.copiedFiles == ["Library/catalog.sqlite3"])
        #expect(FileManager.default.fileExists(
            atPath: destination.target.appendingPathComponent(
                "State/data-root-migration.json"
            ).path
        ))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
        #expect(try !externalSQLiteWriterIsBlocked(at: sourceDatabase))
    }

    @Test("migration rejects an extended source ACL grant")
    func migrationRejectsSourceACLGrant() async throws {
        let source = try makeRoot("allow-acl-source")
        try await seedLegacyCatalog(at: source)
        try addACL(
            "everyone allow read",
            to: source.appendingPathComponent("catalog.sqlite3")
        )
        let destination = try makeDestination("allow-acl")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }
        await #expect(throws: ServiceError.self) {
            try await migrate(
                runtime: DaemonServiceRuntime(baseRoot: source),
                destination: destination
            )
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
    }

    @Test("mid-copy cancellation rolls back the exclusive destination")
    func migrationCancellationRollsBack() async throws {
        let source = try makeRoot("cancel-source")
        try await seedLegacyCatalog(at: source)
        let destination = try makeDestination("cancel")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }
        let runtime = DaemonServiceRuntime(baseRoot: source)
        let gate = MigrationGate()
        let task = Task {
            try await runtime.migrateDataRoot(
                DaemonDataRootMigrationPayload(
                    targetRoot: destination.target,
                    targetUserIdentifier: destination.context.userIdentifier
                ),
                client: destination.client,
                resolvedClientContext: destination.context,
                privateMigrationRoot: destination.privateMigrationRoot,
                copyChunkHook: { _ in
                    await gate.pause()
                }
            )
        }

        await gate.waitUntilPaused()
        task.cancel()
        await gate.release()
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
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
        try await seedLegacyCatalog(
            at: source,
            value: "descriptor-pinned",
            payloadByteCount: (1 << 20) * 3
        )
        try await seedLegacyCatalog(
            at: replacement,
            value: "replacement",
            payloadByteCount: (1 << 20) * 3
        )
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: retainedSource)
            try? FileManager.default.removeItem(at: replacement)
            try? FileManager.default.removeItem(at: destination.home)
        }

        let runtime = DaemonServiceRuntime(baseRoot: source)
        let gate = MigrationGate()
        let task = Task {
            try await runtime.migrateDataRoot(
                DaemonDataRootMigrationPayload(
                    targetRoot: destination.target,
                    targetUserIdentifier: destination.context.userIdentifier
                ),
                client: destination.client,
                resolvedClientContext: destination.context,
                privateMigrationRoot: destination.privateMigrationRoot,
                copyChunkHook: { _ in
                    await gate.pause()
                }
            )
        }

        await gate.waitUntilPaused()
        try FileManager.default.moveItem(at: source, to: retainedSource)
        try FileManager.default.createSymbolicLink(
            at: source,
            withDestinationURL: replacement
        )
        await gate.release()

        let result = try await task.value
        #expect(result.copiedFiles == ["Library/catalog.sqlite3"])
        let copied = destination.target.appendingPathComponent(
            "Library/catalog.sqlite3"
        )
        #expect(try scalarText(
            "SELECT revision FROM catalog_metadata WHERE singleton = 1",
            at: copied
        ) == String(catalogFixtureRevision(for: "descriptor-pinned")))
    }

    @Test("same-size source mutation aborts and rolls back the transaction")
    func migrationSourceMutationRollsBack() async throws {
        let source = try makeRoot("source-mutation")
        let changedRoot = try makeRoot("source-mutation-replacement")
        let destination = try makeDestination("source-mutation")
        let catalog = source.appendingPathComponent("catalog.sqlite3")
        let changedCatalog = changedRoot.appendingPathComponent("catalog.sqlite3")
        try await seedLegacyCatalog(
            at: source,
            value: "original",
            payloadByteCount: (1 << 20) * 3,
            persistentWAL: false
        )
        try await seedSQLiteDatabase(
            at: changedCatalog,
            role: .catalog,
            value: "modified",
            payloadByteCount: (1 << 20) * 3,
            persistentWAL: false
        )
        let originalData = try Data(contentsOf: catalog)
        let changedData = try Data(contentsOf: changedCatalog)
        #expect(changedData.count == originalData.count)
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: changedRoot)
            try? FileManager.default.removeItem(at: destination.home)
        }

        let runtime = DaemonServiceRuntime(baseRoot: source)
        let gate = MigrationGate()
        let task = Task {
            try await runtime.migrateDataRoot(
                DaemonDataRootMigrationPayload(
                    targetRoot: destination.target,
                    targetUserIdentifier: destination.context.userIdentifier
                ),
                client: destination.client,
                resolvedClientContext: destination.context,
                privateMigrationRoot: destination.privateMigrationRoot,
                copyChunkHook: { _ in
                    await gate.pause()
                }
            )
        }

        await gate.waitUntilPaused()
        try changedData.write(to: catalog)
        await gate.release()
        await #expect(throws: ServiceError.self) {
            try await task.value
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
    }

    @Test("destination parent replacement before marker creation rolls back the pinned transaction")
    func migrationRebindsDestinationParentBeforeMarker() async throws {
        let source = try makeRoot("marker-parent-swap-source")
        try await seedLegacyCatalog(at: source, persistentWAL: false)
        let destination = try makeDestination("marker-parent-swap")
        let canonicalParent = destination.target.deletingLastPathComponent()
        let retainedParent = canonicalParent.deletingLastPathComponent()
            .appendingPathComponent(
                "Application Support.retained-\(UUID().uuidString)",
                isDirectory: true
            )
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }
        let runtime = DaemonServiceRuntime(baseRoot: source)
        let gate = MigrationGate()
        let task = Task {
            try await runtime.migrateDataRoot(
                DaemonDataRootMigrationPayload(
                    targetRoot: destination.target,
                    targetUserIdentifier: destination.context.userIdentifier
                ),
                client: destination.client,
                resolvedClientContext: destination.context,
                privateMigrationRoot: destination.privateMigrationRoot,
                beforeMarkerHook: { await gate.pause() }
            )
        }

        await gate.waitUntilPaused()
        try FileManager.default.moveItem(at: canonicalParent, to: retainedParent)
        try FileManager.default.createDirectory(
            at: canonicalParent,
            withIntermediateDirectories: false
        )
        await gate.release()

        await #expect(throws: ServiceError.self) {
            try await task.value
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(!FileManager.default.fileExists(
            atPath: retainedParent.appendingPathComponent("PXEase").path
        ))
        #expect(try hiddenStagingEntries(in: canonicalParent).isEmpty)
        #expect(try hiddenStagingEntries(in: retainedParent).isEmpty)
    }

    @Test("destination parent replacement after publication rebind is detected and rolled back")
    func migrationRechecksCanonicalParentAfterPublication() async throws {
        let source = try makeRoot("publication-parent-swap-source")
        try await seedLegacyCatalog(at: source, persistentWAL: false)
        let destination = try makeDestination("publication-parent-swap")
        let canonicalParent = destination.target.deletingLastPathComponent()
        let retainedParent = canonicalParent.deletingLastPathComponent()
            .appendingPathComponent(
                "Application Support.retained-\(UUID().uuidString)",
                isDirectory: true
            )
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination.home)
        }
        let runtime = DaemonServiceRuntime(baseRoot: source)
        let gate = MigrationGate()
        let task = Task {
            try await runtime.migrateDataRoot(
                DaemonDataRootMigrationPayload(
                    targetRoot: destination.target,
                    targetUserIdentifier: destination.context.userIdentifier
                ),
                client: destination.client,
                resolvedClientContext: destination.context,
                privateMigrationRoot: destination.privateMigrationRoot,
                afterPublicationParentRebindHook: { await gate.pause() }
            )
        }

        await gate.waitUntilPaused()
        try FileManager.default.moveItem(at: canonicalParent, to: retainedParent)
        try FileManager.default.createDirectory(
            at: canonicalParent,
            withIntermediateDirectories: false
        )
        await gate.release()

        await #expect(throws: ServiceError.self) {
            try await task.value
        }
        #expect(!FileManager.default.fileExists(atPath: destination.target.path))
        #expect(!FileManager.default.fileExists(
            atPath: retainedParent.appendingPathComponent("PXEase").path
        ))
        #expect(try hiddenStagingEntries(in: canonicalParent).isEmpty)
        #expect(try hiddenStagingEntries(in: retainedParent).isEmpty)
    }

    @Test("migration refuses populated targets before copying any file")
    func migrationRefusesPopulatedTargetWithoutPartialCopy() async throws {
        let source = try makeRoot("populated-source")
        try await seedLegacyCatalog(at: source)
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
        try await seedLegacyCatalog(at: source)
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
        try await seedLegacyCatalog(at: source)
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
        try await seedLegacyCatalog(at: source)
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
        let catalog = destination.target.appendingPathComponent("Library/catalog.sqlite3")
        for url in [marker, catalog] {
            var metadata = stat()
            #expect(lstat(url.path, &metadata) == 0)
            #expect(metadata.st_uid == destination.context.userIdentifier)
            #expect(metadata.st_gid == destination.context.primaryGroupIdentifier)
            #expect(metadata.st_mode & mode_t(0o7777) == mode_t(0o600))
            #expect(!targetHasExtendedACL(url))
        }
    }
}
