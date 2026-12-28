import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

private let serviceTelemetryGemmaModelIdentity = String(repeating: "e", count: 64)

@Suite("Typed data-plane telemetry")
struct ServiceTelemetryTests {
    @Test("dnsmasq output is reduced to validated DHCP and TFTP observations")
    func dnsmasqObservationParsing() throws {
        let parser = DNSMasqRuntimeObservationParser()
        let mac = try MACAddress("aa:bb:cc:dd:ee:ff")
        let ip = try IPv4Address("192.168.50.37")

        #expect(parser.parse("dnsmasq-dhcp: 41 DHCPDISCOVER(en7) aa:bb:cc:dd:ee:ff") == .discovered(
            macAddress: mac
        ))
        #expect(parser.parse("dnsmasq-dhcp: 41 DHCPOFFER(en7) 192.168.50.37 aa:bb:cc:dd:ee:ff") == .offered(
            macAddress: mac,
            ipAddress: ip
        ))
        #expect(parser.parse("dnsmasq-dhcp: 41 DHCPACK(en7) 192.168.50.37 aa:bb:cc:dd:ee:ff install-node") == .acknowledged(
            macAddress: mac,
            ipAddress: ip,
            hostName: "install-node"
        ))
        #expect(parser.parse("DHCPACK(en7) 192.168.50.37 aa:bb:cc:dd:ee:ff private-laptop") == .acknowledged(
            macAddress: mac,
            ipAddress: ip,
            hostName: "private-laptop"
        ))
        #expect(parser.parse("dnsmasq-tftp: sent /private/tftp/snponly-unsigned.efi to 192.168.50.37") == .tftpCompleted(
            ipAddress: ip,
            absolutePath: "/private/tftp/snponly-unsigned.efi"
        ))
        #expect(parser.parse("DHCPACK(en7) 999.1.1.1 aa:bb:cc:dd:ee:ff forged") == nil)
        #expect(parser.parse(String(repeating: "x", count: DNSMasqRuntimeObservationParser.maximumLineBytes + 1)) == nil)

        let bounded = parser.parseBounded(
            Array(repeating: "DHCPDISCOVER(en7) aa:bb:cc:dd:ee:ff", count: 129)
                .joined(separator: "\n")
        )
        #expect(bounded.count == 129)
        #expect(bounded.last == .gap(droppedOutputCount: 1))
    }

    @Test("untrusted hostnames never enter typed observations")
    func dnsmasqHostNameValidation() throws {
        let parser = DNSMasqRuntimeObservationParser()
        let observation = parser.parse(
            "DHCPACK(en7) 192.168.50.37 aa:bb:cc:dd:ee:ff bad_host<script>"
        )
        guard case .acknowledged(_, _, let hostName) = observation else {
            Issue.record("Expected the network identities to remain usable")
            return
        }
        #expect(hostName == nil)
    }

    @Test("HTTP child telemetry is versioned, bounded, and fail-closed")
    func httpTelemetryContract() throws {
        let imageID = UUID()
        let profileID = UUID()
        let record = HTTPTransferTelemetryRecord(
            phase: .completed,
            remoteAddress: "192.168.50.37",
            resource: .init(kind: .asset, imageID: imageID),
            bytesTransferred: 4_096,
            elapsedNanoseconds: 5_000_000,
            activeTransferCount: 1,
            observedAt: Date(timeIntervalSince1970: 2_000_000_000)
        )
        try record.validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let line = HTTPTransferTelemetryRecord.linePrefix
            + String(decoding: try encoder.encode(record), as: UTF8.self)
        #expect(try HTTPTransferTelemetryRecord.decodeTelemetryLine(line) == record)
        #expect(try HTTPTransferTelemetryRecord.decodeTelemetryLine("ordinary child output") == nil)

        let profileScript = HTTPTransferResource(kind: .imageScript, profileID: profileID)
        try profileScript.validate()
        #expect(throws: HTTPTransferTelemetryContractError.invalid) {
            try HTTPTransferResource(kind: .imageScript).validate()
        }
        #expect(throws: HTTPTransferTelemetryContractError.invalid) {
            try HTTPTransferResource(
                kind: .imageScript,
                imageID: imageID,
                profileID: profileID
            ).validate()
        }

        var forged = record
        forged.bytesTransferred = -1
        #expect(throws: HTTPTransferTelemetryContractError.invalid) { try forged.validate() }

        let invalidJSON = HTTPTransferTelemetryRecord.linePrefix + #"{"version":99}"#
        #expect(throws: (any Error).self) {
            _ = try HTTPTransferTelemetryRecord.decodeTelemetryLine(invalidJSON)
        }
    }

    @Test("the child supervisor extracts telemetry without retaining private wire records")
    func childSupervisorTelemetryExtraction() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-child-telemetry-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let record = HTTPTransferTelemetryRecord(
            phase: .completed,
            remoteAddress: "192.168.50.37",
            resource: .init(kind: .menu),
            bytesTransferred: 512,
            elapsedNanoseconds: 2_000_000,
            activeTransferCount: 0
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let line = HTTPTransferTelemetryRecord.linePrefix
            + String(decoding: try encoder.encode(record), as: UTF8.self)
        let executable = root.appendingPathComponent("telemetry-child")
        let malformed = HTTPTransferTelemetryRecord.linePrefix + "\u{0301}invalid-private-record"
        let script = "#!/bin/sh\nprintf '%s\\n' '\(malformed)' '\(line)'\nexec /bin/sleep 30\n"
        try Data(script.utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        let collector = HTTPRecordCollector()
        let supervisor = ChildProcessSupervisor { collector.append($0) }

        do {
            try await supervisor.start(.init(executableURL: executable, arguments: []))
            for _ in 0..<40 where collector.records.count < 2 {
                try await Task.sleep(for: .milliseconds(25))
            }
            let records = collector.records
            #expect(records.count == 2)
            #expect(records.first?.phase == .gap)
            #expect(records.first?.droppedRecordCount == 1)
            #expect(records.last == record)
            let captured = await supervisor.capturedOutput()
            #expect(!captured.contains("invalid-private-record"))
            #expect(!captured.contains(HTTPTransferTelemetryRecord.linePrefix))
            #expect(!captured.contains("192.168.50.37"))
            try await supervisor.stop()
        } catch {
            try? await supervisor.stop()
            throw error
        }
    }

    @Test("A queued completion ages from the worker observation and cannot rewind a newer rate")
    func queuedHTTPRate() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("service-rate-\(UUID().uuidString)", isDirectory: true)
        let tftpRoot = root.appendingPathComponent("TFTP", isDirectory: true)
        try FileManager.default.createDirectory(at: tftpRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let runtime = DaemonServiceRuntime(baseRoot: root)
        _ = try await runtime.beginDataPlaneObservationCaptureForTesting(tftpRoot: tftpRoot)
        do {
            let now = Date()
            func complete(_ bytes: Int64, at time: Date) async {
                await runtime.consumeDataPlaneObservationForTesting(.http(.init(
                    phase: .completed, resource: .init(kind: .menu), bytesTransferred: bytes,
                    elapsedNanoseconds: 1_000_000_000, observedAt: time
                )))
            }
            await complete(10, at: now.addingTimeInterval(3_600))
            let future = try await runtime.telemetrySnapshotForTesting()
            #expect(future.throughput.availability == .unavailable)
            let delayed = now.addingTimeInterval(-120)
            await complete(20, at: delayed)
            let stale = try await runtime.telemetrySnapshotForTesting()
            #expect(stale.throughput.availability == .stale)
            #expect(stale.throughput.observedAt == delayed)
            #expect(stale.throughput.value?.bytesPerSecond == 20)
            await complete(30, at: now)
            await complete(40, at: now.addingTimeInterval(-2))
            let current = try await runtime.telemetrySnapshotForTesting()
            #expect(current.throughput.availability == .available)
            #expect(current.throughput.observedAt == now)
            #expect(current.throughput.value?.bytesPerSecond == 30)
            #expect(current.throughput.value?.totalBytesServed == 100)
        } catch {
            await runtime.finishDataPlaneObservationCaptureForTesting()
            throw error
        }
        await runtime.finishDataPlaneObservationCaptureForTesting()
    }

    @Test("normalized observations persist one bounded session and exact completed bytes")
    func authoritativeSessionAccumulator() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-session-telemetry-\(UUID().uuidString)", isDirectory: true)
        let tftpRoot = root.appendingPathComponent("TFTP", isDirectory: true)
        try FileManager.default.createDirectory(at: tftpRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let bootstrap = tftpRoot.appendingPathComponent("snponly-unsigned.efi")
        try Data(repeating: 0xA5, count: 512).write(to: bootstrap)

        let libraryRoot = root.appendingPathComponent("Library", isDirectory: true)
        try FileManager.default.createDirectory(at: libraryRoot, withIntermediateDirectories: true)
        let image = telemetryReadyImage()
        let catalogStore = CatalogStore(catalogURL: libraryRoot.appendingPathComponent("catalog.sqlite3"))
        try await catalogStore.save(ImageCatalog(revision: 1, images: [image]))
        let profileID = try #require(
            try await catalogStore.catalogMetadataSnapshot().profiles.first?.id
        )

        let runtime = DaemonServiceRuntime(baseRoot: root)
        _ = try await runtime.beginDataPlaneObservationCaptureForTesting(tftpRoot: tftpRoot)
        let macAddress = try MACAddress("02:00:00:00:00:37")
        let ipAddress = try IPv4Address("192.168.50.37")
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.discovered(macAddress: macAddress)))
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.offered(
            macAddress: macAddress,
            ipAddress: ipAddress
        )))
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.tftpCompleted(
            ipAddress: ipAddress,
            absolutePath: bootstrap.path
        )))
        await runtime.consumeDataPlaneObservationForTesting(.http(.init(
            phase: .completed,
            remoteAddress: ipAddress.rawValue,
            resource: .init(kind: .menu),
            bytesTransferred: 4_096,
            elapsedNanoseconds: 5_000_000,
            activeTransferCount: 0
        )))
        await runtime.consumeDataPlaneObservationForTesting(.http(.init(
            phase: .completed,
            remoteAddress: ipAddress.rawValue,
            resource: .init(kind: .imageScript, profileID: profileID),
            bytesTransferred: 1_024,
            elapsedNanoseconds: 1_000_000,
            activeTransferCount: 0
        )))

        let live = try await runtime.telemetrySnapshotForTesting()
        #expect(live.sessions.availability == .available)
        let liveSession = try #require(live.sessions.value?.first)
        #expect(liveSession.client.macAddress == macAddress)
        #expect(liveSession.client.ipAddress == ipAddress)
        #expect(liveSession.stage == .ipxeMenu)
        #expect(liveSession.imageID == image.id)
        #expect(liveSession.profileID == profileID)
        #expect(liveSession.bytesTransferred == 5_632)
        #expect(liveSession.events.isEmpty)
        #expect(live.throughput.availability == .available)
        #expect(live.throughput.value?.bytesPerSecond == 1_024_000)
        #expect(live.throughput.value?.totalBytesServed == 5_632)

        await runtime.finishDataPlaneObservationCaptureForTesting()
        let reopened = DaemonServiceRuntime(baseRoot: root)
        let persisted = try await reopened.telemetrySnapshotForTesting()
        #expect(persisted.sessions.availability == .stale)
        let persistedSession = try #require(persisted.sessions.value?.first)
        #expect(persistedSession.id == liveSession.id)
        #expect(persistedSession.endedAt != nil)
        #expect(persistedSession.profileID == profileID)
        #expect(persistedSession.bytesTransferred == 5_632)
        #expect(persistedSession.events.isEmpty)

        let client = DaemonXPCClientIdentity(processIdentifier: 81, effectiveUserIdentifier: 501)
        let sessionRequest = DaemonXPCRequest(payload: .listCatalogMetadata(.init(kind: .sessions)))
        await reopened.disableSensitiveReadAuthorizationForTesting()
        let sessionResponse = await reopened.handle(sessionRequest, client: client)
        guard case .success(.catalogMetadataListed(let sessionPage)) = sessionResponse.result,
              case .sessions(let summaries) = sessionPage.values else {
            Issue.record("Expected the durable session-summary page")
            return
        }
        #expect(summaries.first?.id == liveSession.id)
        #expect(summaries.first?.bytesTransferred == 5_632)

        let eventRequest = DaemonXPCRequest(payload: .listServiceEvents(.init()))
        let eventResponse = await reopened.handle(eventRequest, client: client)
        guard case .success(.serviceEventsListed(let eventPage)) = eventResponse.result else {
            Issue.record("Expected the durable service-event page")
            return
        }
        #expect(eventPage.events.contains { event in
            guard case .transferObserved(let transfer) = event.payload else { return false }
            return transfer.transport == .tftp
                && transfer.bytesTransferred == 512
                && transfer.elapsedNanoseconds == nil
                && transfer.activeTransferCount == nil
        })
        #expect(eventPage.events.contains { event in
            guard case .transferObserved(let transfer) = event.payload else { return false }
            return transfer.transport == .http
                && transfer.bytesTransferred == 4_096
                && transfer.elapsedNanoseconds == 5_000_000
                && transfer.activeTransferCount == 0
        })
    }

    @Test("an Active-generation change closes the prior session and issues a new run-bound session")
    func deploymentRunIdentityRotatesWithoutInferredGrouping() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-session-run-identity-\(UUID().uuidString)", isDirectory: true)
        let tftpRoot = root.appendingPathComponent("TFTP", isDirectory: true)
        try FileManager.default.createDirectory(at: tftpRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let runtime = DaemonServiceRuntime(baseRoot: root)
        _ = try await runtime.beginDataPlaneObservationCaptureForTesting(tftpRoot: tftpRoot)
        let serviceInstanceID = UUID(uuidString: "61000000-0000-0000-0000-000000000001")!
        let firstRun = DeploymentRunIdentity(
            serviceInstanceID: serviceInstanceID,
            publicationGenerationID: UUID(uuidString: "61000000-0000-0000-0000-000000000002")!,
            catalogRevision: 1
        )
        await runtime.setActiveDeploymentRunIdentityForTesting(firstRun)
        let macAddress = try MACAddress("02:00:00:00:00:62")
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.discovered(macAddress: macAddress)))

        let secondRun = DeploymentRunIdentity(
            serviceInstanceID: serviceInstanceID,
            publicationGenerationID: UUID(uuidString: "61000000-0000-0000-0000-000000000003")!,
            catalogRevision: 2
        )
        await runtime.setActiveDeploymentRunIdentityForTesting(secondRun)
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.discovered(macAddress: macAddress)))

        let sessions = try #require(try await runtime.telemetrySnapshotForTesting().sessions.value)
        #expect(sessions.count == 2)
        let newest = try #require(sessions.first)
        let previous = try #require(sessions.dropFirst().first)
        #expect(newest.deploymentRun == secondRun)
        #expect(newest.endedAt == nil)
        #expect(previous.deploymentRun == firstRun)
        #expect(previous.endedAt != nil)
        #expect(previous.stage == .discovered)
        #expect(newest.id != previous.id)
        await runtime.finishDataPlaneObservationCaptureForTesting()
    }

    @Test("unverifiable TFTP paths create an explicit telemetry gap and never count bytes")
    func unsafeTFTPCompletionIsRejected() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-unsafe-tftp-\(UUID().uuidString)", isDirectory: true)
        let tftpRoot = root.appendingPathComponent("TFTP", isDirectory: true)
        try FileManager.default.createDirectory(at: tftpRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let outside = root.appendingPathComponent("outside-secret")
        try Data(repeating: 0x5A, count: 2_048).write(to: outside)
        let linkedBootstrap = tftpRoot.appendingPathComponent("linked-bootstrap")
        try FileManager.default.createSymbolicLink(at: linkedBootstrap, withDestinationURL: outside)

        let runtime = DaemonServiceRuntime(baseRoot: root)
        _ = try await runtime.beginDataPlaneObservationCaptureForTesting(tftpRoot: tftpRoot)
        let macAddress = try MACAddress("02:00:00:00:00:38")
        let ipAddress = try IPv4Address("192.168.50.38")
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.offered(
            macAddress: macAddress,
            ipAddress: ipAddress
        )))
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.tftpCompleted(
            ipAddress: ipAddress,
            absolutePath: linkedBootstrap.path
        )))

        let snapshot = try await runtime.telemetrySnapshotForTesting()
        #expect(snapshot.sessions.availability == .unavailable)
        #expect(snapshot.throughput.availability == .unavailable)
        #expect(snapshot.statusMessage?.contains("TFTP completion could not be verified") == true)

        let client = DaemonXPCClientIdentity(processIdentifier: 82, effectiveUserIdentifier: 501)
        let sessionRequest = DaemonXPCRequest(payload: .listCatalogMetadata(.init(kind: .sessions)))
        await runtime.disableSensitiveReadAuthorizationForTesting()
        let sessionResponse = await runtime.handle(sessionRequest, client: client)
        guard case .success(.catalogMetadataListed(let page)) = sessionResponse.result,
              case .sessions(let summaries) = page.values else {
            Issue.record("Expected the durable session-summary page")
            return
        }
        #expect(summaries.first?.bytesTransferred == 0)

        let eventRequest = DaemonXPCRequest(payload: .listServiceEvents(.init()))
        let eventResponse = await runtime.handle(eventRequest, client: client)
        guard case .success(.serviceEventsListed(let events)) = eventResponse.result else {
            Issue.record("Expected the durable service-event page")
            return
        }
        #expect(!events.events.contains { event in
            guard case .transferObserved(let transfer) = event.payload else { return false }
            return transfer.transport == .tftp
        })
        await runtime.finishDataPlaneObservationCaptureForTesting()
    }

    @Test("observation ingress is bounded and reports every overwritten record")
    func boundedObservationIngress() throws {
        let pair = AsyncStream.makeStream(
            of: DataPlaneRuntimeObservation.self,
            bufferingPolicy: .bufferingNewest(BoundedDataPlaneObservationIngress.maximumBufferedObservations)
        )
        let ingress = BoundedDataPlaneObservationIngress(continuation: pair.continuation)
        let observation = DataPlaneRuntimeObservation.dnsmasq(.discovered(
            macAddress: try MACAddress("02:00:00:00:00:39")
        ))
        for _ in 0..<(BoundedDataPlaneObservationIngress.maximumBufferedObservations + 44) {
            ingress.yield(observation)
        }
        #expect(ingress.takeDroppedObservationCount() == 44)
        #expect(ingress.takeDroppedObservationCount() == 0)
        ingress.finish()
    }

    @Test("live session capacity rotates the oldest record and admits new clients")
    func liveSessionCapacityRotatesOldest() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-session-capacity-\(UUID().uuidString)", isDirectory: true)
        let tftpRoot = root.appendingPathComponent("TFTP", isDirectory: true)
        try FileManager.default.createDirectory(at: tftpRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let runtime = DaemonServiceRuntime(baseRoot: root)
        _ = try await runtime.beginDataPlaneObservationCaptureForTesting(tftpRoot: tftpRoot)
        for index in 0...256 {
            let mac = String(format: "02:00:00:00:%02x:%02x", index / 256, index % 256)
            await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.discovered(
                macAddress: try MACAddress(mac)
            )))
        }

        let snapshot = try await runtime.telemetrySnapshotForTesting()
        #expect(snapshot.sessions.availability == .available)
        #expect(snapshot.sessions.value?.contains(where: {
            $0.client.macAddress.rawValue == "02:00:00:00:01:00"
        }) == true)
        await runtime.finishDataPlaneObservationCaptureForTesting()
    }

    @Test("durable session retention prunes the oldest ended record")
    func durableSessionRetentionPrunesEndedRecords() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-session-retention-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CatalogStore(
            catalogURL: root.appendingPathComponent("catalog.sqlite3"),
            metadataRecordLimit: 3
        )
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        var inserted = [ClientSession]()
        for index in 0..<4 {
            let session = ClientSession(
                client: ClientIdentity(macAddress: try MACAddress(
                    String(format: "02:00:00:00:10:%02x", index)
                )),
                startedAt: start.addingTimeInterval(Double(index)),
                endedAt: start.addingTimeInterval(Double(index) + 0.5),
                stage: .discovered
            )
            inserted.append(session)
            _ = try await store.applyCatalogMetadataMutation(.upsertSession(session))
        }

        let page = try await store.catalogMetadataPage(.init(kind: .sessions, limit: 4))
        guard case .sessions(let sessions) = page.values else {
            Issue.record("Expected a retained session page")
            return
        }
        #expect(sessions.count == 3)
        #expect(!sessions.contains(where: { $0.id == inserted[0].id }))
        #expect(Set(sessions.map(\.id)) == Set(inserted.dropFirst().map(\.id)))
    }

    private func exerciseFailureInsightTransfer(
        root: URL,
        source: (any GemmaEvidenceClassifying)?,
        macAddress: MACAddress,
        ipAddress: IPv4Address,
        auditRecorderOverride: (any GemmaAdvisoryAuditRecording)? = nil
    ) async throws -> (
        runtime: DaemonServiceRuntime,
        session: ClientSession?,
        events: ServiceEventPage
    ) {
        let tftpRoot = root.appendingPathComponent("TFTP", isDirectory: true)
        try FileManager.default.createDirectory(at: tftpRoot, withIntermediateDirectories: true)
        let libraryRoot = root.appendingPathComponent("Library", isDirectory: true)
        try FileManager.default.createDirectory(at: libraryRoot, withIntermediateDirectories: true)
        let store = CatalogStore(catalogURL: libraryRoot.appendingPathComponent("catalog.sqlite3"))
        try await store.save(ImageCatalog(revision: 1, images: [telemetryReadyImage()]))

        let runtime = DaemonServiceRuntime(baseRoot: root, failureInsightSource: source)
        _ = try await runtime.beginDataPlaneObservationCaptureForTesting(tftpRoot: tftpRoot)
        if let auditRecorderOverride {
            await runtime.setGemmaAdvisoryAuditRecorderForTesting(auditRecorderOverride)
        }
        await runtime.setActiveDeploymentRunIdentityForTesting(.init(
            serviceInstanceID: UUID(),
            publicationGenerationID: UUID(),
            catalogRevision: 1
        ))
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.discovered(
            macAddress: macAddress
        )))
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.offered(
            macAddress: macAddress,
            ipAddress: ipAddress
        )))
        await runtime.consumeDataPlaneObservationForTesting(.http(.init(
            phase: .failed,
            remoteAddress: ipAddress.rawValue,
            resource: .init(kind: .menu),
            bytesTransferred: 0,
            elapsedNanoseconds: 5_000_000,
            activeTransferCount: 0
        )))
        try await waitForFailureInsightPendingAudits(runtime)

        let snapshot = try await runtime.telemetrySnapshotForTesting()
        let session = snapshot.sessions.value?.first
        await runtime.disableSensitiveReadAuthorizationForTesting()
        let response = await runtime.handle(
            DaemonXPCRequest(payload: .listServiceEvents(.init())),
            client: DaemonXPCClientIdentity(
                processIdentifier: 92,
                effectiveUserIdentifier: 501
            )
        )
        guard case .success(.serviceEventsListed(let events)) = response.result else {
            Issue.record("Expected the durable service-event page")
            throw ServiceError.invalidConfiguration("The service-event page was unavailable.")
        }
        return (runtime, session, events)
    }

    @Test("a transfer abort never sends session evidence to the configured classifier")
    func transferAbortNeverInvokesSessionFailureClassifier() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-failure-insight-\(UUID().uuidString)", isDirectory: true)
        let tftpRoot = root.appendingPathComponent("TFTP", isDirectory: true)
        try FileManager.default.createDirectory(at: tftpRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let bootstrap = tftpRoot.appendingPathComponent("snponly-unsigned.efi")
        try Data(repeating: 0xA5, count: 512).write(to: bootstrap)
        let libraryRoot = root.appendingPathComponent("Library", isDirectory: true)
        try FileManager.default.createDirectory(at: libraryRoot, withIntermediateDirectories: true)
        let store = CatalogStore(catalogURL: libraryRoot.appendingPathComponent("catalog.sqlite3"))
        try await store.save(ImageCatalog(revision: 1, images: [telemetryReadyImage()]))

        let captured = LockedBox<(stageReached: String?, errorDescriptions: [String], profileDisplayName: String?)>(nil)
        let verdict = GemmaFailureVerdict(
            stage: .http,
            failureClass: "transferFailed",
            probableCause: "HTTP boot-resource transfer aborted.",
            suggestion: "Retry the boot; the asset may have been unavailable.",
            confidence: 0.6
        )
        let runtime = DaemonServiceRuntime(
            baseRoot: root,
            failureInsightSource: StubFailureInsightSource(verdict: verdict, capturedInput: captured)
        )
        _ = try await runtime.beginDataPlaneObservationCaptureForTesting(tftpRoot: tftpRoot)
        let macAddress = try MACAddress("02:00:00:00:00:61")
        let ipAddress = try IPv4Address("192.168.50.61")
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.discovered(macAddress: macAddress)))
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.offered(
            macAddress: macAddress,
            ipAddress: ipAddress
        )))
        await runtime.consumeDataPlaneObservationForTesting(.http(.init(
            phase: .failed,
            remoteAddress: ipAddress.rawValue,
            resource: .init(kind: .menu),
            bytesTransferred: 0,
            elapsedNanoseconds: 5_000_000,
            activeTransferCount: 0
        )))
        try await waitForFailureInsightPendingAudits(runtime)

        let snapshot = try await runtime.telemetrySnapshotForTesting()
        let session = try #require(snapshot.sessions.value?.first)
        #expect(session.failureInsight == nil)
        #expect(session.errorDescription == nil)
        #expect(session.stage != .failed)
        #expect(captured.value == nil)

        // Advisory output is separate from the deterministic session-event
        // timeline. The durable child rows exactly match typed session-event
        // emissions and contain no synthetic diagnosis row.
        let client = DaemonXPCClientIdentity(processIdentifier: 91, effectiveUserIdentifier: 501)
        let eventRequest = DaemonXPCRequest(payload: .listServiceEvents(.init()))
        await runtime.disableSensitiveReadAuthorizationForTesting()
        let eventResponse = await runtime.handle(eventRequest, client: client)
        guard case .success(.serviceEventsListed(let events)) = eventResponse.result else {
            Issue.record("Expected the durable service-event page")
            return
        }
        let detailed = try #require(
            try await store.catalogMetadataSnapshot().sessions.first { $0.id == session.id }
        )
        let typedSessionEvents = events.events.compactMap { event -> ClientSessionEvent? in
            guard case .sessionEvent(let sessionID, let recorded) = event.payload,
                  sessionID == session.id else { return nil }
            return recorded
        }.sorted { $0.sequence < $1.sequence }
        #expect(detailed.events.count == typedSessionEvents.count)
        #expect(detailed.events.map(\.id) == typedSessionEvents.map(\.id))
        #expect(detailed.events.map(\.sequence) == typedSessionEvents.map(\.sequence))
        #expect(detailed.events.map(\.stage) == typedSessionEvents.map(\.stage))
        #expect(detailed.events.map(\.message) == typedSessionEvents.map(\.message))
        #expect(zip(detailed.events, typedSessionEvents).allSatisfy { left, right in
            abs(left.timestamp.timeIntervalSince(right.timestamp)) < 0.001
        })
        #expect(!detailed.events.contains { $0.message.hasPrefix("Boot-failure diagnosis:") })
        #expect(detailed.failureInsight == nil)
        let audits = events.events.compactMap { event -> GemmaAdvisoryAuditEvent? in
            guard case .gemmaAdvisoryAudit(let audit) = event.payload else { return nil }
            return audit
        }
        #expect(audits.count == 1)
        let audit = try #require(audits.first)
        #expect(audit.subject == .clientSession(sessionID: session.id))
        #expect(audit.operation == .sessionFailureSuggestion)
        #expect(audit.outcome == .failedClosed)
        #expect(audit.executionDisposition == .modelNotInvoked)
        #expect(audit.authorityDisposition == .deterministicEvidenceOnly)
        #expect(audit.reviewRequirement == .notApplicable)
        #expect(!hasAppliedSessionFailureSuggestionAudit(audits))
        #expect(audit.modelBinding.modelIdentitySHA256 == nil)
        await runtime.finishDataPlaneObservationCaptureForTesting()
    }

    @Test("a failed transfer-event append blocks advisory admission and stays visible")
    func failedTransferEventAppendBlocksAdvisoryAdmission() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "pxe-failed-transfer-event-\(UUID().uuidString)",
                isDirectory: true
            )
        let tftpRoot = root.appendingPathComponent("TFTP", isDirectory: true)
        let libraryRoot = root.appendingPathComponent("Library", isDirectory: true)
        try FileManager.default.createDirectory(at: tftpRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: libraryRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CatalogStore(catalogURL: libraryRoot.appendingPathComponent("catalog.sqlite3"))
        try await store.save(ImageCatalog(revision: 1, images: [telemetryReadyImage()]))

        let source = SessionFailureInferenceSpy(
            binding: GemmaAdvisoryExecutionBinding(
                permitsModelInvocation: true,
                assistanceStatusRevision: 51,
                modelIdentitySHA256: serviceTelemetryGemmaModelIdentity
            ),
            verdict: nil
        )
        let runtime = DaemonServiceRuntime(baseRoot: root, failureInsightSource: source)
        _ = try await runtime.beginDataPlaneObservationCaptureForTesting(tftpRoot: tftpRoot)
        let macAddress = try MACAddress("02:00:00:00:00:59")
        let ipAddress = try IPv4Address("192.168.50.59")
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.discovered(
            macAddress: macAddress
        )))
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.offered(
            macAddress: macAddress,
            ipAddress: ipAddress
        )))
        await runtime.failNextHTTPTransferEventPersistenceForTesting()
        await runtime.consumeDataPlaneObservationForTesting(.http(.init(
            phase: .failed,
            remoteAddress: ipAddress.rawValue,
            resource: .init(kind: .menu),
            bytesTransferred: 0,
            elapsedNanoseconds: 5_000_000,
            activeTransferCount: 0
        )))
        try await waitForFailureInsightPendingAudits(runtime)

        let warning =
            "Deterministic event history is incomplete: an HTTP transfer failure event could not be durably confirmed."
        let failedSnapshot = try await runtime.telemetrySnapshotForTesting()
        let session = try #require(failedSnapshot.sessions.value?.first)
        #expect(failedSnapshot.statusMessage == warning)
        #expect(await runtime.failureInsightPendingAuditCountForTesting() == 0)
        #expect(source.invocationCount == 0)
        #expect(source.bindingReadCount == 0)
        #expect(source.modelIdentityReadCount == 0)

        let journal = ServiceEventJournal(
            databaseURL: root.appendingPathComponent("State/service-events.sqlite3")
        )
        let beforeLaterAudit = try await journal.page(.init())
        #expect(!beforeLaterAudit.events.contains { event in
            guard case .transferObserved(let transfer) = event.payload else { return false }
            return transfer.transport == .http && transfer.sessionID == session.id
        })
        #expect(!beforeLaterAudit.events.contains { event in
            if case .gemmaAdvisoryAudit = event.payload { return true }
            return false
        })

        await runtime.enqueueModelNotInvokedSessionFailureAuditForTesting(
            sessionID: session.id,
            observedAt: Date(timeIntervalSince1970: 2_130_002_000)
        )
        try await waitForFailureInsightPendingAudits(runtime)
        let afterLaterAudit = try await journal.page(.init())
        let audits = afterLaterAudit.events.compactMap { event -> GemmaAdvisoryAuditEvent? in
            guard case .gemmaAdvisoryAudit(let audit) = event.payload else { return nil }
            return audit
        }
        #expect(audits.count == 1)
        #expect(audits.first?.subject == .clientSession(sessionID: session.id))
        #expect(audits.first?.executionDisposition == .modelNotInvoked)

        let recoveredSnapshot = try await runtime.telemetrySnapshotForTesting()
        #expect(recoveredSnapshot.statusMessage == warning)
        #expect(
            recoveredSnapshot.statusMessage?.contains("Injected HTTP transfer-event") != true
        )
        let combined = await runtime.combinedStatusMessageForTesting(
            backendError: String(repeating: "B", count: 8_192)
        )
        #expect(combined?.hasPrefix(warning) == true)
        #expect(combined?.count == 4_096)
        await runtime.finishDataPlaneObservationCaptureForTesting()
    }

    @Test("a configured abstaining source is never invoked for session failure")
    func abstainingFailureInsightSourceIsNotInvoked() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-failure-insight-abstain-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let result = try await exerciseFailureInsightTransfer(
            root: root,
            source: StubFailureInsightSource(verdict: nil, capturedInput: LockedBox(nil)),
            macAddress: try MACAddress("02:00:00:00:00:65"),
            ipAddress: try IPv4Address("192.168.50.65")
        )
        let session = try #require(result.session)
        #expect(session.failureInsight == nil)
        let audits = result.events.events.compactMap { event -> GemmaAdvisoryAuditEvent? in
            guard case .gemmaAdvisoryAudit(let audit) = event.payload else { return nil }
            return audit
        }
        #expect(audits.count == 1)
        let audit = try #require(audits.first)
        #expect(audit.subject == .clientSession(sessionID: session.id))
        #expect(audit.operation == .sessionFailureSuggestion)
        #expect(audit.outcome == .failedClosed)
        #expect(audit.executionDisposition == .modelNotInvoked)
        #expect(audit.authorityDisposition == .deterministicEvidenceOnly)
        #expect(audit.reviewRequirement == .notApplicable)
        #expect(!hasAppliedSessionFailureSuggestionAudit(audits))
        await result.runtime.finishDataPlaneObservationCaptureForTesting()
    }

    @Test("a malformed session-failure source is never invoked and records no private input")
    func malformedFailureInsightSourceIsNotInvoked() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-failure-insight-error-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let privateSentinel = "PRIVATE-PROMPT-AND-PATH-MUST-NOT-PERSIST"
        let captured = LockedBox<(
            stageReached: String?,
            errorDescriptions: [String],
            profileDisplayName: String?
        )>(nil)
        let result = try await exerciseFailureInsightTransfer(
            root: root,
            source: StubFailureInsightSource(
                verdict: nil,
                capturedInput: captured,
                failure: .invalidModelOutput(privateSentinel)
            ),
            macAddress: try MACAddress("02:00:00:00:00:66"),
            ipAddress: try IPv4Address("192.168.50.66")
        )
        #expect(result.session != nil)
        #expect(captured.value == nil)
        let store = CatalogStore(
            catalogURL: root.appendingPathComponent("Library/catalog.sqlite3")
        )
        let session = try #require(
            try await store.catalogMetadataSnapshot().sessions.first
        )
        #expect(session.failureInsight == nil)
        let audits = result.events.events.compactMap { event -> GemmaAdvisoryAuditEvent? in
            guard case .gemmaAdvisoryAudit(let audit) = event.payload else { return nil }
            return audit
        }
        #expect(audits.count == 1)
        let audit = try #require(audits.first)
        #expect(audit.subject == .clientSession(sessionID: session.id))
        #expect(audit.outcome == .failedClosed)
        #expect(audit.executionDisposition == .modelNotInvoked)
        #expect(audit.authorityDisposition == .deterministicEvidenceOnly)
        #expect(audit.reviewRequirement == .notApplicable)
        #expect(!hasAppliedSessionFailureSuggestionAudit(audits))
        let encodedHistory = String(
            decoding: try JSONEncoder().encode(result.events),
            as: UTF8.self
        )
        #expect(!encodedHistory.contains(privateSentinel))
        let hasAuthoritativeClient = await result.runtime.hasAuthoritativeLazyClientForTesting(
            address: "192.168.50.66"
        )
        #expect(hasAuthoritativeClient)
        await result.runtime.consumeDataPlaneObservationForTesting(.http(.init(
            phase: .completed,
            remoteAddress: "192.168.50.66",
            resource: .init(kind: .menu),
            bytesTransferred: 1_024,
            elapsedNanoseconds: 5_000_000,
            activeTransferCount: 0
        )))
        let continuedTelemetry = try await result.runtime.telemetrySnapshotForTesting()
        #expect(continuedTelemetry.sessions.value != nil)
        #expect(continuedTelemetry.throughput.value?.totalBytesServed == 1_024)
        await result.runtime.finishDataPlaneObservationCaptureForTesting()
    }

    @Test("an unavailable advisory history sink cannot expose a failure insight")
    func failureInsightAuditFailureKeepsDeterministicAuthority() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-failure-insight-audit-failure-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let auditRecorder = CountingThrowingGemmaAuditRecorder()
        let captured = LockedBox<(
            stageReached: String?,
            errorDescriptions: [String],
            profileDisplayName: String?
        )>(nil)
        let result = try await exerciseFailureInsightTransfer(
            root: root,
            source: StubFailureInsightSource(
                verdict: GemmaFailureVerdict(
                    stage: .http,
                    failureClass: "transferFailed",
                    probableCause: "The model produced an unaudited suggestion.",
                    suggestion: "This must not be exposed.",
                    confidence: 0.9
                ),
                capturedInput: captured
            ),
            macAddress: try MACAddress("02:00:00:00:00:68"),
            ipAddress: try IPv4Address("192.168.50.68"),
            auditRecorderOverride: auditRecorder
        )
        let session = try #require(result.session)
        #expect(session.failureInsight == nil)
        #expect(captured.value == nil)
        #expect(await auditRecorder.invocationCount() == 1)
        let attemptedAudits = await auditRecorder.recordedEvents()
        #expect(attemptedAudits.count == 1)
        #expect(attemptedAudits.first?.outcome == .failedClosed)
        #expect(attemptedAudits.first?.executionDisposition == .modelNotInvoked)
        #expect(attemptedAudits.first?.authorityDisposition == .deterministicEvidenceOnly)
        #expect(!hasAppliedSessionFailureSuggestionAudit(attemptedAudits))
        let audits = result.events.events.compactMap { event -> GemmaAdvisoryAuditEvent? in
            guard case .gemmaAdvisoryAudit(let audit) = event.payload else { return nil }
            return audit
        }
        #expect(audits.isEmpty)
        #expect(!hasAppliedSessionFailureSuggestionAudit(audits))
        let store = CatalogStore(
            catalogURL: root.appendingPathComponent("Library/catalog.sqlite3")
        )
        #expect(try await store.catalogMetadataSnapshot().sessions.first?.failureInsight == nil)
        let hasAuthoritativeClient = await result.runtime.hasAuthoritativeLazyClientForTesting(
            address: "192.168.50.68"
        )
        #expect(hasAuthoritativeClient)
        let recovered = try await result.runtime.telemetrySnapshotForTesting()
        #expect(recovered.sessions.availability == .available)
        #expect(recovered.statusMessage?.contains("Advisory history is incomplete") == true)
        await result.runtime.finishDataPlaneObservationCaptureForTesting()
    }

    @Test("an unreadable advisory marker has no snapshot lifecycle authority")
    func unreadableAdvisoryMarkerIsTrustOnlyAndSingleFlight() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "pxe-advisory-marker-unreadable-\(UUID().uuidString)",
                isDirectory: true
            )
        defer { try? FileManager.default.removeItem(at: root) }
        let state = root.appendingPathComponent("State", isDirectory: true)
        let malformedJournal = state.appendingPathComponent(
            "service-events.sqlite3",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: malformedJournal,
            withIntermediateDirectories: true
        )
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o700],
            ofItemAtPath: state.path
        )
        let stateIdentity = try serviceTelemetryFilesystemIdentity(at: state)
        let malformedIdentity = try serviceTelemetryFilesystemIdentity(at: malformedJournal)
        let stateEntries = try FileManager.default.contentsOfDirectory(atPath: state.path).sorted()

        let runtime = DaemonServiceRuntime(baseRoot: root)
        let first = try await runtime.telemetrySnapshotForTesting()
        let second = try await runtime.telemetrySnapshotForTesting()
        let warning =
            "Advisory history trust is unavailable: its durable discontinuity marker could not be read."

        #expect(first.state == .stopped)
        #expect(second.state == .stopped)
        #expect(first.sessions.value?.isEmpty != false)
        #expect(second.sessions.value?.isEmpty != false)
        #expect(first.statusMessage == warning)
        #expect(second.statusMessage == warning)
        #expect(!warning.contains("Event history unavailable"))
        #expect(await runtime.advisoryAuditDiscontinuityHydrationAttemptCountForTesting() == 1)
        #expect(try serviceTelemetryFilesystemIdentity(at: state) == stateIdentity)
        #expect(try serviceTelemetryFilesystemIdentity(at: malformedJournal) == malformedIdentity)
        #expect(
            try FileManager.default.contentsOfDirectory(atPath: state.path).sorted()
                == stateEntries
        )

        let combined = await runtime.combinedStatusMessageForTesting(
            backendError: String(repeating: "B", count: 8_192)
        )
        #expect(combined?.hasPrefix(warning) == true)
        #expect(combined?.count == 4_096)

        await runtime.enqueueModelNotInvokedSessionFailureAuditForTesting(
            sessionID: UUID(),
            observedAt: Date(timeIntervalSince1970: 2_130_001_000)
        )
        try await waitForFailureInsightPendingAudits(runtime)
        let afterUnconfirmedAppend = try await runtime.telemetrySnapshotForTesting()
        #expect(afterUnconfirmedAppend.state == .stopped)
        #expect(afterUnconfirmedAppend.sessions.value?.isEmpty != false)
        #expect(
            afterUnconfirmedAppend.statusMessage?.hasPrefix(
                "Advisory history is incomplete, but its durable discontinuity marker could not be confirmed."
            ) == true
        )
    }

    @Test("a stale absent hydration cannot clear a concurrently persisted marker")
    func staleAbsentHydrationCannotClearNewerMarker() async throws {
        try await assertStaleHydrationCannotDowngradeNewerMarker(outcome: .absent)
    }

    @Test("a stale failed hydration cannot downgrade a concurrently persisted marker")
    func staleFailedHydrationCannotDowngradeNewerMarker() async throws {
        try await assertStaleHydrationCannotDowngradeNewerMarker(outcome: .failure)
    }

    private func assertStaleHydrationCannotDowngradeNewerMarker(
        outcome: SuspendedAdvisoryHydrationOutcome
    ) async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "pxe-stale-advisory-hydration-\(outcome.rawValue)-\(UUID().uuidString)",
                isDirectory: true
            )
        defer { try? FileManager.default.removeItem(at: root) }
        let suspendedRead = SuspendedAdvisoryHydrationRead(outcome: outcome)
        let runtime = DaemonServiceRuntime(baseRoot: root)
        await runtime.setAdvisoryAuditDiscontinuityHydrationReadForTesting {
            try await suspendedRead.read()
        }

        async let snapshotLoad = runtime.telemetrySnapshotForTesting()
        await suspendedRead.waitUntilReadStarted()
        let observedAt = Date(timeIntervalSince1970: 2_130_003_000)
        await runtime.persistAdvisoryAuditDiscontinuityForTesting(
            cause: .queueCapacityExceeded,
            observedAt: observedAt
        )
        await suspendedRead.release()
        let snapshot = try await snapshotLoad

        let warning =
            "Advisory history is incomplete: one or more model-not-invoked session-failure audits were dropped at bounded queue capacity."
        #expect(snapshot.state == .stopped)
        #expect(snapshot.sessions.value?.isEmpty != false)
        #expect(snapshot.statusMessage?.hasPrefix(warning) == true)
        #expect(snapshot.statusMessage?.contains("could not be read") != true)
        #expect(snapshot.statusMessage?.contains("could not be confirmed") != true)
        #expect(snapshot.statusMessage?.contains("Event history unavailable") != true)
        #expect(await runtime.advisoryAuditDiscontinuityHydrationAttemptCountForTesting() == 1)

        let journal = ServiceEventJournal(
            databaseURL: root.appendingPathComponent("State/service-events.sqlite3")
        )
        #expect(
            try await journal.advisoryAuditDiscontinuity()
                == .init(cause: .queueCapacityExceeded, observedAt: observedAt)
        )
        let combined = await runtime.combinedStatusMessageForTesting(
            backendError: String(repeating: "B", count: 8_192)
        )
        #expect(combined?.hasPrefix(warning) == true)
        #expect(combined?.count == 4_096)

        let reopened = DaemonServiceRuntime(baseRoot: root)
        let restarted = try await reopened.telemetrySnapshotForTesting()
        #expect(restarted.state == .stopped)
        #expect(restarted.statusMessage?.hasPrefix(warning) == true)
        #expect(restarted.statusMessage?.contains("could not be read") != true)
        #expect(restarted.statusMessage?.contains("Event history unavailable") != true)
    }

    @Test("an invalid model identity is omitted from a model-not-invoked failure audit")
    func invalidFailureInsightModelIdentityIsOmitted() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-failure-insight-unbound-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let verdict = GemmaFailureVerdict(
            stage: .http,
            failureClass: "transferFailed",
            probableCause: "HTTP boot-resource transfer aborted.",
            suggestion: "Retry the boot.",
            confidence: 0.6
        )
        let captured = LockedBox<(
            stageReached: String?,
            errorDescriptions: [String],
            profileDisplayName: String?
        )>(nil)
        let result = try await exerciseFailureInsightTransfer(
            root: root,
            source: StubFailureInsightSource(
                verdict: verdict,
                capturedInput: captured,
                modelIdentity: "invalid-model-identity"
            ),
            macAddress: try MACAddress("02:00:00:00:00:67"),
            ipAddress: try IPv4Address("192.168.50.67")
        )
        let session = try #require(result.session)
        #expect(session.failureInsight == nil)
        #expect(captured.value == nil)
        let audits = result.events.events.compactMap { event -> GemmaAdvisoryAuditEvent? in
            guard case .gemmaAdvisoryAudit(let audit) = event.payload else { return nil }
            return audit
        }
        #expect(audits.count == 1)
        let audit = try #require(audits.first)
        #expect(audit.subject == .clientSession(sessionID: session.id))
        #expect(audit.outcome == .failedClosed)
        #expect(audit.executionDisposition == .modelNotInvoked)
        #expect(audit.authorityDisposition == .deterministicEvidenceOnly)
        #expect(audit.modelBinding.modelIdentitySHA256 == nil)
        #expect(!hasAppliedSessionFailureSuggestionAudit(audits))
        await result.runtime.finishDataPlaneObservationCaptureForTesting()
    }

    @Test("session errors and profile names never reach the classifier across status changes")
    func sessionFailureEvidenceNeverReachesClassifierAcrossStatusChanges() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-disabled-session-inference-status-\(UUID().uuidString)", isDirectory: true)
        let tftpRoot = root.appendingPathComponent("TFTP", isDirectory: true)
        let libraryRoot = root.appendingPathComponent("Library", isDirectory: true)
        try FileManager.default.createDirectory(at: tftpRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: libraryRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let errorSentinel = "SESSION-ERROR-MUST-NEVER-REACH-THE-CLASSIFIER"
        let profileSentinel = "PROFILE-NAME-MUST-NEVER-REACH-THE-CLASSIFIER"
        let adviceSentinel = "MODEL-ADVICE-MUST-NEVER-PERSIST-OR-BE-EXPOSED"
        let image = telemetryReadyImage()
        let profile = BootProfile(name: profileSentinel, imageID: image.id)
        let store = CatalogStore(catalogURL: libraryRoot.appendingPathComponent("catalog.sqlite3"))
        try await store.save(ImageCatalog(revision: 1, images: [image]))
        _ = try await store.applyCatalogMetadataMutation(.upsertProfile(profile))

        let enabledIdentity = serviceTelemetryGemmaModelIdentity
        let revisedIdentity = String(repeating: "f", count: 64)
        let bindings = [
            GemmaAdvisoryExecutionBinding(
                permitsModelInvocation: true,
                assistanceStatusRevision: 11,
                modelIdentitySHA256: enabledIdentity
            ),
            GemmaAdvisoryExecutionBinding(
                permitsModelInvocation: false,
                assistanceStatusRevision: 12,
                modelIdentitySHA256: nil
            ),
            GemmaAdvisoryExecutionBinding(
                permitsModelInvocation: true,
                assistanceStatusRevision: 13,
                modelIdentitySHA256: revisedIdentity
            ),
        ]
        let source = SessionFailureInferenceSpy(
            binding: bindings[0],
            verdict: GemmaFailureVerdict(
                stage: .http,
                failureClass: "mustNeverApply",
                probableCause: adviceSentinel,
                suggestion: adviceSentinel,
                confidence: 0.99
            )
        )
        let runtime = DaemonServiceRuntime(baseRoot: root, failureInsightSource: source)
        _ = try await runtime.beginDataPlaneObservationCaptureForTesting(tftpRoot: tftpRoot)

        let startedAt = Date(timeIntervalSince1970: 2_120_000_000)
        let session = ClientSession(
            client: ClientIdentity(
                macAddress: try MACAddress("02:00:00:00:22:01"),
                ipAddress: try IPv4Address("192.168.50.122")
            ),
            startedAt: startedAt,
            stage: .tftpBootstrap,
            imageID: image.id,
            profileID: profile.id,
            errorDescription: errorSentinel,
            events: [ClientSessionEvent(
                sequence: 1,
                timestamp: startedAt,
                stage: .tftpBootstrap,
                message: "Deterministic session evidence remains authoritative."
            )]
        )
        #expect(await runtime.installTelemetrySessionForTesting(session))

        for (index, binding) in bindings.enumerated() {
            source.setBinding(binding)
            await runtime.notifyGemmaAssistanceAuthorityChanged()
            await runtime.scheduleFailureInsightForTesting(
                sessionID: session.id,
                observedAt: startedAt.addingTimeInterval(Double(index + 1))
            )
            try await waitForFailureInsightPendingAudits(runtime)
        }

        #expect(source.invocationCount == 0)
        #expect(source.sessionFailureInputs.isEmpty)
        #expect(source.bindingReadCount == 0)
        #expect(source.modelIdentityReadCount == 0)

        let liveSession = try #require(
            try await runtime.telemetrySnapshotForTesting().sessions.value?.first {
                $0.id == session.id
            }
        )
        #expect(liveSession.errorDescription == errorSentinel)
        #expect(liveSession.profileID == profile.id)
        #expect(liveSession.failureInsight == nil)

        let metadata = try await store.catalogMetadataSnapshot()
        let persistedSession = try #require(metadata.sessions.first { $0.id == session.id })
        #expect(metadata.profiles.first { $0.id == profile.id }?.name == profileSentinel)
        #expect(persistedSession.errorDescription == errorSentinel)
        #expect(persistedSession.failureInsight == nil)

        let journal = ServiceEventJournal(
            databaseURL: root.appendingPathComponent("State/service-events.sqlite3")
        )
        let eventPage = try await journal.page(.init())
        let audits = eventPage.events.compactMap { event -> GemmaAdvisoryAuditEvent? in
            guard case .gemmaAdvisoryAudit(let audit) = event.payload else { return nil }
            return audit
        }
        #expect(audits.count == bindings.count)
        #expect(audits.allSatisfy {
            $0.subject == .clientSession(sessionID: session.id)
                && $0.operation == .sessionFailureSuggestion
                && $0.outcome == .failedClosed
                && $0.executionDisposition == .modelNotInvoked
                && $0.authorityDisposition == .deterministicEvidenceOnly
                && $0.reviewRequirement == .notApplicable
        })
        #expect(audits.allSatisfy { $0.modelBinding.modelIdentitySHA256 == nil })
        #expect(!hasAppliedSessionFailureSuggestionAudit(audits))

        let encodedAudits = String(
            decoding: try JSONEncoder().encode(audits),
            as: UTF8.self
        )
        #expect(!encodedAudits.contains(errorSentinel))
        #expect(!encodedAudits.contains(profileSentinel))
        #expect(!encodedAudits.contains(adviceSentinel))
        let encodedSession = String(
            decoding: try JSONEncoder().encode(persistedSession),
            as: UTF8.self
        )
        #expect(!encodedSession.contains(adviceSentinel))

        await runtime.finishDataPlaneObservationCaptureForTesting()
        let reopened = DaemonServiceRuntime(baseRoot: root)
        let reopenedSession = try #require(
            try await reopened.telemetrySnapshotForTesting().sessions.value?.first {
                $0.id == session.id
            }
        )
        #expect(reopenedSession.failureInsight == nil)
    }

    @Test("Stop closes failure-advice admission before a gated deterministic drain resumes")
    func stopClosesFailureAdviceBeforeGatedDrainResumes() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-failure-insight-stop-gate-\(UUID().uuidString)", isDirectory: true)
        let tftpRoot = root.appendingPathComponent("TFTP", isDirectory: true)
        try FileManager.default.createDirectory(at: tftpRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let source = CountingFailureInsightSource(verdict: GemmaFailureVerdict(
            stage: .http,
            failureClass: "mustNotRun",
            probableCause: "Stop already closed the advisory epoch.",
            confidence: 0.5
        ))
        let runtime = DaemonServiceRuntime(baseRoot: root, failureInsightSource: source)
        let ingress = try await runtime.beginDataPlaneObservationCaptureForTesting(
            tftpRoot: tftpRoot
        )
        let macAddress = try MACAddress("02:00:00:00:00:75")
        let ipAddress = try IPv4Address("192.168.50.75")
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.discovered(
            macAddress: macAddress
        )))
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.offered(
            macAddress: macAddress,
            ipAddress: ipAddress
        )))

        await runtime.beginHeldTelemetrySessionPersistenceForTesting()
        ingress.yield(.http(.init(
            phase: .failed,
            remoteAddress: ipAddress.rawValue,
            resource: .init(kind: .menu),
            bytesTransferred: 0,
            elapsedNanoseconds: 1_000_000,
            activeTransferCount: 0
        )))
        var drainReachedGate = false
        for _ in 0..<300 {
            if await runtime.telemetrySessionPersistenceWaiterCountForTesting() == 1 {
                drainReachedGate = true
                break
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(drainReachedGate)

        let finished = LockedBox(false)
        let finishTask = Task {
            await runtime.finishDataPlaneObservationCaptureForTesting()
            finished.set(true)
        }
        var admissionClosedBeforeDrain = false
        for _ in 0..<300 {
            if await runtime.failureInsightAdmissionIsOpenForTesting() == false {
                admissionClosedBeforeDrain = true
                break
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(admissionClosedBeforeDrain)
        #expect(finished.value == false)

        await runtime.endHeldTelemetrySessionPersistenceForTesting()
        await finishTask.value

        #expect(await source.invocationCount() == 0)
        #expect(await runtime.failureInsightPendingAuditCountForTesting() == 0)
        let store = CatalogStore(
            catalogURL: root.appendingPathComponent("Library/catalog.sqlite3")
        )
        let persisted = try #require(try await store.catalogMetadataSnapshot().sessions.first)
        #expect(persisted.endedAt != nil)
        #expect(persisted.events.contains { $0.message == "HTTP boot-resource transfer failed." })
        #expect(persisted.events.contains {
            $0.message == "PXE service observation stopped in a deterministic test."
        })
        #expect(persisted.failureInsight == nil)

        let journal = ServiceEventJournal(
            databaseURL: root.appendingPathComponent("State/service-events.sqlite3")
        )
        let audits = try await journal.page(.init()).events.compactMap {
            event -> GemmaAdvisoryAuditEvent? in
            guard case .gemmaAdvisoryAudit(let audit) = event.payload else { return nil }
            return audit
        }
        #expect(audits.isEmpty)
        #expect(!hasAppliedSessionFailureSuggestionAudit(audits))
    }

    @Test("a failed deterministic session upsert closes advice for the capture")
    func failedDeterministicSessionUpsertClosesFailureAdvice() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-failure-insight-upsert-failure-\(UUID().uuidString)", isDirectory: true)
        let tftpRoot = root.appendingPathComponent("TFTP", isDirectory: true)
        try FileManager.default.createDirectory(at: tftpRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let source = CountingFailureInsightSource(verdict: GemmaFailureVerdict(
            stage: .http,
            failureClass: "mustNotRun",
            probableCause: "Deterministic evidence is incomplete.",
            confidence: 0.5
        ))
        let runtime = DaemonServiceRuntime(baseRoot: root, failureInsightSource: source)
        _ = try await runtime.beginDataPlaneObservationCaptureForTesting(tftpRoot: tftpRoot)
        let macAddress = try MACAddress("02:00:00:00:00:76")
        let ipAddress = try IPv4Address("192.168.50.76")
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.discovered(
            macAddress: macAddress
        )))
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.offered(
            macAddress: macAddress,
            ipAddress: ipAddress
        )))

        await runtime.failNextDeterministicTelemetrySessionPersistenceForTesting()
        await runtime.consumeDataPlaneObservationForTesting(.http(.init(
            phase: .failed,
            remoteAddress: ipAddress.rawValue,
            resource: .init(kind: .menu),
            bytesTransferred: 0,
            elapsedNanoseconds: 1_000_000,
            activeTransferCount: 0
        )))
        await runtime.consumeDataPlaneObservationForTesting(.http(.init(
            phase: .completed,
            remoteAddress: ipAddress.rawValue,
            resource: .init(kind: .menu),
            bytesTransferred: 4_096,
            elapsedNanoseconds: 2_000_000,
            activeTransferCount: 0
        )))

        let snapshot = try await runtime.telemetrySnapshotForTesting()
        #expect(snapshot.sessions.availability == .unavailable)
        #expect(snapshot.sessions.value == nil)
        #expect(snapshot.throughput.value?.totalBytesServed == nil)
        #expect(await runtime.failureInsightAdmissionIsOpenForTesting() == false)
        #expect(await source.invocationCount() == 0)

        let store = CatalogStore(
            catalogURL: root.appendingPathComponent("Library/catalog.sqlite3")
        )
        let persisted = try #require(try await store.catalogMetadataSnapshot().sessions.first)
        #expect(persisted.events.contains { $0.message == "HTTP boot-resource transfer completed." })
        #expect(!persisted.events.contains { $0.message == "HTTP boot-resource transfer failed." })
        #expect(persisted.failureInsight == nil)
        let journal = ServiceEventJournal(
            databaseURL: root.appendingPathComponent("State/service-events.sqlite3")
        )
        let audits = try await journal.page(.init()).events.compactMap {
            event -> GemmaAdvisoryAuditEvent? in
            guard case .gemmaAdvisoryAudit(let audit) = event.payload else { return nil }
            return audit
        }
        #expect(audits.isEmpty)
        #expect(!hasAppliedSessionFailureSuggestionAudit(audits))
        await runtime.finishDataPlaneObservationCaptureForTesting()
    }

    @Test("the 257th pending advisory audit leaves a sticky gap after later appends succeed")
    func advisoryAuditCapacityGapStaysVisibleAfterRecovery() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-failure-insight-bounded-audit-\(UUID().uuidString)", isDirectory: true)
        let tftpRoot = root.appendingPathComponent("TFTP", isDirectory: true)
        try FileManager.default.createDirectory(at: tftpRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let source = SessionFailureInferenceSpy(
            binding: GemmaAdvisoryExecutionBinding(
                permitsModelInvocation: true,
                assistanceStatusRevision: 21,
                modelIdentitySHA256: serviceTelemetryGemmaModelIdentity
            ),
            verdict: nil
        )
        let auditRecorder = SuspendedGemmaAuditRecorder()
        let runtime = DaemonServiceRuntime(baseRoot: root, failureInsightSource: source)
        _ = try await runtime.beginDataPlaneObservationCaptureForTesting(
            tftpRoot: tftpRoot
        )
        await runtime.setGemmaAdvisoryAuditRecorderForTesting(auditRecorder)

        let observedAt = Date(timeIntervalSince1970: 2_130_000_000)
        let deterministicSession = ClientSession(
            client: ClientIdentity(
                macAddress: try MACAddress("02:00:00:02:00:01"),
                ipAddress: try IPv4Address("192.168.52.1")
            ),
            startedAt: observedAt,
            stage: .tftpBootstrap,
            events: [ClientSessionEvent(
                sequence: 1,
                timestamp: observedAt,
                stage: .tftpBootstrap,
                message: "Deterministic telemetry remains available during advisory saturation."
            )]
        )
        #expect(await runtime.installTelemetrySessionForTesting(deterministicSession))

        let pendingAuditCapacity = await runtime.failureInsightPendingAuditCapacityForTesting()
        #expect(pendingAuditCapacity == 256)
        let subjectIDs = (0..<(pendingAuditCapacity + 2)).map { _ in UUID() }
        for index in 0..<pendingAuditCapacity {
            await runtime.enqueueModelNotInvokedSessionFailureAuditForTesting(
                sessionID: subjectIDs[index],
                observedAt: observedAt.addingTimeInterval(Double(index))
            )
        }
        await auditRecorder.waitUntilInvoked()
        #expect(await runtime.failureInsightPendingAuditCountForTesting() == pendingAuditCapacity)
        #expect(
            await runtime.failureInsightMaximumObservedPendingAuditCountForTesting()
                == pendingAuditCapacity
        )

        let droppedSubjectID = subjectIDs[pendingAuditCapacity]
        await runtime.enqueueModelNotInvokedSessionFailureAuditForTesting(
            sessionID: droppedSubjectID,
            observedAt: observedAt.addingTimeInterval(Double(pendingAuditCapacity))
        )
        #expect(await runtime.failureInsightPendingAuditCountForTesting() == pendingAuditCapacity)
        let saturated = try await runtime.telemetrySnapshotForTesting()
        #expect(saturated.sessions.availability == .available)
        #expect(saturated.sessions.value?.contains { $0.id == deterministicSession.id } == true)
        #expect(saturated.statusMessage?.contains("Advisory history is incomplete") == true)
        #expect(saturated.statusMessage?.contains("observations were dropped") != true)

        await auditRecorder.release()
        try await waitForFailureInsightPendingAudits(runtime)
        #expect(await auditRecorder.recordedEvents().count == pendingAuditCapacity)

        let laterSubjectID = subjectIDs[pendingAuditCapacity + 1]
        await runtime.enqueueModelNotInvokedSessionFailureAuditForTesting(
            sessionID: laterSubjectID,
            observedAt: observedAt.addingTimeInterval(Double(pendingAuditCapacity + 1))
        )
        try await waitForFailureInsightPendingAudits(runtime)
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.discovered(
            macAddress: try MACAddress("02:00:00:02:00:02")
        )))

        let recordedAudits = await auditRecorder.recordedEvents()
        #expect(recordedAudits.count == pendingAuditCapacity + 1)
        #expect(recordedAudits.allSatisfy {
            $0.outcome == .failedClosed
                && $0.executionDisposition == .modelNotInvoked
                && $0.authorityDisposition == .deterministicEvidenceOnly
                && $0.modelBinding.modelIdentitySHA256 == nil
        })
        #expect(!recordedAudits.contains {
            $0.subject == .clientSession(sessionID: droppedSubjectID)
        })
        #expect(recordedAudits.contains {
            $0.subject == .clientSession(sessionID: laterSubjectID)
        })
        #expect(!hasAppliedSessionFailureSuggestionAudit(recordedAudits))
        #expect(source.invocationCount == 0)
        #expect(source.bindingReadCount == 0)
        #expect(source.modelIdentityReadCount == 0)

        let recovered = try await runtime.telemetrySnapshotForTesting()
        #expect(recovered.sessions.availability == .available)
        #expect(recovered.sessions.value?.contains { $0.id == deterministicSession.id } == true)
        #expect(recovered.statusMessage?.contains("Advisory history is incomplete") == true)
        await runtime.finishDataPlaneObservationCaptureForTesting()
        try await waitForFailureInsightPendingAudits(runtime)

        let reopened = DaemonServiceRuntime(baseRoot: root)
        let restarted = try await reopened.telemetrySnapshotForTesting()
        #expect(restarted.sessions.availability == .stale)
        #expect(restarted.sessions.value?.contains { $0.id == deterministicSession.id } == true)
        #expect(restarted.statusMessage?.contains("Advisory history is incomplete") == true)
        let coexistence = await reopened.combinedStatusMessageForTesting(
            backendError: String(repeating: "B", count: 8_192)
        )
        #expect(coexistence?.hasPrefix("Advisory history is incomplete") == true)
        #expect(coexistence?.count == 4_096)
    }

    @Test("Stop stays bounded because a non-cooperative session classifier is never invoked")
    func stopDoesNotInvokeOrAwaitSessionFailureClassifier() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-failure-insight-end-\(UUID().uuidString)", isDirectory: true)
        let tftpRoot = root.appendingPathComponent("TFTP", isDirectory: true)
        try FileManager.default.createDirectory(at: tftpRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let verdict = GemmaFailureVerdict(
            stage: .http,
            failureClass: "transferFailed",
            probableCause: "The transfer stopped.",
            confidence: 0.4
        )
        let source = SuspendedFailureInsightSource(verdict: verdict)
        let runtime = DaemonServiceRuntime(
            baseRoot: root,
            failureInsightSource: source
        )
        _ = try await runtime.beginDataPlaneObservationCaptureForTesting(tftpRoot: tftpRoot)
        let macAddress = try MACAddress("02:00:00:00:00:62")
        let ipAddress = try IPv4Address("192.168.50.62")
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.discovered(macAddress: macAddress)))
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.offered(
            macAddress: macAddress,
            ipAddress: ipAddress
        )))
        await runtime.consumeDataPlaneObservationForTesting(.http(.init(
            phase: .failed,
            remoteAddress: ipAddress.rawValue,
            resource: .init(kind: .menu),
            bytesTransferred: 0,
            elapsedNanoseconds: 5_000_000,
            activeTransferCount: 0
        )))
        try await waitForFailureInsightPendingAudits(runtime)
        #expect(await source.invocationCount() == 0)

        let finished = LockedBox(false)
        let clock = ContinuousClock()
        let startedAt = clock.now
        let finishTask = Task {
            await runtime.finishDataPlaneObservationCaptureForTesting()
            finished.set(true)
        }
        for _ in 0..<200 where finished.value != true {
            try await Task.sleep(for: .milliseconds(10))
        }
        let finishedWithoutSourceRelease = finished.value == true
        if !finishedWithoutSourceRelease {
            await source.release()
        }
        await finishTask.value
        #expect(finishedWithoutSourceRelease)
        #expect(startedAt.duration(to: clock.now) < .seconds(2))

        let snapshot = try await runtime.telemetrySnapshotForTesting()
        let session = try #require(snapshot.sessions.value?.first)
        #expect(session.endedAt != nil)
        #expect(session.stage == .ipxeMenu)
        #expect(session.failureInsight == nil)

        await source.release()
        try await waitForFailureInsightPendingAudits(runtime)
        let lateSnapshot = try await runtime.telemetrySnapshotForTesting()
        #expect(lateSnapshot.sessions.value?.first?.failureInsight == nil)
        let journal = ServiceEventJournal(
            databaseURL: root.appendingPathComponent("State/service-events.sqlite3")
        )
        let audits = try await journal.page(.init()).events.compactMap {
            event -> GemmaAdvisoryAuditEvent? in
            guard case .gemmaAdvisoryAudit(let audit) = event.payload else { return nil }
            return audit
        }
        #expect(audits.count == 1)
        #expect(audits.first?.outcome == .failedClosed)
        #expect(audits.first?.executionDisposition == .modelNotInvoked)
        #expect(!hasAppliedSessionFailureSuggestionAudit(audits))
    }

    @Test("a classifier that would suspend is never invoked and cannot stall telemetry drain")
    func disabledSessionClassifierCannotStallDeterministicTelemetry() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-failure-insight-drain-\(UUID().uuidString)", isDirectory: true)
        let tftpRoot = root.appendingPathComponent("TFTP", isDirectory: true)
        try FileManager.default.createDirectory(at: tftpRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let source = SuspendedFailureInsightSource(verdict: GemmaFailureVerdict(
            stage: .http,
            failureClass: "lateResult",
            probableCause: "This result must be discarded.",
            confidence: 0.5
        ))
        let runtime = DaemonServiceRuntime(baseRoot: root, failureInsightSource: source)
        let ingress = try await runtime.beginDataPlaneObservationCaptureForTesting(tftpRoot: tftpRoot)
        let macAddress = try MACAddress("02:00:00:00:00:72")
        let ipAddress = try IPv4Address("192.168.50.72")
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.discovered(
            macAddress: macAddress
        )))
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.offered(
            macAddress: macAddress,
            ipAddress: ipAddress
        )))
        await runtime.consumeDataPlaneObservationForTesting(.http(.init(
            phase: .failed,
            remoteAddress: ipAddress.rawValue,
            resource: .init(kind: .menu),
            bytesTransferred: 0,
            elapsedNanoseconds: 1_000_000,
            activeTransferCount: 0
        )))

        for index in 0...BoundedDataPlaneObservationIngress.maximumBufferedObservations {
            ingress.yield(.dnsmasq(.discovered(macAddress: macAddress)))
            if index.isMultiple(of: 8) {
                try await Task.sleep(for: .milliseconds(1))
            }
        }
        let secondMAC = try MACAddress("02:00:00:00:00:74")
        let secondIP = try IPv4Address("192.168.50.74")
        ingress.yield(.dnsmasq(.discovered(macAddress: secondMAC)))
        ingress.yield(.dnsmasq(.offered(macAddress: secondMAC, ipAddress: secondIP)))
        ingress.yield(.http(.init(
            phase: .failed,
            remoteAddress: secondIP.rawValue,
            resource: .init(kind: .menu),
            bytesTransferred: 0,
            elapsedNanoseconds: 2_000_000,
            activeTransferCount: 0
        )))
        ingress.yield(.http(.init(
            phase: .failed,
            remoteAddress: ipAddress.rawValue,
            resource: .init(kind: .menu),
            bytesTransferred: 0,
            elapsedNanoseconds: 2_000_000,
            activeTransferCount: 0
        )))
        ingress.yield(.http(.init(
            phase: .completed,
            remoteAddress: ipAddress.rawValue,
            resource: .init(kind: .menu),
            bytesTransferred: 2_048,
            elapsedNanoseconds: 2_000_000,
            activeTransferCount: 0
        )))

        let finished = LockedBox(false)
        let finishTask = Task {
            await runtime.finishDataPlaneObservationCaptureForTesting()
            finished.set(true)
        }
        for _ in 0..<500 where finished.value != true {
            try await Task.sleep(for: .milliseconds(10))
        }
        let finishedWithoutSourceRelease = finished.value == true
        if !finishedWithoutSourceRelease {
            await source.release()
        }
        await finishTask.value
        #expect(finishedWithoutSourceRelease)

        let drained = try await runtime.telemetrySnapshotForTesting()
        #expect(drained.sessions.availability == .stale)
        #expect(drained.throughput.availability == .stale)
        #expect(drained.throughput.value?.totalBytesServed == 2_048)
        #expect(drained.statusMessage?.contains("observations were dropped") != true)
        #expect(await source.invocationCount() == 0)
        try await waitForFailureInsightPendingAudits(runtime)
        await runtime.disableSensitiveReadAuthorizationForTesting()
        let eventResponse = await runtime.handle(
            DaemonXPCRequest(payload: .listServiceEvents(.init())),
            client: DaemonXPCClientIdentity(
                processIdentifier: 94,
                effectiveUserIdentifier: 501
            )
        )
        guard case .success(.serviceEventsListed(let eventPage)) = eventResponse.result else {
            Issue.record("Expected the bounded advisory audit page.")
            await source.release()
            return
        }
        let audits = eventPage.events.compactMap { event -> GemmaAdvisoryAuditEvent? in
            guard case .gemmaAdvisoryAudit(let audit) = event.payload else { return nil }
            return audit
        }
        #expect(!audits.isEmpty)
        #expect(audits.allSatisfy {
            $0.outcome == .failedClosed
                && $0.executionDisposition == .modelNotInvoked
        })
        #expect(!hasAppliedSessionFailureSuggestionAudit(audits))

        await source.release()
        let stopped = try await runtime.telemetrySnapshotForTesting()
        #expect(stopped.sessions.availability == .stale)
        #expect(stopped.sessions.value?.first?.failureInsight == nil)
    }

    @Test("disabled session inference starts no timeout work and records model-not-invoked")
    func disabledFailureInsightStartsNoTimeoutWork() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-failure-insight-timeout-\(UUID().uuidString)", isDirectory: true)
        let tftpRoot = root.appendingPathComponent("TFTP", isDirectory: true)
        try FileManager.default.createDirectory(at: tftpRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let source = SuspendedFailureInsightSource(verdict: GemmaFailureVerdict(
            stage: .http,
            failureClass: "tooLate",
            probableCause: "The bounded deadline already expired.",
            confidence: 0.5
        ))
        let runtime = DaemonServiceRuntime(baseRoot: root, failureInsightSource: source)
        _ = try await runtime.beginDataPlaneObservationCaptureForTesting(tftpRoot: tftpRoot)
        let macAddress = try MACAddress("02:00:00:00:00:73")
        let ipAddress = try IPv4Address("192.168.50.73")
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.discovered(
            macAddress: macAddress
        )))
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.offered(
            macAddress: macAddress,
            ipAddress: ipAddress
        )))
        await runtime.consumeDataPlaneObservationForTesting(.http(.init(
            phase: .failed,
            remoteAddress: ipAddress.rawValue,
            resource: .init(kind: .menu),
            bytesTransferred: 0,
            elapsedNanoseconds: 1_000_000,
            activeTransferCount: 0
        )))
        try await waitForFailureInsightPendingAudits(runtime)
        #expect(await source.invocationCount() == 0)
        let journal = ServiceEventJournal(
            databaseURL: root.appendingPathComponent("State/service-events.sqlite3")
        )
        let page = try await journal.page(.init())
        let finalAudits = page.events.compactMap { event -> GemmaAdvisoryAuditEvent? in
            guard case .gemmaAdvisoryAudit(let audit) = event.payload else { return nil }
            return audit
        }
        #expect(finalAudits.count == 1)
        #expect(finalAudits.first?.outcome == .failedClosed)
        #expect(finalAudits.first?.executionDisposition == .modelNotInvoked)
        #expect(!hasAppliedSessionFailureSuggestionAudit(finalAudits))
        #expect(try await runtime.telemetrySnapshotForTesting().sessions.availability == .available)
        #expect(try await runtime.telemetrySnapshotForTesting().sessions.value?.first?.failureInsight == nil)
        await source.release()
        await runtime.finishDataPlaneObservationCaptureForTesting()
    }

    @Test("a nil insight source leaves failed sessions untouched")
    func nilInsightSourceLeavesFailedSessionsUntouched() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-no-insight-\(UUID().uuidString)", isDirectory: true)
        let tftpRoot = root.appendingPathComponent("TFTP", isDirectory: true)
        try FileManager.default.createDirectory(at: tftpRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let runtime = DaemonServiceRuntime(baseRoot: root)
        _ = try await runtime.beginDataPlaneObservationCaptureForTesting(tftpRoot: tftpRoot)
        let macAddress = try MACAddress("02:00:00:00:00:63")
        let ipAddress = try IPv4Address("192.168.50.63")
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.discovered(macAddress: macAddress)))
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.offered(
            macAddress: macAddress,
            ipAddress: ipAddress
        )))
        await runtime.consumeDataPlaneObservationForTesting(.http(.init(
            phase: .failed,
            remoteAddress: ipAddress.rawValue,
            resource: .init(kind: .menu),
            bytesTransferred: 0,
            elapsedNanoseconds: 5_000_000,
            activeTransferCount: 0
        )))

        let snapshot = try await runtime.telemetrySnapshotForTesting()
        let session = try #require(snapshot.sessions.value?.first)
        #expect(session.failureInsight == nil)
        #expect(session.errorDescription == nil)
        await runtime.finishDataPlaneObservationCaptureForTesting()
    }

    @Test("a configured verdict source is never invoked across the durable session round-trip")
    func configuredFailureVerdictSourceIsNotInvokedAcrossRoundTrip() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-insight-durable-\(UUID().uuidString)", isDirectory: true)
        let tftpRoot = root.appendingPathComponent("TFTP", isDirectory: true)
        try FileManager.default.createDirectory(at: tftpRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let bootstrap = tftpRoot.appendingPathComponent("snponly-unsigned.efi")
        try Data(repeating: 0xA5, count: 512).write(to: bootstrap)

        let verdict = GemmaFailureVerdict(
            stage: .tftp,
            failureClass: "noBoot",
            probableCause: "The client never requested a boot script.",
            confidence: 0.4
        )
        let captured = LockedBox<(
            stageReached: String?,
            errorDescriptions: [String],
            profileDisplayName: String?
        )>(nil)
        let runtime = DaemonServiceRuntime(
            baseRoot: root,
            failureInsightSource: StubFailureInsightSource(
                verdict: verdict,
                capturedInput: captured
            )
        )
        _ = try await runtime.beginDataPlaneObservationCaptureForTesting(tftpRoot: tftpRoot)
        let macAddress = try MACAddress("02:00:00:00:00:64")
        let ipAddress = try IPv4Address("192.168.50.64")
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.discovered(macAddress: macAddress)))
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.offered(
            macAddress: macAddress,
            ipAddress: ipAddress
        )))
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.tftpCompleted(
            ipAddress: ipAddress,
            absolutePath: bootstrap.path
        )))
        let liveSessionID = try #require(
            try await runtime.telemetrySnapshotForTesting().sessions.value?.first?.id
        )
        await runtime.scheduleFailureInsightForTesting(
            sessionID: liveSessionID,
            observedAt: Date()
        )
        try await waitForFailureInsightPendingAudits(runtime)
        #expect(captured.value == nil)
        #expect(
            try await runtime.telemetrySnapshotForTesting()
                .sessions.value?.first?.failureInsight == nil
        )
        await runtime.finishDataPlaneObservationCaptureForTesting()

        // A reopened runtime has no advisory payload to hydrate and adds no
        // synthetic row to deterministic session history.
        let reopened = DaemonServiceRuntime(baseRoot: root)
        let persisted = try await reopened.telemetrySnapshotForTesting()
        let session = try #require(persisted.sessions.value?.first)
        #expect(session.failureInsight == nil)
        #expect(session.stage == .tftpBootstrap)
        #expect(session.endedAt != nil)
        let store = CatalogStore(catalogURL: root.appendingPathComponent("Library/catalog.sqlite3"))
        let detailed = try #require(
            try await store.catalogMetadataSnapshot().sessions.first { $0.id == session.id }
        )
        #expect(detailed.failureInsight == nil)
        #expect(!detailed.events.contains { $0.message.hasPrefix("Boot-failure diagnosis:") })
        let journal = ServiceEventJournal(
            databaseURL: root.appendingPathComponent("State/service-events.sqlite3")
        )
        let audits = try await journal.page(.init()).events.compactMap {
            event -> GemmaAdvisoryAuditEvent? in
            guard case .gemmaAdvisoryAudit(let audit) = event.payload else { return nil }
            return audit
        }
        #expect(audits.count == 1)
        #expect(audits.first?.outcome == .failedClosed)
        #expect(audits.first?.executionDisposition == .modelNotInvoked)
        #expect(!hasAppliedSessionFailureSuggestionAudit(audits))
    }

    @Test("restart durably scrubs a pre-existing persisted failure insight without altering events")
    func restartScrubsPreexistingPersistedFailureInsight() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-insight-restart-scrub-\(UUID().uuidString)", isDirectory: true)
        let libraryRoot = root.appendingPathComponent("Library", isDirectory: true)
        try FileManager.default.createDirectory(at: libraryRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let startedAt = Date(timeIntervalSince1970: 2_110_000_000)
        let event = ClientSessionEvent(
            id: UUID(uuidString: "72000000-0000-0000-0000-000000000001")!,
            sequence: 1,
            timestamp: startedAt,
            stage: .ipxeMenu,
            message: "Deterministic retained session evidence."
        )
        let seeded = ClientSession(
            id: UUID(uuidString: "72000000-0000-0000-0000-000000000002")!,
            client: ClientIdentity(
                macAddress: try MACAddress("02:00:00:00:21:01"),
                ipAddress: try IPv4Address("192.168.50.121")
            ),
            startedAt: startedAt,
            endedAt: startedAt.addingTimeInterval(5),
            stage: .ipxeMenu,
            bytesTransferred: 2_048,
            events: [event],
            failureInsight: GemmaFailureVerdict(
                stage: .http,
                failureClass: "legacyCandidate",
                probableCause: "This pre-existing candidate must be scrubbed.",
                suggestion: "This must never be projected after restart.",
                confidence: 0.9
            )
        )
        let store = CatalogStore(catalogURL: libraryRoot.appendingPathComponent("catalog.sqlite3"))
        _ = try await store.applyCatalogMetadataMutation(.upsertSession(seeded))
        #expect(try await store.catalogMetadataSnapshot().sessions.first?.failureInsight != nil)

        let runtime = DaemonServiceRuntime(baseRoot: root)
        // Two initial reads must wait for the same persistence gate as
        // Stop. A delayed scrub cannot overwrite a later terminal record.
        await runtime.beginHeldTelemetrySessionPersistenceForTesting()
        async let firstRead = runtime.telemetrySnapshotForTesting()
        async let secondRead = runtime.telemetrySnapshotForTesting()
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while await runtime.telemetrySessionPersistenceWaiterCountForTesting() < 2,
              ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        let waiting = await runtime.telemetrySessionPersistenceWaiterCountForTesting()
        await runtime.endHeldTelemetrySessionPersistenceForTesting()
        #expect(waiting == 2)
        let (hydrated, concurrent) = try await (firstRead, secondRead)
        #expect(concurrent.sessions == hydrated.sessions)
        let projected = try #require(hydrated.sessions.value?.first)
        #expect(projected.failureInsight == nil)
        #expect(projected.events.isEmpty)

        var expectedPersisted = seeded
        expectedPersisted.failureInsight = nil
        let scrubbed = try #require(
            try await store.catalogMetadataSnapshot().sessions.first { $0.id == seeded.id }
        )
        #expect(scrubbed == expectedPersisted)
        #expect(scrubbed.events == seeded.events)

        let journal = ServiceEventJournal(
            databaseURL: root.appendingPathComponent("State/service-events.sqlite3")
        )
        let audits = try await journal.page(.init()).events.compactMap {
            event -> GemmaAdvisoryAuditEvent? in
            guard case .gemmaAdvisoryAudit(let audit) = event.payload else { return nil }
            return audit
        }
        #expect(audits.isEmpty)
        #expect(!hasAppliedSessionFailureSuggestionAudit(audits))
    }

    @Test("repeated session failures never invoke the configured classifier")
    func repeatedSessionFailuresNeverInvokeConfiguredClassifier() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-insight-repeated-shadow-\(UUID().uuidString)", isDirectory: true)
        let tftpRoot = root.appendingPathComponent("TFTP", isDirectory: true)
        try FileManager.default.createDirectory(at: tftpRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let source = CountingFailureInsightSource(verdict: GemmaFailureVerdict(
            stage: .http,
            failureClass: "shadowOnly",
            probableCause: "The returned verdict is never applied.",
            suggestion: "This text must never enter session persistence.",
            confidence: 0.8
        ))
        let runtime = DaemonServiceRuntime(baseRoot: root, failureInsightSource: source)
        _ = try await runtime.beginDataPlaneObservationCaptureForTesting(tftpRoot: tftpRoot)
        let macAddress = try MACAddress("02:00:00:00:00:77")
        let ipAddress = try IPv4Address("192.168.50.77")
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.discovered(
            macAddress: macAddress
        )))
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.offered(
            macAddress: macAddress,
            ipAddress: ipAddress
        )))
        for _ in 0..<2 {
            await runtime.consumeDataPlaneObservationForTesting(.http(.init(
                phase: .failed,
                remoteAddress: ipAddress.rawValue,
                resource: .init(kind: .menu),
                bytesTransferred: 0,
                elapsedNanoseconds: 1_000_000,
                activeTransferCount: 0
            )))
            try await waitForFailureInsightPendingAudits(runtime)
        }

        #expect(await source.invocationCount() == 0)
        let live = try await runtime.telemetrySnapshotForTesting()
        #expect(live.sessions.value?.first?.failureInsight == nil)
        let store = CatalogStore(
            catalogURL: root.appendingPathComponent("Library/catalog.sqlite3")
        )
        let persisted = try #require(try await store.catalogMetadataSnapshot().sessions.first)
        #expect(persisted.failureInsight == nil)
        #expect(persisted.events.filter {
            $0.message == "HTTP boot-resource transfer failed."
        }.count == 2)

        let journal = ServiceEventJournal(
            databaseURL: root.appendingPathComponent("State/service-events.sqlite3")
        )
        let audits = try await journal.page(.init()).events.compactMap {
            event -> GemmaAdvisoryAuditEvent? in
            guard case .gemmaAdvisoryAudit(let audit) = event.payload else { return nil }
            return audit
        }
        #expect(audits.count == 2)
        #expect(audits.allSatisfy {
            $0.operation == .sessionFailureSuggestion
                && $0.outcome == .failedClosed
                && $0.executionDisposition == .modelNotInvoked
                && $0.authorityDisposition == .deterministicEvidenceOnly
                && $0.reviewRequirement == .notApplicable
        })
        #expect(!hasAppliedSessionFailureSuggestionAudit(audits))

        await runtime.finishDataPlaneObservationCaptureForTesting()
        let reopened = DaemonServiceRuntime(baseRoot: root)
        #expect(
            try await reopened.telemetrySnapshotForTesting()
                .sessions.value?.first?.failureInsight == nil
        )
    }

    @Test("all failure-insight outcomes preserve an exact full deterministic history")
    func failureInsightOutcomesPreserveFullDeterministicHistory() async throws {
        let verdict = GemmaFailureVerdict(
            stage: .http,
            failureClass: "transferFailed",
            probableCause: "HTTP boot-resource transfer aborted.",
            suggestion: "Retry the boot.",
            confidence: 0.6
        )
        let variants: [(
            name: String,
            source: (any GemmaEvidenceClassifying)?,
            auditRecorder: (any GemmaAdvisoryAuditRecording)?
        )] = [
            ("nil-source", nil, nil),
            (
                "throwing-source",
                StubFailureInsightSource(
                    verdict: nil,
                    capturedInput: LockedBox(nil),
                    failure: .invalidModelOutput("private failure detail")
                ),
                nil
            ),
            (
                "abstaining-source",
                StubFailureInsightSource(verdict: nil, capturedInput: LockedBox(nil)),
                nil
            ),
            (
                "configured-verdict-source",
                StubFailureInsightSource(verdict: verdict, capturedInput: LockedBox(nil)),
                nil
            ),
            (
                "unavailable-audit",
                StubFailureInsightSource(verdict: verdict, capturedInput: LockedBox(nil)),
                ThrowingGemmaAuditRecorder()
            )
        ]

        let startedAt = Date(timeIntervalSince1970: 2_100_000_000)
        let endedAt = startedAt.addingTimeInterval(300)
        let sessionID = UUID(uuidString: "71000000-0000-0000-0000-000000000001")!
        let endEventID = UUID(uuidString: "71000000-0000-0000-0000-000000000129")!
        let deploymentRun = DeploymentRunIdentity(
            serviceInstanceID: UUID(uuidString: "71000000-0000-0000-0000-000000000130")!,
            publicationGenerationID: UUID(uuidString: "71000000-0000-0000-0000-000000000131")!,
            catalogRevision: 41
        )
        let seedEvents = (1...128).map { index in
            ClientSessionEvent(
                id: UUID(uuidString: String(
                    format: "71000000-0000-0000-0000-%012d",
                    index
                ))!,
                sequence: UInt64(index),
                timestamp: startedAt.addingTimeInterval(Double(index)),
                stage: .tftpBootstrap,
                message: String(format: "deterministic event %03d", index)
            )
        }
        let terminationEvent = ClientSessionEvent(
            id: endEventID,
            sequence: 129,
            timestamp: endedAt,
            stage: .tftpBootstrap,
            message: "Deterministic test session ended."
        )
        let expectedEvents = Array(seedEvents.dropFirst()) + [terminationEvent]

        for variant in variants {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(
                "pxe-failure-insight-authority-\(variant.name)-\(UUID().uuidString)",
                isDirectory: true
            )
            defer { try? FileManager.default.removeItem(at: root) }
            let tftpRoot = root.appendingPathComponent("TFTP", isDirectory: true)
            try FileManager.default.createDirectory(at: tftpRoot, withIntermediateDirectories: true)
            let runtime = DaemonServiceRuntime(
                baseRoot: root,
                failureInsightSource: variant.source
            )
            _ = try await runtime.beginDataPlaneObservationCaptureForTesting(tftpRoot: tftpRoot)
            await runtime.setActiveDeploymentRunIdentityForTesting(deploymentRun)
            if let auditRecorder = variant.auditRecorder {
                await runtime.setGemmaAdvisoryAuditRecorderForTesting(auditRecorder)
            }
            let seedSession = ClientSession(
                id: sessionID,
                client: ClientIdentity(
                    macAddress: try MACAddress("02:00:00:00:20:01"),
                    ipAddress: try IPv4Address("192.168.50.120")
                ),
                startedAt: startedAt,
                stage: .tftpBootstrap,
                events: seedEvents,
                deploymentRun: deploymentRun
            )
            #expect(await runtime.installTelemetrySessionForTesting(seedSession))
            await runtime.scheduleFailureInsightForTesting(
                sessionID: sessionID,
                observedAt: startedAt.addingTimeInterval(200)
            )
            try await waitForFailureInsightPendingAudits(runtime)
            #expect(await runtime.endTelemetrySessionForTesting(
                id: sessionID,
                reason: terminationEvent.message,
                endedAt: terminationEvent.timestamp,
                eventID: terminationEvent.id
            ))

            let store = CatalogStore(
                catalogURL: root.appendingPathComponent("Library/catalog.sqlite3")
            )
            let session = try #require(
                try await store.catalogMetadataSnapshot().sessions.first
            )
            #expect(session.events == expectedEvents)
            #expect(session.events.count == 128)
            #expect(session.events.map(\.id) == expectedEvents.map(\.id))
            #expect(session.events.map(\.sequence) == expectedEvents.map(\.sequence))
            #expect(session.events.map(\.timestamp) == expectedEvents.map(\.timestamp))
            #expect(session.events.map(\.stage) == expectedEvents.map(\.stage))
            #expect(session.events.map(\.message) == expectedEvents.map(\.message))
            #expect(!session.events.contains { $0.message.hasPrefix("Boot-failure diagnosis:") })
            #expect(session.failureInsight == nil)
            #expect(session.endedAt == endedAt)
            let auditJournal = ServiceEventJournal(
                databaseURL: root.appendingPathComponent("State/service-events.sqlite3")
            )
            let audits = try await auditJournal.page(.init()).events.compactMap {
                event -> GemmaAdvisoryAuditEvent? in
                guard case .gemmaAdvisoryAudit(let audit) = event.payload else { return nil }
                return audit
            }
            #expect(!hasAppliedSessionFailureSuggestionAudit(audits))
            #expect(audits.allSatisfy { $0.executionDisposition == .modelNotInvoked })
            if variant.name == "configured-verdict-source" {
                #expect(audits.count == 1)
                #expect(audits.first?.outcome == .failedClosed)
            }
            await runtime.finishDataPlaneObservationCaptureForTesting()
        }
    }
}

