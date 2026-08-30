import Foundation
import Testing
@testable import PXECore

@Test("service snapshot defaults telemetry to unavailable rather than zero")
func unavailableTelemetryDefaults() {
    let observedAt = Date(timeIntervalSince1970: 12_345)
    let snapshot = ServiceSnapshot(updatedAt: observedAt)

    #expect(snapshot.sessions.availability == .unavailable)
    #expect(snapshot.sessions.value == nil)
    #expect(snapshot.throughput.availability == .unavailable)
    #expect(snapshot.throughput.value == nil)
    #expect(snapshot.activeTransferCount.availability == .unavailable)
    #expect(snapshot.activeTransferCount.value == nil)
}

@Test("legacy zero-valued telemetry decodes as unavailable")
func legacyTelemetryIsNotTrustedAsZero() throws {
    let legacy = Data(#"""
    {
        "schemaVersion": 1,
        "revision": 4,
        "state": "running",
        "images": [],
        "profiles": [],
        "sessions": [],
        "importJobs": [],
        "diagnostics": [],
        "throughput": {
            "bytesPerSecond": 0,
            "totalBytesServed": 0,
            "activeHTTPConnections": 0,
            "activeTFTPTransfers": 0
        },
        "activeTransferCount": 0,
        "updatedAt": 0
    }
    """#.utf8)
    let snapshot = try JSONDecoder().decode(ServiceSnapshot.self, from: legacy)

    #expect(snapshot.sessions.availability == .unavailable)
    #expect(snapshot.throughput.availability == .unavailable)
    #expect(snapshot.activeTransferCount.availability == .unavailable)
}

@Suite("Service lifecycle")
struct ServiceLifecycleTests {
    @Test("A valid lease starts, heartbeats, and expires deterministically")
    func leaseExpiry() throws {
        let start = Date(timeIntervalSince1970: 1_000)
        let lease = ServiceLease(
            id: UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!,
            ownerProcessIdentifier: 42,
            createdAt: start,
            timeout: 30
        )
        var machine = ServiceLifecycleMachine(at: start)

        let startEffects = try machine.apply(
            .requestStart(lease: lease, configurationRevision: 7),
            at: start
        )
        #expect(machine.state == .starting)
        #expect(startEffects.first == .launchServices(configurationRevision: 7))

        _ = try machine.apply(.servicesStarted, at: start.addingTimeInterval(1))
        #expect(machine.state == .running)
        _ = try machine.apply(.heartbeat(leaseID: lease.id), at: start.addingTimeInterval(10))

        let early = try machine.apply(.timerFired, at: start.addingTimeInterval(39))
        #expect(early.isEmpty)
        #expect(machine.state == .running)

        let expired = try machine.apply(.timerFired, at: start.addingTimeInterval(40))
        #expect(machine.state == .stopping)
        #expect(machine.stopReason == .leaseExpired)
        #expect(expired.contains(.stopServices(reason: .leaseExpired, gracePeriod: 0)))

        let stopped = try machine.apply(.servicesStopped, at: start.addingTimeInterval(41))
        #expect(machine.state == .stopped)
        #expect(machine.activeLease == nil)
        #expect(stopped.contains(.removeTemporaryShares))
    }

    @Test("Quit preserves a graceful transfer window and stop is idempotent")
    func gracefulQuit() throws {
        let now = Date(timeIntervalSince1970: 2_000)
        let lease = ServiceLease(ownerProcessIdentifier: 7, createdAt: now)
        var machine = ServiceLifecycleMachine(at: now)
        _ = try machine.apply(.requestStart(lease: lease, configurationRevision: 1), at: now)
        _ = try machine.apply(.servicesStarted, at: now)

        let effects = try machine.apply(
            .requestStop(reason: .applicationQuit, gracePeriod: 10),
            at: now
        )
        #expect(effects.contains(.stopServices(reason: .applicationQuit, gracePeriod: 10)))
        #expect(try machine.apply(.requestStop(reason: .applicationQuit, gracePeriod: 10), at: now).isEmpty)
    }

    @Test("Stale lease heartbeats are rejected")
    func staleHeartbeat() throws {
        let now = Date(timeIntervalSince1970: 3_000)
        let lease = ServiceLease(ownerProcessIdentifier: 7, createdAt: now)
        var machine = ServiceLifecycleMachine(at: now)
        _ = try machine.apply(.requestStart(lease: lease, configurationRevision: 1), at: now)

        let staleID = UUID()
        do {
            _ = try machine.apply(.heartbeat(leaseID: staleID), at: now)
            Issue.record("Stale heartbeat should fail")
        } catch let error as ServiceLifecycleError {
            #expect(error == .staleLease(expected: lease.id, received: staleID))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }
}

@Suite("Versioned service DTOs")
struct ServiceDTOTests {
    @Test("Boot image metadata round-trips and legacy payloads default safely")
    func bootImageMetadataCompatibility() throws {
        let image = BootImage(
            displayName: "Windows 11 LTSC",
            sourceFilename: "windows.iso",
            sha256: String(repeating: "a", count: 64),
            byteCount: 10,
            operatingSystem: OperatingSystemDescriptor(
                family: .windows,
                name: "Windows 11",
                release: "24H2",
                edition: "Enterprise LTSC",
                architecture: .x86_64
            ),
            status: .actionRequired,
            relativeISOPath: nil,
            metadata: [
                "windows.build": "26100",
                "windows.language": "en-US"
            ]
        )
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let encoded = try encoder.encode(image)
        #expect(try decoder.decode(BootImage.self, from: encoded) == image)

        var legacyObject = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        legacyObject.removeValue(forKey: "metadata")
        let legacyData = try JSONSerialization.data(withJSONObject: legacyObject)
        #expect(try decoder.decode(BootImage.self, from: legacyData).metadata.isEmpty)
    }

    @Test("Snapshots and commands round-trip through a bounded Codable wire shape")
    func codableRoundTrip() throws {
        let configuration = try ServerConfiguration(
            interfaceName: "en8",
            subnet: IPv4Subnet(cidr: "192.168.50.0/24"),
            serverAddress: IPv4Address("192.168.50.10"),
            libraryRootPath: "/Library/Application Support/PXE Studio/Library",
            tftpRootPath: "/Library/Application Support/PXE Studio/tftp"
        )
        let snapshot = ServiceSnapshot(
            instanceID: UUID(uuidString: "AAAAAAAA-1111-2222-3333-BBBBBBBBBBBB"),
            revision: 9,
            state: .running,
            configuration: configuration,
            throughput: .available(
                value: ThroughputSnapshot(bytesPerSecond: 1_000_000, totalBytesServed: 4_000_000),
                observedAt: Date(timeIntervalSince1970: 10)
            ),
            activeTransferCount: .available(value: 2, observedAt: Date(timeIntervalSince1970: 10)),
            activeBootMenu: BootMenuPublicationSnapshot(
                state: .active,
                generationID: UUID(uuidString: "CCCCCCCC-1111-2222-3333-DDDDDDDDDDDD"),
                catalogRevision: 9,
                entries: [BootMenuPublicationEntry(
                    id: "profile-1",
                    profileID: UUID(uuidString: "EEEEEEEE-1111-2222-3333-FFFFFFFFFFFF"),
                    imageID: UUID(uuidString: "11111111-AAAA-BBBB-CCCC-222222222222"),
                    title: "Install",
                    allowedFirmware: [.uefiX64],
                    scriptPath: "boot/profile/eeeeeeee-1111-2222-3333-ffffffffffff.ipxe"
                )],
                defaultEntryID: "profile-1",
                timeoutMilliseconds: 8_000,
                desiredMatchesActive: true,
                observedAt: Date(timeIntervalSince1970: 10)
            ),
            updatedAt: Date(timeIntervalSince1970: 10)
        )
        let request = StartServerRequest(
            commandID: UUID(uuidString: "11111111-2222-3333-4444-555555555555")!,
            expectedRevision: 8,
            configuration: configuration,
            ownerProcessIdentifier: 123
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let decoder = JSONDecoder()
        #expect(try decoder.decode(ServiceSnapshot.self, from: encoder.encode(snapshot)) == snapshot)
        #expect(try decoder.decode(StartServerRequest.self, from: encoder.encode(request)) == request)
    }

    @Test("legacy schema-v2 snapshots remain decodable without Active-menu metadata")
    func legacySnapshotWithoutActiveMenuMetadata() throws {
        let legacy = Data(#"{"schemaVersion":2,"revision":4,"state":"stopped","images":[],"profiles":[],"services":[],"updatedAt":0}"#.utf8)
        let snapshot = try JSONDecoder().decode(ServiceSnapshot.self, from: legacy)
        #expect(snapshot.schemaVersion == 2)
        #expect(snapshot.activeBootMenu == nil)
        #expect(snapshot.sessions.availability == .unavailable)
    }

    @Test("schema-v3 Active-menu metadata and legacy sessions remain decodable")
    func legacySnapshotAndSessionWithoutDeploymentRun() throws {
        let generationID = UUID(uuidString: "33333333-1111-2222-3333-444444444444")!
        let legacy = Data(#"{"schemaVersion":3,"revision":4,"state":"running","images":[],"profiles":[],"services":[],"activeBootMenu":{"state":"active","generationID":"33333333-1111-2222-3333-444444444444","catalogRevision":4,"entries":[],"observedAt":0},"updatedAt":0}"#.utf8)
        let snapshot = try JSONDecoder().decode(ServiceSnapshot.self, from: legacy)
        #expect(snapshot.schemaVersion == 3)
        #expect(snapshot.activeBootMenu?.generationID == generationID)

        let session = ClientSession(
            client: ClientIdentity(macAddress: try MACAddress("02:00:00:00:00:03"))
        )
        let encoded = try JSONEncoder().encode(session)
        var legacyObject = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        legacyObject.removeValue(forKey: "deploymentRun")
        let decoded = try JSONDecoder().decode(
            ClientSession.self,
            from: JSONSerialization.data(withJSONObject: legacyObject)
        )
        #expect(decoded.deploymentRun == nil)
    }

    @Test("deployment-run identity round-trips as a versioned session contract")
    func deploymentRunIdentityRoundTrip() throws {
        let run = DeploymentRunIdentity(
            serviceInstanceID: UUID(uuidString: "44444444-1111-2222-3333-444444444444")!,
            publicationGenerationID: UUID(uuidString: "55555555-1111-2222-3333-555555555555")!,
            catalogRevision: 42
        )
        let session = ClientSession(
            client: ClientIdentity(macAddress: try MACAddress("02:00:00:00:00:04")),
            deploymentRun: run
        )
        let encoded = try JSONEncoder().encode(session)
        #expect(try JSONDecoder().decode(ClientSession.self, from: encoded).deploymentRun == run)
    }

    @Test("Protocol compatibility is major-version based")
    func protocolCompatibility() {
        #expect(PXEProtocolVersion.current == .init(major: 2, minor: 0))
        #expect(PXEProtocolVersion(major: 1, minor: 0).isWireCompatible(with: .init(major: 1, minor: 9)))
        #expect(!PXEProtocolVersion(major: 1, minor: 0).isWireCompatible(with: .init(major: 2, minor: 0)))
        #expect(PXEProtocolVersion(major: 1, minor: 9) < PXEProtocolVersion(major: 2, minor: 0))
        let capabilities = ServiceCapabilities(serviceVersion: "test", features: [])
        #expect(capabilities.minimumClientVersion == .current)
    }

    @Test("Configuration validates again when decoded")
    func decodedConfigurationValidation() throws {
        let invalid = Data(#"""
        {
          "interfaceName":"en0\ninterface=en1",
          "subnet":{"networkAddress":"10.0.0.0","prefixLength":24},
          "serverAddress":"10.0.0.10",
          "httpPort":8080,
          "libraryRootPath":"/library",
          "tftpRootPath":"/tftp",
          "secureBootEnabled":true,
          "heartbeatIntervalSeconds":10,
          "leaseTimeoutSeconds":30
        }
        """#.utf8)
        do {
            _ = try JSONDecoder().decode(ServerConfiguration.self, from: invalid)
            Issue.record("Unsafe decoded configuration should fail")
        } catch {
            #expect(error is ServerConfigurationError)
        }
    }

    @Test("Progress and counters are safe for presentation")
    func clampedValues() {
        let job = ImportJob(sourceFilename: "ubuntu.iso", progress: 3, bytesCopied: -1)
        let throughput = ThroughputSnapshot(bytesPerSecond: -1, activeHTTPConnections: -2)
        #expect(job.progress == 1)
        #expect(job.bytesCopied == 0)
        #expect(throughput.bytesPerSecond == 0)
        #expect(throughput.activeHTTPConnections == 0)
        #expect(throughput.activeTFTPTransfers == nil)
        #expect(ThroughputSnapshot(activeTFTPTransfers: -2).activeTFTPTransfers == 0)
    }

    @Test("legacy boot profiles decode with durable policy defaults")
    func legacyBootProfilePolicyDefaults() throws {
        let profile = BootProfile(
            name: "Legacy profile",
            imageID: UUID(),
            allowedFirmware: [.uefiX64],
            kernelArguments: ["ip=dhcp"]
        )
        var object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(profile)) as? [String: Any]
        )
        object.removeValue(forKey: "sortOrder")
        object.removeValue(forKey: "timeoutSeconds")
        object.removeValue(forKey: "revision")
        object.removeValue(forKey: "installMode")
        object.removeValue(forKey: "automatedInstall")
        let decoded = try JSONDecoder().decode(
            BootProfile.self,
            from: JSONSerialization.data(withJSONObject: object)
        )
        #expect(decoded.sortOrder == 0)
        #expect(decoded.timeoutSeconds == 8)
        #expect(decoded.revision == 1)
        #expect(decoded.installMode == .manual)
        #expect(decoded.automatedInstall == nil)
        #expect(decoded.allowedFirmware == [.uefiX64])
        #expect(decoded.kernelArguments == ["ip=dhcp"])
    }
}
