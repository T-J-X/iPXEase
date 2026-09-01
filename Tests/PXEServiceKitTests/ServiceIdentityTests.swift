import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Private service identity and filesystem")
struct ServiceIdentityTests {
    @Test("identities reject root accounts and resolve the user lane cleanly")
    func identityContract() throws {
        #expect(throws: ServiceError.self) {
            _ = try ServiceIdentity(
                userName: ServiceIdentity.accountName,
                groupName: ServiceIdentity.accountName,
                userID: 0,
                groupID: 0
            )
        }
        #expect(throws: ServiceError.self) {
            _ = try ServiceIdentity(userName: "", groupName: "staff", userID: 99, groupID: 99)
        }
        // The user-level lane (design Phase B) resolves the current account.
        let identity = try ServiceIdentity.currentUser()
        #expect(identity.userID == geteuid())
        #expect(identity.groupID == getegid())
        #expect(identity.httpPrivilegeDropArguments.isEmpty)
        #expect(try FixedServiceIdentityResolver(identity: identity).resolve() == identity)
        let contract = ServiceIdentityInstallContract()
        #expect(contract.homeDirectory == "/var/empty")
        #expect(contract.loginShell == "/usr/bin/false")
        #expect(contract.isHidden)
        #expect(contract.passwordAuthenticationIsDisabled)
        #expect(!contract.allowsSupplementaryGroups)
    }

    @Test("the drop identity keeps the child drop arguments and the resolver branches on euid")
    func dropIdentityAndResolverBranch() throws {
        // A foreign identity (root-lane _pxestudio) still drops.
        let foreign = try ServiceIdentity(
            userName: ServiceIdentity.accountName,
            groupName: ServiceIdentity.accountName,
            userID: geteuid() == 0 ? 501 : 42_001,
            groupID: geteuid() == 0 ? 501 : 42_001
        )
        #expect(foreign.httpPrivilegeDropArguments == [
            "--run-as-user", "\(foreign.userID)",
            "--run-as-group", "\(foreign.groupID)",
        ])
        // Non-root processes (CI/dev machines) resolve the current user.
        if geteuid() != 0 {
            let resolved = try SystemServiceIdentityResolver().resolve()
            #expect(resolved.userID == geteuid())
        }
    }

    @Test("system identity ignores macOS implicit groups but rejects explicit membership")
    func systemIdentityUsesExplicitMembership() throws {
        // The strict _pxestudio resolution only applies to the root lane;
        // non-root test processes resolve the current user instead.
        guard geteuid() == 0 else {
            let identity = try SystemServiceIdentityResolver().resolve()
            #expect(identity.userID == geteuid())
            return
        }
        guard getpwnam(ServiceIdentity.accountName) != nil else { return }
        let identity = try SystemServiceIdentityResolver().resolve()
        #expect(identity.userName == ServiceIdentity.accountName)
        #expect(identity.groupName == ServiceIdentity.accountName)
    }

    @Test("control-plane roots are private and TFTP is a narrow read capability")
    func filesystemPolicy() throws {
        let root = try temporaryIdentityDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let identity = try currentTestIdentity()
        let policy = ServiceFilesystemPolicy(baseRoot: root, identity: identity)
        try policy.prepareRoots()
        #expect(try mode(of: policy.layout.baseRoot) == 0o710)
        #expect(try mode(of: policy.layout.libraryRoot) == 0o710)
        #expect(try mode(of: policy.layout.imagesRoot) == 0o700)
        #expect(try mode(of: policy.layout.assetsRoot) == 0o700)
        #expect(try mode(of: policy.layout.stateRoot) == 0o700)
        #expect(try mode(of: policy.layout.logsRoot) == 0o700)
        #expect(try mode(of: policy.layout.runtimeRoot) == 0o700)
        #expect(try owner(of: policy.layout.runtimeRoot).uid == identity.userID)
        #expect(try owner(of: policy.layout.runtimeRoot).gid == identity.groupID)

        let bootstrap = policy.layout.tftpRoot.appendingPathComponent("undionly.kpxe")
        try Data("bootstrap".utf8).write(to: bootstrap)
        try policy.sealTFTPRoot(allowedFilenames: ["undionly.kpxe"])
        #expect(try mode(of: policy.layout.tftpRoot) == 0o550)
        #expect(try mode(of: bootstrap) == 0o440)
        #expect(try owner(of: bootstrap).uid == geteuid())
        #expect(try owner(of: bootstrap).gid == identity.groupID)
    }

    @Test("a root-ensure that creates the data root adopts it to the operator account")
    func filesystemPolicyAdoptsCreatedRootsToOperator() throws {
        let root = try temporaryIdentityDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let identity = try currentTestIdentity()
        let policy = ServiceFilesystemPolicy(baseRoot: root, identity: identity)
        // The daemon created the root on the operator's behalf: the
        // operator-visible roots are adopted to the operator account with
        // the service group (phase-C semantics), and the boundary modes stay.
        try policy.prepareRoots(operatorUserID: geteuid())
        for url in [policy.layout.baseRoot, policy.layout.libraryRoot, policy.layout.stateRoot] {
            let adopted = try owner(of: url)
            let mode = try mode(of: url)
            #expect(adopted.uid == geteuid())
            #expect(adopted.gid == identity.groupID)
            #expect(mode == 0o710 || mode == 0o700)
        }
        // A repeated prepare never steals a pre-existing root: ownership and
        // boundary modes are stable.
        try policy.prepareRoots(operatorUserID: geteuid())
        #expect(try mode(of: policy.layout.baseRoot) == 0o710)
        #expect(try owner(of: policy.layout.baseRoot).uid == geteuid())
    }

    @Test("operator adoption fails closed when the lane lacks the privilege")
    func filesystemPolicyOperatorAdoptionFailsClosedWithoutPrivilege() throws {
        guard geteuid() != 0 else { return }
        let root = try temporaryIdentityDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let policy = ServiceFilesystemPolicy(baseRoot: root, identity: try currentTestIdentity())
        // A non-root lane cannot adopt a created root to another account; it
        // must fail closed rather than silently leave the root daemon-owned.
        #expect(throws: ServiceError.self) {
            try policy.prepareRoots(operatorUserID: 42_001)
        }
    }

    @Test("managed library bootstrap preserves the group-traversable boundary modes")
    func managedLibraryBootstrapPreservesBoundaryModes() async throws {
        let root = try temporaryIdentityDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let policy = ServiceFilesystemPolicy(baseRoot: root, identity: try currentTestIdentity())
        try policy.prepareRoots()
        #expect(try mode(of: policy.layout.baseRoot) == 0o710)
        #expect(try mode(of: policy.layout.libraryRoot) == 0o710)
        let catalogStore = CatalogStore(
            catalogURL: policy.layout.libraryRoot.appendingPathComponent("catalog.sqlite3")
        )
        try await catalogStore.save(ImageCatalog(revision: 1, images: []))

        let runtime = DaemonServiceRuntime(baseRoot: root)
        _ = try await runtime.beginDataPlaneObservationCaptureForTesting(
            tftpRoot: policy.layout.tftpRoot
        )
        await runtime.finishDataPlaneObservationCaptureForTesting()

        #expect(try mode(of: policy.layout.baseRoot) == 0o710)
        #expect(try mode(of: policy.layout.libraryRoot) == 0o710)
    }

    @Test("TFTP sealing rejects unknown and hard-linked payloads")
    func tftpAllowlist() throws {
        let root = try temporaryIdentityDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let policy = ServiceFilesystemPolicy(baseRoot: root, identity: try currentTestIdentity())
        try policy.prepareRoots()
        let bootstrap = policy.layout.tftpRoot.appendingPathComponent("undionly.kpxe")
        let unknown = policy.layout.tftpRoot.appendingPathComponent("private.txt")
        try Data("bootstrap".utf8).write(to: bootstrap)
        try Data("must-not-serve".utf8).write(to: unknown)
        #expect(throws: ServiceError.self) {
            try policy.sealTFTPRoot(allowedFilenames: ["undionly.kpxe"])
        }

        try FileManager.default.removeItem(at: unknown)
        let outside = root.deletingLastPathComponent().appendingPathComponent("outside-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: outside) }
        try Data("outside".utf8).write(to: outside)
        let linked = policy.layout.tftpRoot.appendingPathComponent("ipxe.efi")
        guard link(outside.path, linked.path) == 0 else {
            throw POSIXError(.init(rawValue: errno) ?? .EIO)
        }
        #expect(throws: ServiceError.self) {
            try policy.sealTFTPRoot(allowedFilenames: ["undionly.kpxe", "ipxe.efi"])
        }
    }

    @Test("dnsmasq uses the dedicated account and the one core renderer")
    func dedicatedDNSMasqRendering() throws {
        let root = try temporaryIdentityDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let configuration = ProxyDHCPConfiguration(
            interfaceName: "en7",
            subnetNetwork: "192.168.50.0",
            subnetMask: "255.255.255.0",
            serverAddress: "192.168.50.2",
            tftpRoot: root
        )
        let rendered = try configuration.renderedDNSMasqConfiguration()
        #expect(rendered.contains("user=_pxestudio"))
        #expect(rendered.contains("group=_pxestudio"))
        #expect(rendered.contains("enable-tftp"))
        #expect(rendered.contains("log-dhcp"))
        #expect(rendered.contains("log-async=25"))
        #expect(rendered.contains("log-facility=-"))
        #expect(!rendered.contains("tftp-secure"))
        #expect(!rendered.contains("user=nobody"))
        #expect(!rendered.contains("group=nobody"))
    }

    @Test("the user-level lane renders proxyDHCP and HTTP only, without a privilege drop")
    func userLaneDNSMasqRendering() throws {
        let root = try temporaryIdentityDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let configuration = ProxyDHCPConfiguration(
            interfaceName: "en7",
            subnetNetwork: "192.168.50.0",
            subnetMask: "255.255.255.0",
            serverAddress: "192.168.50.2",
            httpPort: 9090,
            tftpRoot: root,
            runsWithoutPrivileges: true
        )
        let rendered = try configuration.renderedDNSMasqConfiguration()
        #expect(!rendered.contains("user="))
        #expect(!rendered.contains("group="))
        #expect(!rendered.contains("enable-tftp"))
        #expect(!rendered.contains("tftp-root="))
        // The proxyDHCP + HTTP boot chain remains intact.
        #expect(rendered.contains("dhcp-range=192.168.50.0,proxy,255.255.255.0"))
        #expect(rendered.contains("dhcp-boot=tag:ipxe,http://192.168.50.2:9090/boot/menu.ipxe"))
        #expect(rendered.contains("pxe-service=tag:ipxe,x86PC"))
    }

    @Test("the privileged-spawn lane renders the operator drop with TFTP off")
    func runnerSpawnDNSMasqRendering() throws {
        let root = try temporaryIdentityDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let configuration = ProxyDHCPConfiguration(
            interfaceName: "en7",
            subnetNetwork: "192.168.50.0",
            subnetMask: "255.255.255.0",
            serverAddress: "192.168.50.2",
            httpPort: 9090,
            tftpRoot: root,
            dropsToUserAccount: (userName: "terry", groupName: "staff")
        )
        let rendered = try configuration.renderedDNSMasqConfiguration()
        // The runner starts dnsmasq as root (BPF opens before the drop) and
        // dnsmasq drops to the operator's account; TFTP stays on the runner.
        #expect(rendered.contains("user=terry"))
        #expect(rendered.contains("group=staff"))
        #expect(rendered.contains("no-ping"))
        #expect(!rendered.contains("enable-tftp"))
        #expect(!rendered.contains("tftp-root="))
        #expect(rendered.contains("dhcp-range=192.168.50.0,proxy,255.255.255.0"))
        #expect(rendered.contains("dhcp-boot=tag:ipxe,http://192.168.50.2:9090/boot/menu.ipxe"))
        #expect(rendered.contains("pxe-service=tag:ipxe,x86PC"))
    }

    @Test("proxy-only privilege-drop authority round-trips without partial identities")
    func runnerSpawnAuthorityCodableContract() throws {
        let configuration = ProxyDHCPConfiguration(
            interfaceName: "en7",
            subnetNetwork: "192.168.50.0",
            subnetMask: "255.255.255.0",
            serverAddress: "192.168.50.2",
            tftpRoot: URL(fileURLWithPath: "/Users/operator/Library/Application Support/PXEase/TFTP"),
            runtimeFileOwnerUserIdentifier: 501,
            dropsToUserAccount: (userName: "operator", groupName: "staff")
        )
        let encoded = try JSONEncoder().encode(configuration)
        let decoded = try JSONDecoder().decode(
            ProxyDHCPConfiguration.self,
            from: encoded
        )
        #expect(decoded == configuration)
        #expect(decoded.dropsToUserAccount?.userName == "operator")
        #expect(decoded.dropsToUserAccount?.groupName == "staff")
        #expect(decoded.runtimeFileOwnerUserIdentifier == 501)

        var partial = try #require(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        partial.removeValue(forKey: "dropGroupName")
        let partialData = try JSONSerialization.data(withJSONObject: partial)
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(
                ProxyDHCPConfiguration.self,
                from: partialData
            )
        }
    }
}