private enum SuspendedAdvisoryHydrationOutcome: String, Sendable {
    case absent
    case failure
}

private actor SuspendedAdvisoryHydrationRead {
    private struct ReadFailure: Error {}

    private let outcome: SuspendedAdvisoryHydrationOutcome
    private var readStarted = false
    private var readStartWaiters: [CheckedContinuation<Void, Never>] = []
    private var releaseContinuation: CheckedContinuation<Void, Never>?
    private var released = false

    init(outcome: SuspendedAdvisoryHydrationOutcome) {
        self.outcome = outcome
    }

    func read() async throws -> ServiceEventJournal.AdvisoryAuditDiscontinuity? {
        readStarted = true
        let waiters = readStartWaiters
        readStartWaiters.removeAll(keepingCapacity: false)
        waiters.forEach { $0.resume() }
        if !released {
            await withCheckedContinuation { continuation in
                releaseContinuation = continuation
            }
        }
        switch outcome {
        case .absent:
            return nil
        case .failure:
            throw ReadFailure()
        }
    }

    func waitUntilReadStarted() async {
        guard !readStarted else { return }
        await withCheckedContinuation { continuation in
            readStartWaiters.append(continuation)
        }
    }

    func release() {
        guard !released else { return }
        released = true
        let continuation = releaseContinuation
        releaseContinuation = nil
        continuation?.resume()
    }
}

