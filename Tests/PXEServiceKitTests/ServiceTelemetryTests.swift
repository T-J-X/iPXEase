import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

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
        let script = "#!/bin/sh\nprintf '%s\\n' '\(line)'\nexec /bin/sleep 30\n"
        try Data(script.utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        let collector = HTTPRecordCollector()
        let supervisor = ChildProcessSupervisor { collector.append($0) }

        do {
            try await supervisor.start(.init(executableURL: executable, arguments: []))
            for _ in 0..<40 where collector.records.isEmpty {
                try await Task.sleep(for: .milliseconds(25))
            }
            #expect(collector.records == [record])
            let captured = await supervisor.capturedOutput()
            #expect(!captured.contains(HTTPTransferTelemetryRecord.linePrefix))
            #expect(!captured.contains("192.168.50.37"))
            try await supervisor.stop()
        } catch {
            try? await supervisor.stop()
            throw error
        }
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

    @Test("a transfer abort produces a structured failure insight with the failure code and message")
    func transferAbortProducesFailureInsight() async throws {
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

        let snapshot = try await runtime.telemetrySnapshotForTesting()
        let session = try #require(snapshot.sessions.value?.first)
        #expect(session.failureInsight == verdict)
        #expect(session.errorDescription == "HTTP boot-resource transfer failed.")
        #expect(session.stage != .failed)
        #expect(captured.value?.stageReached == "ipxeMenu")
        #expect(captured.value?.errorDescriptions == ["HTTP boot-resource transfer failed."])

        // The diagnosis event (failure code + message) lands in the service
        // event history with the structured verdict text.
        let client = DaemonXPCClientIdentity(processIdentifier: 91, effectiveUserIdentifier: 501)
        let eventRequest = DaemonXPCRequest(payload: .listServiceEvents(.init()))
        await runtime.disableSensitiveReadAuthorizationForTesting()
        let eventResponse = await runtime.handle(eventRequest, client: client)
        guard case .success(.serviceEventsListed(let events)) = eventResponse.result else {
            Issue.record("Expected the durable service-event page")
            return
        }
        #expect(events.events.contains { event in
            guard case .sessionEvent(_, let recorded) = event.payload else { return false }
            return recorded.stage == .failed
                && recorded.message.contains("transferFailed")
                && recorded.message.contains("HTTP boot-resource transfer aborted.")
        })
        await runtime.finishDataPlaneObservationCaptureForTesting()
    }

    @Test("an ended boot attempt records the failure insight at the session end")
    func endedBootAttemptProducesFailureInsight() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-failure-insight-end-\(UUID().uuidString)", isDirectory: true)
        let tftpRoot = root.appendingPathComponent("TFTP", isDirectory: true)
        try FileManager.default.createDirectory(at: tftpRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let bootstrap = tftpRoot.appendingPathComponent("snponly-unsigned.efi")
        try Data(repeating: 0xA5, count: 512).write(to: bootstrap)

        let captured = LockedBox<(stageReached: String?, errorDescriptions: [String], profileDisplayName: String?)>(nil)
        let verdict = GemmaFailureVerdict(
            stage: .tftp,
            failureClass: "noBoot",
            probableCause: "The client never requested a boot script.",
            suggestion: "Confirm the boot firmware falls back to PXE.",
            confidence: 0.4
        )
        let runtime = DaemonServiceRuntime(
            baseRoot: root,
            failureInsightSource: StubFailureInsightSource(verdict: verdict, capturedInput: captured)
        )
        _ = try await runtime.beginDataPlaneObservationCaptureForTesting(tftpRoot: tftpRoot)
        let macAddress = try MACAddress("02:00:00:00:00:62")
        let ipAddress = try IPv4Address("192.168.50.62")
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.discovered(macAddress: macAddress)))
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.offered(
            macAddress: macAddress,
            ipAddress: ipAddress
        )))
        await runtime.consumeDataPlaneObservationForTesting(.dnsmasq(.tftpCompleted(
            ipAddress: ipAddress,
            absolutePath: bootstrap.path
        )))

        // The session ends without completion: the insight source produces
        // for the session end and the stage flips to failed.
        await runtime.finishDataPlaneObservationCaptureForTesting()
        let snapshot = try await runtime.telemetrySnapshotForTesting()
        let session = try #require(snapshot.sessions.value?.first)
        #expect(session.endedAt != nil)
        #expect(session.stage == .failed)
        #expect(session.failureInsight == verdict)
        #expect(captured.value?.stageReached == "tftpBootstrap")
        #expect(captured.value?.errorDescriptions.contains(
            "PXE service observation stopped in a deterministic test."
        ) == true)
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

    @Test("a recorded failure insight survives the durable session round-trip")
    func failureInsightSurvivesDurableRoundTrip() async throws {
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
        let runtime = DaemonServiceRuntime(
            baseRoot: root,
            failureInsightSource: StubFailureInsightSource(verdict: verdict, capturedInput: LockedBox(nil))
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
        await runtime.finishDataPlaneObservationCaptureForTesting()

        // A reopened runtime hydrates the schema-20 persisted verdict and the
        // diagnosis timeline event.
        let reopened = DaemonServiceRuntime(baseRoot: root)
        let persisted = try await reopened.telemetrySnapshotForTesting()
        let session = try #require(persisted.sessions.value?.first)
        #expect(session.failureInsight == verdict)
        #expect(session.stage == .failed)
        #expect(session.endedAt != nil)
        let store = CatalogStore(catalogURL: root.appendingPathComponent("Library/catalog.sqlite3"))
        let detailed = try #require(
            try await store.catalogMetadataSnapshot().sessions.first { $0.id == session.id }
        )
        #expect(detailed.events.contains { event in
            event.stage == .failed && event.message.contains("noBoot")
        })
    }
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

private struct StubFailureInsightSource: GemmaEvidenceClassifying {
    let verdict: GemmaFailureVerdict?
    let capturedInput: LockedBox<(stageReached: String?, errorDescriptions: [String], profileDisplayName: String?)>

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
        return verdict
    }

    var modelIdentity: String? { nil }
}
