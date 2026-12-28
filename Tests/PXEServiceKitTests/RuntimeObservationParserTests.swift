import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Runtime observation field boundaries")
struct RuntimeObservationParserTests {
    private let parser = DNSMasqRuntimeObservationParser()
    private let client = "02:00:00:00:00:54"
    private let address = "192.0.2.54"

    @Test("Partial event names and extended hardware addresses are ignored", arguments: [
        "DHCPDISCOVER(en7)", "DHCPOFFER(en7) 192.0.2.54", "DHCPACK(en7) 192.0.2.54"
    ])
    func requireWholeFields(event: String) {
        #expect(parser.parse("\(event) \(client)0") == nil)
        #expect(parser.parse("\(event) \(client):01") == nil)
        #expect(parser.parse("IGNORED_\(event) \(client)") == nil)
    }

    @Test("Oversized names are discarded intact while the observed client is preserved")
    func doNotPublishTruncatedHostnames() throws {
        let mac = try MACAddress(client)
        let ip = try IPv4Address(address)
        let longName = String(repeating: "a", count: 256)
        let observed = parser.parse("DHCPACK(en7) \(address) \(client) \(longName)")
        #expect(observed == .acknowledged(macAddress: mac, ipAddress: ip, hostName: nil))
    }

    @Test("Interface names, transaction IDs and whitespace remain valid field separators")
    func acceptCompleteObservations() throws {
        let mac = try MACAddress(client)
        let ip = try IPv4Address(address)
        #expect(parser.parse("dnsmasq-dhcp: 417 DHCPDISCOVER(en7) \(client) via en7") == .discovered(
            macAddress: mac
        ))
        #expect(parser.parse("dnsmasq-dhcp:DHCPOFFER \(address) \(client)") == .offered(
            macAddress: mac, ipAddress: ip
        ))
        #expect(parser.parse("DHCPACK(en7) \(address) \(client)\tdeploy-14.local") == .acknowledged(
            macAddress: mac, ipAddress: ip, hostName: "deploy-14.local"
        ))
        #expect(parser.parse("DHCPACK \(address) \(client)") == .acknowledged(
            macAddress: mac, ipAddress: ip, hostName: nil
        ))
    }

    @Test("Oversized dnsmasq lines report gaps in order without counting the same line twice")
    func oversizedLinesAreLosses() throws {
        let prefix = "DHCPDISCOVER(en7) \(client) "
        let limit = DNSMasqRuntimeObservationParser.maximumLineBytes
        let full = prefix + String(repeating: "x", count: limit - prefix.utf8.count)
        let oversized = full + "x"
        let discovery = DNSMasqRuntimeObservation.discovered(macAddress: try MACAddress(client))
        #expect(parser.parse(oversized) == nil)
        #expect(parser.parseBounded([full, oversized, full].joined(separator: "\r\n")) == [
            discovery, .gap(droppedOutputCount: 1), discovery
        ])
        #expect(parser.parseBounded(String(repeating: "é", count: limit / 2 + 1)) == [
            .gap(droppedOutputCount: 1)
        ])
        #expect(parser.parseBounded(full + "\n" + oversized, maximumLineCount: 1) == [
            discovery, .gap(droppedOutputCount: 1)
        ])
    }

    @Test("The parser counts nonempty source lines even when some records are ignored")
    func boundedMixedRecords() throws {
        let input = ["", "ignored", "DHCPDISCOVER(en7) \(client)", "", "ignored", "ignored"]
            .joined(separator: "\r\n")
        let mac = try MACAddress(client)
        #expect(parser.parseBounded(input, maximumLineCount: 2) == [
            .discovered(macAddress: mac), .gap(droppedOutputCount: 2)
        ])
    }
}

@Suite("Transfer rate evidence")
struct TransferRateEvidenceTests {
    @Test("Completion time controls the rate even after a delayed drain or clock rollback")
    func completionTime() throws {
        let now = Date(timeIntervalSince1970: 20_000)
        func completed(_ time: Date) -> HTTPTransferTelemetryRecord {
            .init(phase: .completed, resource: .init(kind: .menu), bytesTransferred: 700,
                  elapsedNanoseconds: 500_000_000, observedAt: time)
        }
        let early = now.addingTimeInterval(-3)
        let future = now.addingTimeInterval(1)
        #expect(completed(future).completedRate(receivedAt: now, replacing: nil) == nil)
        #expect(completed(early).completedRate(receivedAt: now, replacing: now) == nil)
        let restored = try #require(completed(now).completedRate(receivedAt: now, replacing: future))
        #expect(restored.observedAt == now)
        #expect(restored.bytesPerSecond == 1_400)
        let same = try #require(completed(now).completedRate(receivedAt: now, replacing: now))
        #expect(same.observedAt == now)
        let sample = try #require(completed(early).completedRate(receivedAt: now, replacing: nil))
        let rate = ThroughputSnapshot(bytesPerSecond: sample.bytesPerSecond)
        let report = rate.rateObservation(
            observedAt: sample.observedAt, reportedAt: now.addingTimeInterval(13), monitoring: true
        )
        #expect(report == .stale(value: rate, observedAt: early))
    }