private struct ServiceTelemetryFilesystemIdentity: Equatable {
    let device: Int64
    let inode: UInt64
    let fileType: UInt32
    let userIdentifier: UInt32
    let groupIdentifier: UInt32
    let permissions: UInt32
    let linkCount: UInt64
    let byteCount: Int64
    let modifiedSeconds: Int64
    let modifiedNanoseconds: Int64
    let changedSeconds: Int64
    let changedNanoseconds: Int64

    init(_ metadata: stat) {
        device = Int64(metadata.st_dev)
        inode = UInt64(metadata.st_ino)
        fileType = UInt32(metadata.st_mode & S_IFMT)
        userIdentifier = UInt32(metadata.st_uid)
        groupIdentifier = UInt32(metadata.st_gid)
        permissions = UInt32(metadata.st_mode & mode_t(0o7777))
        linkCount = UInt64(metadata.st_nlink)
        byteCount = Int64(metadata.st_size)
        modifiedSeconds = Int64(metadata.st_mtimespec.tv_sec)
        modifiedNanoseconds = Int64(metadata.st_mtimespec.tv_nsec)
        changedSeconds = Int64(metadata.st_ctimespec.tv_sec)
        changedNanoseconds = Int64(metadata.st_ctimespec.tv_nsec)
    }
}

