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
}

private final class HTTPRecordCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [HTTPTransferTelemetryRecord] = []

    var records: [HTTPTransferTelemetryRecord] { lock.withLock { storage } }

    func append(_ record: HTTPTransferTelemetryRecord) {
        lock.withLock { storage.append(record) }
    }
}
