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
    private var released = false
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

    private struct MigrationFixtureError: Error, CustomStringConvertible {
        let description: String
    }

    private final class LiveSQLiteSession: @unchecked Sendable {
        let process: Process
        let input: Pipe

        init(process: Process, input: Pipe) {
            self.process = process
            self.input = input
        }

        func stop() {
            if process.isRunning {
                try? input.fileHandleForWriting.write(
                    contentsOf: Data("ROLLBACK;\n.quit\n".utf8)
                )
                try? input.fileHandleForWriting.close()
                process.waitUntilExit()
            }
        }

        deinit { stop() }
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

    private func seedSQLiteDatabase(
        at url: URL,
        value: String,
        payloadByteCount: Int = 0,
        persistentWAL: Bool = false
    ) throws {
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
            throw MigrationFixtureError(description: "could not create SQLite fixture")
        }
        defer { sqlite3_close_v2(database) }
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
        }
        let escaped = value.replacingOccurrences(of: "'", with: "''")
        try executeSQLite(
            """
            PRAGMA user_version=7;
            CREATE TABLE records(id INTEGER PRIMARY KEY, value TEXT NOT NULL, payload BLOB NOT NULL);
            BEGIN IMMEDIATE;
            INSERT INTO records(value, payload) VALUES('\(escaped)', zeroblob(\(payloadByteCount)));
            COMMIT;
            """,
            on: database
        )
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
    ) throws {
        let catalogURL = root.appendingPathComponent("catalog.sqlite3")
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("State", isDirectory: true),
            withIntermediateDirectories: true
        )
        try seedSQLiteDatabase(
            at: catalogURL,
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
        let parent = destination.target.deletingLastPathComponent()
        return try FileManager.default.contentsOfDirectory(atPath: parent.path)
            .filter { $0.hasPrefix(".PXEase.migration-") }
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
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try process.run()
        try input.fileHandleForWriting.write(contentsOf: Data((sql + "\n").utf8))
        let session = LiveSQLiteSession(process: process, input: input)
        for _ in 0..<100 {
            if migrationWriteLockConflicts(at: databaseURL) { return session }
            try await Task.sleep(for: .milliseconds(20))
        }
        session.stop()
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
        try seedLegacyCatalog(at: source)
        let catalogSource = source.appendingPathComponent("catalog.sqlite3")
        try addACL("everyone deny delete", to: catalogSource)
        try setSourceExtendedAttribute(at: catalogSource)
        try seedSQLiteDatabase(
            at: source.appendingPathComponent("State/management.sqlite3"),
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
        #expect(try scalarText("SELECT value FROM records", at: migratedCatalog) == "seed")
        #expect(try scalarText("PRAGMA integrity_check", at: migratedCatalog) == "ok")
        #expect(!FileManager.default.fileExists(atPath: migratedCatalog.path + "-wal"))
        #expect(!FileManager.default.fileExists(atPath: migratedCatalog.path + "-shm"))
        let management = destination.target.appendingPathComponent("State/management.sqlite3")
        #expect(try scalarText("SELECT value FROM records", at: management) == "management")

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

    @Test("a management-only legacy root migrates with a logical fallback digest")
    func migrationSupportsManagementOnlyRoot() async throws {
        let source = try makeRoot("management-only-source")
        try seedSQLiteDatabase(
            at: source.appendingPathComponent("State/management.sqlite3"),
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
            "SELECT value FROM records",
            at: destination.target.appendingPathComponent("State/management.sqlite3")
        ) == "management-only")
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
        try seedLegacyCatalog(at: source)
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

    @Test("migration rejects a live SQLite reader")
    func migrationRejectsLiveSQLiteReader() async throws {
        let source = try makeRoot("reader-source")
        try seedLegacyCatalog(at: source, persistentWAL: false)
        let sourceDatabase = source.appendingPathComponent("catalog.sqlite3")
        let session = try await startLiveSQLiteSession(
            at: sourceDatabase,
            sql: "BEGIN; SELECT count(*) FROM records;"
        )
        defer { session.stop() }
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
        try seedLegacyCatalog(at: source)
        let sourceDatabase = source.appendingPathComponent("catalog.sqlite3")
        let session = try await startLiveSQLiteSession(
            at: sourceDatabase,
            sql: "PRAGMA journal_mode=WAL; BEGIN IMMEDIATE; INSERT INTO records(value, payload) VALUES('live', zeroblob(1));"
        )
        defer { session.stop() }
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

    @Test("migration rejects an extended source ACL grant")
    func migrationRejectsSourceACLGrant() async throws {
        let source = try makeRoot("allow-acl-source")
        try seedLegacyCatalog(at: source)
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
        try seedLegacyCatalog(
            at: source,
            value: "descriptor-pinned",
            payloadByteCount: (1 << 20) * 3
        )
        try seedLegacyCatalog(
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
        let copied = destination.target.appendingPathComponent(
            "Library/catalog.sqlite3"
        )
        #expect(try scalarText("SELECT value FROM records", at: copied) == "descriptor-pinned")
    }

    @Test("same-size source mutation aborts and rolls back the transaction")
    func migrationSourceMutationRollsBack() async throws {
        let source = try makeRoot("source-mutation")
        let changedRoot = try makeRoot("source-mutation-replacement")
        let destination = try makeDestination("source-mutation")
        let catalog = source.appendingPathComponent("catalog.sqlite3")
        let changedCatalog = changedRoot.appendingPathComponent("catalog.sqlite3")
        try seedLegacyCatalog(
            at: source,
            value: "original",
            payloadByteCount: (1 << 20) * 3,
            persistentWAL: false
        )
        try seedSQLiteDatabase(
            at: changedCatalog,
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
        #expect(try hiddenStagingEntries(for: destination).isEmpty)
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
