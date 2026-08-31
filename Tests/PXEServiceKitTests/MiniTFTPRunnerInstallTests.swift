import CryptoKit
import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Mini-TFTP runner payload installation", .serialized)
struct MiniTFTPRunnerInstallTests {
    private struct PayloadFixture {
        let root: URL
        let manifest: MiniTFTPPayloadManifest
        let payloadBytes: Data

        init() throws {
            root = FileManager.default.temporaryDirectory
                .appendingPathComponent(
                    "runner-tftp-fixture-\(UUID().uuidString)",
                    isDirectory: true
                )
                .appendingPathComponent("payload", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            payloadBytes = Data((0..<900).map { UInt8(truncatingIfNeeded: $0 &* 5) })
            try payloadBytes.write(to: root.appendingPathComponent("undionly.kpxe"))
            let uefiBytes = Data([0x7f])
            try uefiBytes.write(to: root.appendingPathComponent("snponly-unsigned.efi"))
            manifest = MiniTFTPPayloadManifest(entries: [
                try .init(
                    relativePath: "undionly.kpxe",
                    sha256: SHA256.hash(data: payloadBytes)
                        .map { String(format: "%02x", $0) }
                        .joined(),
                    byteCount: Int64(payloadBytes.count)
                ),
                try .init(
                    relativePath: "snponly-unsigned.efi",
                    sha256: SHA256.hash(data: uefiBytes)
                        .map { String(format: "%02x", $0) }
                        .joined(),
                    byteCount: Int64(uefiBytes.count)
                ),
            ])
        }
    }

    private func makeRuntime(payload: PayloadFixture) throws -> DaemonServiceRuntime {
        DaemonServiceRuntime(
            baseRoot: payload.root.deletingLastPathComponent()
        )
    }

    private let client = DaemonXPCClientIdentity(
        processIdentifier: 42_001,
        effectiveUserIdentifier: geteuid()
    )

    private func sendInstall(
        _ runtime: DaemonServiceRuntime,
        payload: PayloadFixture
    ) async throws -> PXECore.MiniTFTPPayloadInstallResult {
        let request = DaemonXPCRequest(
            payload: .installMiniTFTPPayload(DaemonMiniTFTPPayloadInstall(
                manifest: payload.manifest,
                payloadRoot: payload.root
            ))
        )
        let response = await runtime.handle(request, client: client)
        let success = try response.successPayload(for: request)
        guard case .miniTFTPPayloadInstalled(let result) = success else {
            throw DaemonXPCContractError.kindMismatch
        }
        return result
    }

    @Test("the retired generic runtime cannot acquire mini-TFTP serving authority")
    func genericRuntimeFailsClosed() async throws {
        let fixture = try PayloadFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root.deletingLastPathComponent()) }
        let runtime = try makeRuntime(payload: fixture)

        await #expect(throws: ServiceErrorDTO.self) {
            _ = try await sendInstall(runtime, payload: fixture)
        }
    }

    @Test("the sealed payload verifier rejects tampered bootstrap bytes")
    func tamperedPayloadFailsClosed() throws {
        let fixture = try PayloadFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root.deletingLastPathComponent()) }
        try Data("tampered".utf8).write(to: fixture.root.appendingPathComponent("undionly.kpxe"))
        #expect(throws: MiniTFTPPayloadError.self) {
            try MiniTFTPPayloadVerifier.verify(
                payloadRoot: fixture.root,
                manifest: fixture.manifest
            )
        }
    }

    @Test("the XPC envelope validates the payload contract")
    func envelopeValidation() throws {
        let badSchema = DaemonMiniTFTPPayloadInstall(
            manifest: MiniTFTPPayloadManifest(schemaVersion: 2, entries: []),
            payloadRoot: URL(fileURLWithPath: "/tmp/anything")
        )
        #expect(throws: ServiceError.self) {
            try badSchema.validateForPersistence()
        }
        let oversized = MiniTFTPPayloadManifest(entries: (0..<128).compactMap { index in
            try? MiniTFTPPayloadManifest.Entry(
                relativePath: "file-\(index)",
                sha256: String(repeating: "a", count: 64),
                byteCount: 1_048_576
            )
        })
        let oversizedInstall = DaemonMiniTFTPPayloadInstall(
            manifest: oversized,
            payloadRoot: URL(fileURLWithPath: "/tmp/anything")
        )
        #expect(throws: ServiceError.self) {
            try oversizedInstall.validateForPersistence()
        }

        let biosOnly = DaemonMiniTFTPPayloadInstall(
            manifest: MiniTFTPPayloadManifest(entries: [
                try .init(
                    relativePath: "undionly.kpxe",
                    sha256: String(repeating: "b", count: 64),
                    byteCount: 1
                ),
            ]),
            payloadRoot: URL(fileURLWithPath: "/tmp/anything")
        )
        #expect(throws: ServiceError.self) {
            try biosOnly.validateForPersistence()
        }

        let unexpectedCapability = DaemonMiniTFTPPayloadInstall(
            manifest: MiniTFTPPayloadManifest(entries: [
                try .init(
                    relativePath: "undionly.kpxe",
                    sha256: String(repeating: "c", count: 64),
                    byteCount: 1
                ),
                try .init(
                    relativePath: "snponly-unsigned.efi",
                    sha256: String(repeating: "d", count: 64),
                    byteCount: 1
                ),
                try .init(
                    relativePath: "arbitrary.bin",
                    sha256: String(repeating: "e", count: 64),
                    byteCount: 1
                ),
            ]),
            payloadRoot: URL(fileURLWithPath: "/tmp/anything")
        )
        #expect(throws: ServiceError.self) {
            try unexpectedCapability.validateForPersistence()
        }
    }
}