    @Test("A timed rate is current only at ages zero through fifteen seconds while monitoring")
    func rateWindow() {
        let observed = Date(timeIntervalSince1970: 20_000)
        let value = ThroughputSnapshot(bytesPerSecond: 600, totalBytesServed: 1_200)
        for elapsed in [0.0, 1.0, 15.0] {
            let report = value.rateObservation(
                observedAt: observed, reportedAt: observed.addingTimeInterval(elapsed), monitoring: true
            )
            #expect(report == .available(value: value, observedAt: observed))
        }
        for elapsed in [-3_600.0, -0.001, 15.001, 60.0] {
            let report = value.rateObservation(
                observedAt: observed, reportedAt: observed.addingTimeInterval(elapsed), monitoring: true
            )
            #expect(report == .stale(value: value, observedAt: observed))
        }
        let stopped = value.rateObservation(observedAt: observed, reportedAt: observed, monitoring: false)
        #expect(stopped == .stale(value: value, observedAt: observed))
    }
}

@Suite("Bounded runtime output")
struct RuntimeOutputTests {
    @Test("A combining scalar cannot turn a malformed telemetry record into ordinary output",
          arguments: ["", "\u{0301}", "\u{200D}"])
    func reservedWirePrefix(suffix: String) {
        let line = HTTPTransferTelemetryRecord.linePrefix + suffix + "invalid-private-record"
        #expect(throws: (any Error).self) {
            _ = try HTTPTransferTelemetryRecord.decodeTelemetryLine(line)
        }
    }

    @Test("An oversized pending line reports one gap and framing resumes after the newline")
    func oversizedPendingTelemetry() {
        var dns = DNSMasqOutputFramer()
        var dnsLosses = 0
        let oversized = Data(repeating: 0x78, count: DNSMasqOutputFramer.maximumPendingByteCount + 1)
        _ = dns.ingest(oversized) { dnsLosses += 1 }
        _ = dns.ingest(oversized) { dnsLosses += 1 }
        let recovery = Data("tail\nnext line\n".utf8)
        #expect(dns.ingest(recovery) == ["next line\n"])
        #expect(dnsLosses == 1)

        var http = ChildProcessOutputFramer()
        var httpLosses = 0
        let body = Data(repeating: 0x78, count: ChildProcessOutputFramer.maximumPendingByteCount + 1)
        _ = http.ingest(body) { httpLosses += 1 }
        #expect(http.ingest(recovery) == ["next line\n"])
        #expect(httpLosses == 0, "Ordinary child output is not telemetry")
        _ = http.ingest(Data(HTTPTransferTelemetryRecord.linePrefix.utf8))
        _ = http.ingest(body) { httpLosses += 1 }
        _ = http.ingest(body) { httpLosses += 1 }
        #expect(http.ingest(recovery) == ["next line\n"])
        #expect(httpLosses == 1)
    }

    @Test("A later loss cannot invalidate an already dequeued chunk or expose a partial line",
          arguments: [false, true])
    func lossIsAppliedInStreamOrder(eviction: Bool) async throws {
        let (stream, continuation) = ProcessOutputChunk.makeStream()
        var reader = ProcessOutputChunk.Reader()
        var cursor = ProcessOutputChunk.Cursor()
        var iterator = stream.makeAsyncIterator()
        continuation.yield(reader.chunk(Data("complete\n".utf8)))
        let first = try #require(await iterator.next())
        let suffix = Data("private-suffix\nnext\n".utf8)
        if eviction {
            continuation.yield(reader.chunk(Data("lost-prefix-".utf8)))
            continuation.yield(reader.chunk(suffix))
            for _ in 1..<ProcessOutputChunk.maximumBufferedChunks {
                continuation.yield(reader.chunk(Data("later\n".utf8)))
            }
        } else {
            let padding = Data(repeating: 0x78, count: ProcessOutputChunk.maximumChunkByteCount - suffix.count)
            continuation.yield(reader.chunk(Data([0x78]) + suffix + padding))
        }
        continuation.finish()

        let second = try #require(await iterator.next())
        let firstLoss = cursor.dropped(before: first)
        let secondLoss = cursor.dropped(before: second)
        #expect(firstLoss == 0)
        #expect(secondLoss == 1)
        #expect(second.data.count <= ProcessOutputChunk.maximumChunkByteCount)

        var dns = DNSMasqOutputFramer()
        var http = ChildProcessOutputFramer()
        #expect(dns.ingest(first.data, streamLoss: firstLoss > 0) == ["complete\n"])
        #expect(http.ingest(first.data, streamLoss: firstLoss > 0) == ["complete\n"])
        let dnsResult = dns.ingest(second.data, streamLoss: secondLoss > 0)
        let httpResult = http.ingest(second.data, streamLoss: secondLoss > 0)
        for output in [dnsResult, httpResult] {
            #expect(output.last == "next\n")
            #expect(!output.joined().contains("private-suffix"))
        }
        while let next = await iterator.next() {
            #expect(cursor.dropped(before: next) == 0)
        }
    }

    @Test("A lost final chunk invalidates a pending prefix, while clean EOF preserves it")
    func interruptedFinalLine() {
        var reader = ProcessOutputChunk.Reader()
        var cursor = ProcessOutputChunk.Cursor()
        let prefix = reader.chunk(Data("DHCPDISCOVER(en7) 02:00:00:00:00:54".utf8))
        let terminal = reader.chunk(Data(repeating: 0x78, count: ProcessOutputChunk.maximumChunkByteCount + 1))
        #expect(cursor.dropped(before: prefix) == 0)
        let lost = cursor.dropped(before: terminal)
        #expect(lost == 1)

        var dns = DNSMasqOutputFramer()
        var http = ChildProcessOutputFramer()
        let wire = HTTPTransferTelemetryRecord.linePrefix + "{}"
        _ = dns.ingest(prefix.data)
        _ = http.ingest(Data(wire.utf8))
        _ = dns.ingest(terminal.data, streamLoss: lost > 0)
        _ = http.ingest(terminal.data, streamLoss: lost > 0)
        #expect(dns.finish().isEmpty)
        #expect(http.finish().isEmpty)
        _ = dns.ingest(prefix.data)
        _ = http.ingest(Data(wire.utf8))
        #expect(dns.finish() == [String(decoding: prefix.data, as: UTF8.self)])
        #expect(http.finish() == [wire])
    }
}