private func serviceTelemetryFilesystemIdentity(
    at url: URL
) throws -> ServiceTelemetryFilesystemIdentity {
    var metadata = stat()
    guard lstat(url.path, &metadata) == 0 else {
        throw ServiceError.catalogCorrupt(
            "Could not inspect the advisory-marker test path."
        )
    }
    return ServiceTelemetryFilesystemIdentity(metadata)
}

private func telemetryReadyImage(id: UUID = UUID()) -> ManagedBootImage {
    ManagedBootImage(
        id: id,
        originalFilename: "ubuntu-24.04.4-live-server-amd64.iso",
        storedFilename: "\(id.uuidString).iso",
        byteCount: 1_024,
        sha256: String(repeating: "a", count: 64),
        importedAt: Date(timeIntervalSince1970: 1_800_000_000),
        classification: ISOClassification(
            family: .ubuntu,
            displayName: "Ubuntu 24.04.4 LTS",
            version: "24.04.4",
            architecture: .x86_64,
            supportedFirmware: [.bios, .uefiX64],
            requiredRelativePaths: ["casper/vmlinuz", "casper/initrd"],
            recipeID: "org.pxestudio.ubuntu.lts",
            kernelArguments: ["ip=dhcp", "boot=casper"]
        ),
        state: .ready
    )
}

