import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Local Test Boot private resource ownership")
struct LocalTestClientResourceOwnershipTests {
    @Test("the ordinary resource root leaves room for UUID and UNIX socket names")
    func defaultSocketPathBudget() {
        let path = LocalTestClientResources.defaultBaseRoot
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("qmp.sock").path
        #expect(path.utf8.count < 104)
        #expect(LocalTestClientResources.defaultBaseRoot.path.hasPrefix("/private/tmp/IPXease-LocalTest-"))
        #expect(LocalTestClientPathValidation.absolute(LocalTestClientResources.defaultBaseRoot.path))
        let longestUIDPath = "/private/tmp/IPXease-LocalTest-\(UInt32.max)/\(UUID().uuidString)/qmp.sock"
        #expect(longestUIDPath.utf8.count < 104)
    }

    @Test("existing physical private paths survive Foundation alias normalization through cleanup")
    func physicalPrivateRootLifecycle() throws {
        let base = URL(fileURLWithPath: "/private/tmp")
            .appendingPathComponent("ipxp-\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: base) }
        // The fixed defect happens only after the path exists. The production
        // resource and argument paths must retain their physical spelling.
        #expect(base.standardizedFileURL.path != base.path)
        let resources = try LocalTestClientResources(baseRoot: base, sessionID: UUID(),
            provider: provider(), firmware: .legacyBIOS, diskMegabytes: 0,
            availableBytes: 20 * 1_024 * 1_024 * 1_024)
        #expect(resources.root.path.hasPrefix(base.path + "/"))
        #expect(LocalTestClientProvider.canonicalPath(resources.qmpSocketURL))
        #expect(resources.qmpSocketURL.path.utf8.count < 104)
        #expect(try FileManager.default.contentsOfDirectory(atPath: resources.root.path).sorted()
            == ["serial.in", "serial.out"])
        try resources.removeDisposableResources(retainSerialLog: false)
        #expect(!FileManager.default.fileExists(atPath: resources.root.path))
        #expect(FileManager.default.fileExists(atPath: base.path))
    }

    @Test("directory creation rejects an alias ancestor before writing through it")
    func aliasAncestorCannotCreateResources() throws {
        let base = URL(fileURLWithPath: "/private/tmp")
            .appendingPathComponent("IPXeaseAliasFixture-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: base) }
        let physical = base.appendingPathComponent("physical")
        try FileManager.default.createDirectory(at: physical, withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700])
        let alias = base.appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: physical)
        #expect(throws: ServiceError.self) {
            _ = try LocalTestClientResources(baseRoot: alias.appendingPathComponent("new-base"),
                sessionID: UUID(), provider: provider(), firmware: .legacyBIOS, diskMegabytes: 0,
                availableBytes: 20 * 1_024 * 1_024 * 1_024)
        }
        #expect(!FileManager.default.fileExists(atPath: physical.appendingPathComponent("new-base").path))
    }

    @Test("a same-user replacement cannot become a cleanup target")
    func replacementIsRetained() throws {
        let base = URL(fileURLWithPath: "/private/tmp")
            .appendingPathComponent("IPXeaseClientResourceFixture-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let resources = try LocalTestClientResources(baseRoot: base, sessionID: UUID(),
            provider: provider(), firmware: .legacyBIOS, diskMegabytes: 1,
            availableBytes: 20 * 1_024 * 1_024 * 1_024)
        let disk = try #require(resources.diskURL)
        try FileManager.default.moveItem(at: disk, to: base.appendingPathComponent("original-created-disk.raw"))
        let replacement = Data("replacement is not the admitted inode".utf8)
        try replacement.write(to: disk)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: disk.path)
        #expect(throws: ServiceError.self) { try resources.removeDisposableResources() }
        #expect(try Data(contentsOf: disk) == replacement)
    }

    @Test("the production reserve is preserved without depending on host capacity")
    func reserveIsNotLowered() throws {
        let base = URL(fileURLWithPath: "/private/tmp")
            .appendingPathComponent("IPXeaseClientCapacityFixture-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        #expect(throws: ServiceError.self) {
            _ = try LocalTestClientResources(baseRoot: base, sessionID: UUID(), provider: provider(),
                firmware: .legacyBIOS, diskMegabytes: 16,
                availableBytes: 10 * 1_024 * 1_024 * 1_024 + 16 * 1_024 * 1_024 - 1)
        }
    }

    @Test("serial tails reset when the next owned session begins")
    func serialReset() async throws {
        let base = URL(fileURLWithPath: "/private/tmp")
            .appendingPathComponent("IPXeaseClientSerialFixture-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let capture = LocalTestClientSerialCapture()
        do {
            for marker in ["first session", "second session"] {
                let resources = try LocalTestClientResources(baseRoot: base, sessionID: UUID(),
                    provider: provider(), firmware: .legacyBIOS, diskMegabytes: 0,
                    availableBytes: 20 * 1_024 * 1_024 * 1_024)
                try await capture.start(resources: resources)
                #expect(await capture.tail().isEmpty)
                let fd = Darwin.open(resources.serialPipeBaseURL.path + ".out", O_WRONLY | O_NONBLOCK | O_CLOEXEC)
                guard fd >= 0 else { throw SerialFailure() }
                let bytes = Data(marker.utf8)
                let written = bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
                Darwin.close(fd)
                guard written == bytes.count else { throw SerialFailure() }
                let deadline = ContinuousClock.now.advanced(by: .seconds(2))
                while !(await capture.tail()).contains(marker) {
                    guard ContinuousClock.now < deadline else { throw SerialFailure() }
                    try await Task.sleep(for: .milliseconds(1))
                }
                #expect(await capture.tail() == marker)
                await capture.close()
                try resources.removeDisposableResources(retainSerialLog: false)
            }
        } catch { await capture.close(); throw error }
    }
    private struct SerialFailure: Error {}

    private func provider() -> ValidatedLocalTestClientProvider {
        let source = LocalTestClientProvider(manifestURL: URL(fileURLWithPath: "/fixture/manifest"),
            expectedManifestSHA256: String(repeating: "a", count: 64),
            trustedGuardianURL: URL(fileURLWithPath: "/fixture/guardian"),
            trustedGuardianSHA256: String(repeating: "b", count: 64),
            trustedGuardianCodeDirectoryHashHex: String(repeating: "c", count: 40))
        return ValidatedLocalTestClientProvider(providerIdentitySHA256: String(repeating: "a", count: 64),
            executableURL: URL(fileURLWithPath: "/fixture/qemu-system-x86_64"),
            executableSHA256: String(repeating: "b", count: 64), codeDirectoryHashHex: String(repeating: "c", count: 40),
            guardianURL: source.trustedGuardianURL, guardianSHA256: source.trustedGuardianSHA256,
            guardianCodeDirectoryHashHex: source.trustedGuardianCodeDirectoryHashHex,
            version: "11.1.2", machine: "pc-q35-11.1", hostArchitecture: "arm64",
            biosURL: URL(fileURLWithPath: "/fixture/bios.bin"), networkROMURL: URL(fileURLWithPath: "/fixture/network.rom"),
            networkROMSHA256: String(repeating: "d", count: 64), uefiCodeURL: nil,
            uefiVariablesTemplateURL: nil, uefiVariablesTemplateSHA256: nil, selectedFirmware: .legacyBIOS, source: source)
    }
}