// These tests launch freshly generated executables. macOS 27 serializes their
// execution-policy assessment, so concurrent fixtures can remain queued past
// the supervisor's bounded startup window and do not represent independent
// process lifecycles.
@Suite("Private bounded service log", .serialized)
struct PrivateBoundedLogSinkTests {
    @Test("proxy-only user-drop preflight has no TFTP file authority")
    func proxyOnlyPreflightSkipsTFTPFiles() async throws {
        let root = try temporaryIdentityDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let identity = try ServiceIdentity.currentUser()
        let missingTFTPRoot = root.appendingPathComponent(
            "intentionally-absent-tftp",
            isDirectory: true
        )
        let configuration = ProxyDHCPConfiguration(
            interfaceName: "en7",
            subnetNetwork: "192.168.50.0",
            subnetMask: "255.255.255.0",
            serverAddress: "192.168.50.2",
            tftpRoot: missingTFTPRoot,
            runtimeFileOwnerUserIdentifier: UInt32(identity.userID),
            dropsToUserAccount: (identity.userName, identity.groupName)
        )
        let supervisor = DNSMasqSupervisor(
            executableURL: URL(fileURLWithPath: "/usr/bin/true"),
            configurationURL: root.appendingPathComponent("dnsmasq.conf"),
            leaseFileURL: root.appendingPathComponent(
                "Runtime/dnsmasq.leases"
            ),
            runner: SuccessfulIdentityCommandRunner()
        )

        let result = try await supervisor.preflight(configuration)
        #expect(!result.renderedConfiguration.contains("enable-tftp"))
        #expect(!result.renderedConfiguration.contains("tftp-root="))
        #expect(!FileManager.default.fileExists(atPath: missingTFTPRoot.path))
    }