private final class HTTPRecordCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [HTTPTransferTelemetryRecord] = []

    var records: [HTTPTransferTelemetryRecord] { lock.withLock { storage } }

    func append(_ record: HTTPTransferTelemetryRecord) {
        lock.withLock { storage.append(record) }
    }
}

private final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: Value?

    init(_ value: Value?) {
        storage = value
    }

    var value: Value? { lock.withLock { storage } }

    func set(_ value: Value) {
        lock.withLock { storage = value }
    }
}

private final class SessionFailureInferenceSpy: GemmaEvidenceClassifying, @unchecked Sendable {
    typealias SessionFailureInput = (
        stageReached: String?,
        errorDescriptions: [String],
        profileDisplayName: String?
    )

    private let lock = NSLock()
    private var binding: GemmaAdvisoryExecutionBinding
    private let verdict: GemmaFailureVerdict?
    private var invocationCountValue = 0
    private var bindingReadCountValue = 0
    private var modelIdentityReadCountValue = 0
    private var sessionFailureInputsValue: [SessionFailureInput] = []

    init(
        binding: GemmaAdvisoryExecutionBinding,
        verdict: GemmaFailureVerdict?
    ) {
        self.binding = binding
        self.verdict = verdict
    }

    var modelIdentity: String? {
        lock.withLock {
            modelIdentityReadCountValue += 1
            return binding.modelIdentitySHA256
        }
    }