@Suite("On-demand transfer identities")
struct GenerationTransferResourceTests {
    @Test("generation telemetry carries only the profile or image identity required by the wire contract")
    func routeIdentities() throws {
        let profileID = UUID()
        let imageID = UUID()
        let cases: [(String, HTTPTransferResource)] = [
            ("/boot/profile/\(profileID).ipxe", .init(kind: .imageScript, profileID: profileID)),
            ("/assets/\(imageID)/source.iso", .init(kind: .asset, imageID: imageID)),
            ("/assets/\(imageID)/session/unattend-\(profileID).xml", .init(kind: .asset, imageID: imageID)),
            ("/unattended/\(profileID)/user-data", .init(kind: .unattended)),
            ("/unattended/\(profileID)/meta-data", .init(kind: .unattended))
        ]
        for (route, expected) in cases {
            let resource = try #require(HTTPTransferResource.generationResource(for: route))
            #expect(resource == expected)
            let record = HTTPTransferTelemetryRecord(
                phase: .completed, resource: resource, bytesTransferred: 64, elapsedNanoseconds: 100,
                observedAt: Date(timeIntervalSince1970: 2_000_000_000)
            )
            try record.validate()
            let payload = try JSONEncoder().encode(record)
            let line = HTTPTransferTelemetryRecord.linePrefix + String(decoding: payload, as: UTF8.self)
            #expect(try HTTPTransferTelemetryRecord.decodeTelemetryLine(line) == record)
        }
    }

    @Test("missing identities and non-generation routes do not produce transfer resources")
    func invalidRoutes() {
        for route in [
            "/boot/profile/invalid.ipxe", "/assets/invalid/source.iso", "/assets/\(UUID())/",
            "/boot/image/\(UUID()).ipxe", "/boot/menu.ipxe", "/boot/catalogue/select/example.ipxe"
        ] {
            #expect(HTTPTransferResource.generationResource(for: route) == nil)
        }
    }
}

@Suite("HTTP response cache policy")
struct HTTPAnswerCacheTests {
    @Test("HTTP responses forbid caching unattended answers and Windows session files")
    func publicationCachePolicy() {
        let imageID = UUID()
        let profileID = UUID()
        func file(_ path: String) -> URL {
            URL(filePath: "/Payloads/\(path)", directoryHint: .notDirectory)
        }
        let unattended = HTTPTransferResource(kind: .unattended)
        for name in ["user-data", "meta-data"] {
            #expect(unattended.cacheControl(for: file("Unattended/\(profileID)/\(name)")) == "no-store")
        }
        // Cache policy must not depend on telemetry identifiers.
        for resource in [HTTPTransferResource(kind: .asset, imageID: imageID), .init(kind: .asset)] {
            for name in [
                "unattend.xml", "unattend-\(profileID).xml", "install.bat",
                "install-\(profileID).bat", "winpeshl.ini", "pxease-media.iso", "pxease-winpe-bootstrap.exe",
            ] {
                #expect(resource.cacheControl(for: file("\(imageID)/assets/session/\(name)")) == "no-store")
            }
            #expect(resource.cacheControl(for: file("\(imageID)/assets/init.ipxe")) == "no-store")
            #expect(resource.cacheControl(for: file("\(imageID)/assets/init.IPXE")) == "no-store")
            for path in ["source.iso", "assets/sources/boot.wim", "assets/config.xml", "assets/session-tools/setup.ini"] {
                #expect(resource.cacheControl(for: file("\(imageID)/\(path)")) == "public, max-age=3600")
            }
        }
    }
}