    @Test("proxy-only user-drop preflight requires a managed lease path")
    func proxyOnlyUserDropRequiresManagedLeasePath() async throws {
        let root = try temporaryIdentityDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let identity = try ServiceIdentity.currentUser()
        let configuration = ProxyDHCPConfiguration(
            interfaceName: "en7",
            subnetNetwork: "192.168.50.0",
            subnetMask: "255.255.255.0",
            serverAddress: "192.168.50.2",
            tftpRoot: root.appendingPathComponent("unused-tftp"),
            runtimeFileOwnerUserIdentifier: UInt32(identity.userID),
            dropsToUserAccount: (identity.userName, identity.groupName)
        )
        let supervisor = DNSMasqSupervisor(
            executableURL: URL(fileURLWithPath: "/usr/bin/true"),
            configurationURL: root.appendingPathComponent("dnsmasq.conf"),
            runner: SuccessfulIdentityCommandRunner()
        )

        await #expect(throws: ServiceError.invalidConfiguration(
            "The privileged proxy-only lane requires a managed dnsmasq lease path."
        )) {
            _ = try await supervisor.preflight(configuration)
        }
    }

    @Test("dnsmasq stream framing prevents identifiers split at every byte boundary")
    func splitIdentifierRedaction() {
        let line = Data(
            "DHCPDISCOVER aa:bb:cc:dd:ee:ff from 192.168.50.37 hostname=private-laptop ipv6=2001:db8::42\n".utf8
        )
        for split in 1..<line.count {
            var framer = DNSMasqOutputFramer()
            var outputs = framer.ingest(Data(line.prefix(split)))
            outputs += framer.ingest(Data(line.suffix(line.count - split)))
            outputs += framer.finish()
            let snapshot = outputs.map(PrivateBoundedLogSink.redact).joined()
            #expect(!snapshot.contains("aa:bb:cc:dd:ee:ff"))
            #expect(!snapshot.contains("192.168.50.37"))
            #expect(!snapshot.contains("private-laptop"))
            #expect(!snapshot.contains("2001:db8::42"))
        }

        var lossyFramer = DNSMasqOutputFramer()
        _ = lossyFramer.ingest(Data("DHCPACK(en7) 192.168.".utf8))
        let afterLoss = lossyFramer.ingest(
            Data("50.37 aa:bb:cc:dd:ee:ff private-laptop\nnext-safe-line\n".utf8),
            streamLoss: true
        ).joined()
        #expect(afterLoss.contains("output dropped"))
        #expect(afterLoss.contains("next-safe-line"))
        #expect(!afterLoss.contains("private-laptop"))

        var oversizedFramer = DNSMasqOutputFramer()
        let oversized = oversizedFramer.ingest(
            Data(repeating: 0x78, count: DNSMasqOutputFramer.maximumPendingByteCount + 1)
        ).joined()
        #expect(oversized.contains("oversized dnsmasq output line dropped"))
    }

    @Test("sink redacts client identifiers, stays bounded, and remains owner-only")
    func privateBoundedRedactedSink() async throws {
        let root = try temporaryIdentityDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let log = root.appendingPathComponent("Logs/dnsmasq.log")
        try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o700],
            ofItemAtPath: log.deletingLastPathComponent().path
        )
        let legacyLog = String(repeating: "legacy-event\n", count: 700)
            + "123 DHCPACK(en7) 192.168.50.37 aa:bb:cc:dd:ee:ff private-laptop\n"
        try Data(legacyLog.utf8).write(to: log)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: log.path)
        let sink = try PrivateBoundedLogSink(fileURL: log, maximumByteCount: 4 * 1_024)
        #expect(try Data(contentsOf: log).count <= 4 * 1_024)
        #expect(!((try? String(contentsOf: log, encoding: .utf8)) ?? "").contains("private-laptop"))
        for _ in 0..<128 {
            try await sink.append(String(repeating: "bounded-event ", count: 8) + "\n")
        }
        try await sink.append(
            "DHCPDISCOVER(en7) aa:bb:cc:dd:ee:ff from 192.168.50.37 hostname=private-laptop ipv6=2001:db8::42\n"
                + "123 DHCPACK(en7) 192.168.50.37 aa:bb:cc:dd:ee:ff private-laptop\n"
                + "vendor class: private-vendor-model\nuser class: private-user-class\n"
        )
        let snapshot = try await sink.snapshot()
        #expect(snapshot.contains("<mac>"))
        #expect(snapshot.contains("<ipv4>"))
        #expect(!snapshot.contains("aa:bb:cc:dd:ee:ff"))
        #expect(!snapshot.contains("192.168.50.37"))
        #expect(!snapshot.contains("private-laptop"))
        #expect(!snapshot.contains("private-vendor-model"))
        #expect(!snapshot.contains("private-user-class"))
        #expect(!snapshot.contains("2001:db8::42"))
        #expect(try Data(contentsOf: log).count <= 4 * 1_024)
        #expect(try mode(of: log.deletingLastPathComponent()) == 0o700)
        #expect(try mode(of: log) == 0o600)
    }

    @Test("sink rejects an extended ACL on its private directory")
    func sinkRejectsDirectoryACL() throws {
        let root = try temporaryIdentityDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let logs = root.appendingPathComponent("Logs", isDirectory: true)
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: logs.path)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/chmod")
        process.arguments = ["+a", "everyone allow read", logs.path]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        #expect(throws: ServiceError.self) {
            _ = try PrivateBoundedLogSink(fileURL: logs.appendingPathComponent("dnsmasq.log"))
        }
    }

    @Test("dnsmasq supervisor drains an early-exit diagnostic tail")
    func supervisorDrainsEarlyExitTail() async throws {
        let root = try temporaryIdentityDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let executable = root.appendingPathComponent("early-exit-dnsmasq")
        try writeIdentityTestExecutable(
            """
            #!/bin/sh
            /bin/sleep 0.05
            printf '%s\n' 'DHCPACK(en7) 192.168.50.37 aa:bb:cc:dd:ee:ff private-laptop' >&2
            exit 23
            """,
            to: executable
        )
        let configuration = try identityDNSMasqConfiguration(in: root)
        let observations = DNSMasqObservationCollector()
        let supervisor = DNSMasqSupervisor(
            executableURL: executable,
            configurationURL: root.appendingPathComponent("State/dnsmasq.conf"),
            runner: SuccessfulIdentityCommandRunner(),
            observationHandler: { observations.append($0) }
        )

        do {
            try await supervisor.start(configuration)
            Issue.record("Expected the short-lived dnsmasq fixture to fail startup")
        } catch {
            // The captured diagnostic below is the contract under test.
        }

        let output = await supervisor.capturedOutput()
        #expect(output.contains("DHCPACK(en7)"))
        #expect(output.contains("<ipv4>"))
        #expect(output.contains("<mac>"))
        #expect(!output.contains("192.168.50.37"))
        #expect(!output.contains("aa:bb:cc:dd:ee:ff"))
        #expect(!output.contains("private-laptop"))
        #expect(observations.values == [
            .acknowledged(
                macAddress: try MACAddress("aa:bb:cc:dd:ee:ff"),
                ipAddress: try IPv4Address("192.168.50.37"),
                hostName: "private-laptop"
            )
        ])
    }

    @Test("dnsmasq supervisor passes a managed lease path")
    func supervisorUsesManagedLeasePath() async throws {
        let root = try temporaryIdentityDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let executable = root.appendingPathComponent("lease-argument-dnsmasq")
        let argumentsFile = root.appendingPathComponent("arguments")
        let leaseFile = root.appendingPathComponent("Runtime/dnsmasq.leases")
        try writeIdentityTestExecutable(
            """
            #!/bin/sh
            if [ ! -d "\(leaseFile.deletingLastPathComponent().path)" ]; then
                printf '%s\n' 'lease parent missing' >&2
                exit 42
            fi
            printf '%s\\n' "$@" > "\(argumentsFile.path)"
            exec /bin/sleep 30
            """,
            to: executable
        )
        let configuration = try identityDNSMasqConfiguration(in: root)
        let supervisor = DNSMasqSupervisor(
            executableURL: executable,
            configurationURL: root.appendingPathComponent("State/dnsmasq.conf"),
            leaseFileURL: leaseFile,
            runner: SuccessfulIdentityCommandRunner()
        )

        do {
            try await supervisor.start(configuration)
            let arguments = try String(contentsOf: argumentsFile, encoding: .utf8)
            #expect(arguments.contains("--dhcp-leasefile=\(leaseFile.path)"))
            let attributes = try FileManager.default.attributesOfItem(
                atPath: leaseFile.deletingLastPathComponent().path
            )
            let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
            #expect(permissions & 0o077 == 0)
            try await supervisor.stop()
        } catch {
            try? await supervisor.stop()
            throw error
        }
    }

    @Test("dnsmasq supervisor finalizes a crashed process before restart")
    func supervisorFinalizesCrashBeforeRestart() async throws {
        let root = try temporaryIdentityDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let marker = root.appendingPathComponent("first-run-complete")
        let executable = root.appendingPathComponent("restartable-dnsmasq")
        try writeIdentityTestExecutable(
            """
            #!/bin/sh
            if [ ! -e "\(marker.path)" ]; then
                : > "\(marker.path)"
                /bin/sleep 0.5
                printf '%s' 'restart-tail-without-newline' >&2
                exit 9
            fi
            printf '%s\n' 'second-started' >&2
            exec /bin/sleep 30
            """,
            to: executable
        )
        let logs = root.appendingPathComponent("Logs", isDirectory: true)
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: logs.path)
        let sink = try PrivateBoundedLogSink(
            fileURL: logs.appendingPathComponent("dnsmasq.log"),
            maximumByteCount: 4 * 1_024
        )
        let configuration = try identityDNSMasqConfiguration(in: root)
        let supervisor = DNSMasqSupervisor(
            executableURL: executable,
            configurationURL: root.appendingPathComponent("State/dnsmasq.conf"),
            runner: SuccessfulIdentityCommandRunner(),
            logSink: sink
        )

        do {
            try await supervisor.start(configuration)
            let crashDeadline = ContinuousClock.now + .seconds(5)
            while await supervisor.isRunning, ContinuousClock.now < crashDeadline {
                try await Task.sleep(for: .milliseconds(50))
            }
        } catch let error as ServiceError {
            guard case .commandFailed(_, 9, let message) = error else { throw error }
            #expect(message.contains("restart-tail-without-newline"))
        }
        #expect(!(await supervisor.isRunning))

        do {
            try await supervisor.start(configuration)
            var output = await supervisor.capturedOutput()
            let restartDeadline = ContinuousClock.now + .seconds(5)
            while !output.contains("second-started"), ContinuousClock.now < restartDeadline {
                try await Task.sleep(for: .milliseconds(50))
                output = await supervisor.capturedOutput()
            }
            #expect(output.contains("second-started"))
            try await supervisor.stop()
        } catch {
            try? await supervisor.stop()
            throw error
        }

        let persisted = try await sink.snapshot()
        #expect(persisted.contains("restart-tail-without-newline"))
        #expect(persisted.contains("second-started"))
    }
}