    var advisoryExecutionBinding: GemmaAdvisoryExecutionBinding {
        lock.withLock {
            bindingReadCountValue += 1
            return binding
        }
    }

    var invocationCount: Int {
        lock.withLock { invocationCountValue }
    }

    var bindingReadCount: Int {
        lock.withLock { bindingReadCountValue }
    }

    var modelIdentityReadCount: Int {
        lock.withLock { modelIdentityReadCountValue }
    }

    var sessionFailureInputs: [SessionFailureInput] {
        lock.withLock { sessionFailureInputsValue }
    }

    func setBinding(_ binding: GemmaAdvisoryExecutionBinding) {
        lock.withLock { self.binding = binding }
    }

    func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
        lock.withLock { invocationCountValue += 1 }
        return nil
    }

    func interpretSessionFailure(
        stageReached: String?,
        errorDescriptions: [String],
        kernelOutputExcerpt: String?,
        initrdOutputExcerpt: String?,
        profileDisplayName: String?
    ) async throws -> GemmaFailureVerdict? {
        lock.withLock {
            invocationCountValue += 1
            sessionFailureInputsValue.append((
                stageReached,
                errorDescriptions,
                profileDisplayName
            ))
        }
        return verdict
    }
}

private func hasAppliedSessionFailureSuggestionAudit(
    _ audits: [GemmaAdvisoryAuditEvent]
) -> Bool {
    audits.contains { audit in
        audit.operation == .sessionFailureSuggestion
            && (audit.outcome == .suppliedSuggestion
                || audit.executionDisposition == .modelInvoked
                || audit.authorityDisposition == .advisorySupplement)
    }
}

private func waitForFailureInsightPendingAudits(
    _ runtime: DaemonServiceRuntime,
    count expectedCount: Int = 0,
    attempts: Int = 500
) async throws {
    for _ in 0..<attempts {
        if await runtime.failureInsightPendingAuditCountForTesting() == expectedCount {
            return
        }
        try await Task.sleep(for: .milliseconds(10))
    }
    throw ServiceError.invalidConfiguration(
        "Failure-insight terminal audits did not reach the expected bounded count."
    )
}

private func waitForTelemetrySessionEvents(
    _ runtime: DaemonServiceRuntime,
    count expectedCount: Int,
    attempts: Int = 1_000
) async throws {
    for _ in 0..<attempts {
        if await runtime.telemetrySessionEventCountForTesting() == expectedCount {
            return
        }
        try await Task.sleep(for: .milliseconds(10))
    }
    throw ServiceError.invalidConfiguration(
        "Deterministic telemetry did not drain the expected session events."
    )
}

private actor CountingFailureInsightSource: GemmaEvidenceClassifying {
    nonisolated let modelIdentity: String? = serviceTelemetryGemmaModelIdentity

    private let verdict: GemmaFailureVerdict?
    private var invocationCountValue = 0

    init(verdict: GemmaFailureVerdict?) {
        self.verdict = verdict
    }

    func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
        nil
    }

    func interpretSessionFailure(
        stageReached: String?,
        errorDescriptions: [String],
        kernelOutputExcerpt: String?,
        initrdOutputExcerpt: String?,
        profileDisplayName: String?
    ) async throws -> GemmaFailureVerdict? {
        invocationCountValue += 1
        return verdict
    }

    func invocationCount() -> Int {
        invocationCountValue
    }
}