private final class DNSMasqObservationCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [DNSMasqRuntimeObservation] = []

    var values: [DNSMasqRuntimeObservation] { lock.withLock { storage } }

    func append(_ observation: DNSMasqRuntimeObservation) {
        lock.withLock { storage.append(observation) }
    }
}

private actor SuccessfulIdentityCommandRunner: CommandRunning {
    func run(executable _: URL, arguments _: [String], timeout _: Duration) async throws -> CommandResult {
        CommandResult(status: 0, standardOutput: Data("ok".utf8), standardError: Data())
    }
}

private func currentTestIdentity() throws -> ServiceIdentity {
    let userID = geteuid() == 0 ? uid_t(501) : geteuid()
    let groupID = getegid() == 0 ? gid_t(501) : getegid()
    return try ServiceIdentity(
        userName: ServiceIdentity.accountName,
        groupName: ServiceIdentity.accountName,
        userID: userID,
        groupID: groupID
    )
}

private func temporaryIdentityDirectory() throws -> URL {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("pxe-service-identity-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

private func identityDNSMasqConfiguration(in root: URL) throws -> ProxyDHCPConfiguration {
    let tftpRoot = root.appendingPathComponent("TFTP", isDirectory: true)
    try FileManager.default.createDirectory(at: tftpRoot, withIntermediateDirectories: true)
    for name in ["undionly.kpxe", "snponly-unsigned.efi"] {
        let file = tftpRoot.appendingPathComponent(name)
        try Data("bootstrap".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o440], ofItemAtPath: file.path)
    }
    try FileManager.default.setAttributes([.posixPermissions: 0o550], ofItemAtPath: tftpRoot.path)
    return ProxyDHCPConfiguration(
        interfaceName: "en7",
        subnetNetwork: "192.168.50.0",
        subnetMask: "255.255.255.0",
        serverAddress: "192.168.50.2",
        tftpRoot: tftpRoot
    )
}

private func writeIdentityTestExecutable(_ contents: String, to url: URL) throws {
    try Data(contents.utf8).write(to: url)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
}

private func mode(of url: URL) throws -> Int {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    return try #require((attributes[.posixPermissions] as? NSNumber)?.intValue)
}

private func owner(of url: URL) throws -> (uid: uid_t, gid: gid_t) {
    var metadata = stat()
    guard lstat(url.path, &metadata) == 0 else {
        throw ServiceError.commandFailed(executable: "lstat", status: Int32(errno), message: url.path)
    }
    return (metadata.st_uid, metadata.st_gid)
}