private actor SuspendedFailureInsightSource: GemmaEvidenceClassifying {
    nonisolated let modelIdentity: String? = serviceTelemetryGemmaModelIdentity

    private let verdict: GemmaFailureVerdict?
    private var invocationCountValue = 0
    private var releaseContinuation: CheckedContinuation<Void, Never>?
    private var wasReleased = false

    init(verdict: GemmaFailureVerdict?) {
        self.verdict = verdict
    }

    func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
        nil
    }

    func interpretSessionFailure(
        stageReached: String?,
        errorDescriptions: [String],
        kernelOutputExcerpt: String?,
        initrdOutputExcerpt: String?,
        profileDisplayName: String?
    ) async throws -> GemmaFailureVerdict? {
        invocationCountValue += 1
        if !wasReleased {
            await withCheckedContinuation { continuation in
                releaseContinuation = continuation
            }
        }
        return verdict
    }

    func release() {
        guard !wasReleased else { return }
        wasReleased = true
        let continuation = releaseContinuation
        releaseContinuation = nil
        continuation?.resume()
    }

    func invocationCount() -> Int {
        invocationCountValue
    }
}

private struct StubFailureInsightSource: GemmaEvidenceClassifying {
    let verdict: GemmaFailureVerdict?
    let capturedInput: LockedBox<(stageReached: String?, errorDescriptions: [String], profileDisplayName: String?)>
    let modelIdentity: String?
    let failure: GemmaClassificationError?

    init(
        verdict: GemmaFailureVerdict?,
        capturedInput: LockedBox<(
            stageReached: String?,
            errorDescriptions: [String],
            profileDisplayName: String?
        )>,
        modelIdentity: String? = serviceTelemetryGemmaModelIdentity,
        failure: GemmaClassificationError? = nil
    ) {
        self.verdict = verdict
        self.capturedInput = capturedInput
        self.modelIdentity = modelIdentity
        self.failure = failure
    }

    func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
        nil
    }

    func interpretSessionFailure(
        stageReached: String?,
        errorDescriptions: [String],
        kernelOutputExcerpt: String?,
        initrdOutputExcerpt: String?,
        profileDisplayName: String?
    ) async throws -> GemmaFailureVerdict? {
        capturedInput.set((stageReached, errorDescriptions, profileDisplayName))
        if let failure { throw failure }
        return verdict
    }
}

private actor SuspendedGemmaAuditRecorder: GemmaAdvisoryAuditRecording {
    private var events: [GemmaAdvisoryAuditEvent] = []
    private var nextSequence: UInt64 = 1
    private var invocationCount = 0
    private var invocationWaiters: [CheckedContinuation<Void, Never>] = []
    private var releaseContinuation: CheckedContinuation<Void, Never>?
    private var wasReleased = false

    func recordGemmaAdvisoryAudit(
        _ event: GemmaAdvisoryAuditEvent,
        timestamp: Date
    ) async throws -> ServiceEvent {
        invocationCount += 1
        let waiters = invocationWaiters
        invocationWaiters.removeAll(keepingCapacity: true)
        waiters.forEach { $0.resume() }
        if !wasReleased {
            await withCheckedContinuation { continuation in
                releaseContinuation = continuation
            }
        }
        events.append(event)
        let recorded = ServiceEvent(
            sequence: nextSequence,
            timestamp: timestamp,
            payload: .gemmaAdvisoryAudit(event)
        )
        nextSequence &+= 1
        return recorded
    }

    func waitUntilInvoked() async {
        guard invocationCount == 0 else { return }
        await withCheckedContinuation { continuation in
            invocationWaiters.append(continuation)
        }
    }

    func release() {
        guard !wasReleased else { return }
        wasReleased = true
        let continuation = releaseContinuation
        releaseContinuation = nil
        continuation?.resume()
    }

    func recordedEvents() -> [GemmaAdvisoryAuditEvent] {
        events
    }
}

private actor CountingThrowingGemmaAuditRecorder: GemmaAdvisoryAuditRecording {
    private struct AuditUnavailable: Error {}
    private var invocationCountValue = 0
    private var events: [GemmaAdvisoryAuditEvent] = []

    func recordGemmaAdvisoryAudit(
        _ event: GemmaAdvisoryAuditEvent,
        timestamp: Date
    ) async throws -> ServiceEvent {
        invocationCountValue += 1
        // Simulate an uncertain acknowledgement: the sink observed the exact
        // typed attempt, then failed before the caller could know durability.
        events.append(event)
        throw AuditUnavailable()
    }

    func invocationCount() -> Int {
        invocationCountValue
    }

    func recordedEvents() -> [GemmaAdvisoryAuditEvent] {
        events
    }
}

private struct ThrowingGemmaAuditRecorder: GemmaAdvisoryAuditRecording {
    private struct AuditUnavailable: Error {}

    func recordGemmaAdvisoryAudit(
        _ event: GemmaAdvisoryAuditEvent,
        timestamp: Date
    ) async throws -> ServiceEvent {
        throw AuditUnavailable()
    }
}
