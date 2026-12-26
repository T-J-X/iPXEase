import CryptoKit
import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

struct LocalTestClientProviderTests {
    @Test("Reviewed manifest rejects floating versions, machine aliases and incomplete firmware")
    func manifestPolicy() throws {
        var manifest = sampleManifest()
        try LocalTestClientProvider.validateManifest(manifest)
        manifest.version = "latest"
        #expect(throws: LocalTestClientProviderError.self) { try LocalTestClientProvider.validateManifest(manifest) }
        manifest = sampleManifest(); manifest.machine = "q35"
        #expect(throws: LocalTestClientProviderError.self) { try LocalTestClientProvider.validateManifest(manifest) }
        manifest = sampleManifest(); manifest.firmware[0].uefiVariablesTemplate = nil
        #expect(throws: LocalTestClientProviderError.self) { try LocalTestClientProvider.validateManifest(manifest) }
        manifest = sampleManifest(); manifest.firmware[0].matchingPairIdentity = nil
        #expect(throws: LocalTestClientProviderError.self) { try LocalTestClientProvider.validateManifest(manifest) }
        manifest = sampleManifest(); manifest.firmware.append(manifest.firmware[0])
        #expect(throws: LocalTestClientProviderError.self) { try LocalTestClientProvider.validateManifest(manifest) }
    }

    @Test("Exact optional-provider configuration is required before any tool invocation")
    func missingProvider() throws {
        let provider = LocalTestClientProvider(manifestURL: URL(fileURLWithPath: "/private/tmp/nonexistent-ipxease-provider-\(UUID()).json"),
            expectedManifestSHA256: String(repeating: "a", count: 64), trustedGuardianURL: URL(fileURLWithPath: "/unavailable/guardian"),
            trustedGuardianSHA256: String(repeating: "b", count: 64), trustedGuardianCodeDirectoryHashHex: String(repeating: "c", count: 40))
        #expect(throws: LocalTestClientProviderError.self) { try provider.validate(firmware: .uefiX64) }
    }

    @Test("Both firmware argv use paused direct network boot and bounded app-owned serial transport", arguments: FirmwareMode.allCases)
    func arguments(firmware: FirmwareMode) throws {
        let provider = fixtureProvider(firmware)
        let resources = fixtureResources(firmware)
        let arguments = try LocalTestClientArguments.build(provider: provider, firmware: firmware,
            network: LocalTestClientNetworkArguments(macAddress: "52:54:00:12:34:56", endpointURL: URL(fileURLWithPath: "/private/tmp/bridge/ethernet.sock")),
            resources: resources, memoryMiB: 20_480, display: true)
        #expect(arguments.first == "-S")
        #expect(arguments.contains("exit-with-parent=on"))
        #expect(arguments.contains("pc-q35-11.1"))
        #expect(arguments.contains("order=n,strict=on"))
        #expect(arguments.contains("pipe:/private/tmp/client/serial"))
        #expect(arguments.contains("cocoa"))
        #expect(!arguments.contains("-daemonize"))
        #expect(!arguments.contains("-kernel"))
        #expect(!arguments.contains("-initrd"))
        #expect(!arguments.contains("-cdrom"))
        #expect(!arguments.contains("-hda"))
        #expect(!arguments.joined().contains("vmnet-bridged"))
        #expect(!arguments.joined().contains("-serialfile:"))
        if firmware == .uefiX64 {
            #expect(arguments.contains("if=pflash,format=raw,unit=0,readonly=on,file=/provider/code.fd"))
            #expect(arguments.contains("if=pflash,format=raw,unit=1,file=/private/tmp/client/vars.fd"))
        } else {
            #expect(arguments.contains("-bios"))
            #expect(!arguments.joined().contains("pflash"))
        }
    }

    @Test("Argument interpolation rejects delimiter injection, mismatched firmware and multicast MACs")
    func hostileArguments() throws {
        let provider = fixtureProvider(.uefiX64)
        var resources = fixtureResources(.uefiX64)
        let network = LocalTestClientNetworkArguments(macAddress: "52:54:00:12:34:56", endpointURL: URL(fileURLWithPath: "/private/tmp/bridge/ethernet.sock"))
        resources.diskURL = URL(fileURLWithPath: "/private/tmp/disk,readonly=off.raw")
        #expect(throws: LocalTestClientProviderError.self) {
            try LocalTestClientArguments.build(provider: provider, firmware: .uefiX64, network: network, resources: resources, memoryMiB: 512, display: false)
        }
        resources = fixtureResources(.uefiX64)
        #expect(throws: LocalTestClientProviderError.self) {
            try LocalTestClientArguments.build(provider: provider, firmware: .legacyBIOS, network: network, resources: resources, memoryMiB: 512, display: false)
        }
        var multicast = network; multicast.macAddress = "53:54:00:12:34:56"
        #expect(throws: LocalTestClientProviderError.self) {
            try LocalTestClientArguments.build(provider: provider, firmware: .uefiX64, network: multicast, resources: resources, memoryMiB: 512, display: false)
        }
        resources.variablesURL = provider.uefiVariablesTemplateURL
        #expect(throws: LocalTestClientProviderError.self) {
            try LocalTestClientArguments.build(provider: provider, firmware: .uefiX64, network: network, resources: resources, memoryMiB: 512, display: false)
        }
    }

    @Test("Pinned descriptor rejects symlinks, byte changes and replacement without touching real media")
    func descriptorBinding() throws {
        let root = try privateFixtureDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let asset = root.appendingPathComponent("asset.bin")
        let bytes = Data("synthetic provider fixture".utf8)
        try bytes.write(to: asset)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: asset.path)
        let file = try LocalTestClientPinnedFile.open(asset, maximumBytes: 1024)
        defer { file.close() }
        try file.verify(byteCount: Int64(bytes.count), digest: LocalTestClientProvider.digest(bytes),
                        deadline: ContinuousClock().now.advanced(by: .seconds(1)), executable: false)
        let link = root.appendingPathComponent("link.bin")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: asset)
        #expect(throws: LocalTestClientProviderError.self) { try LocalTestClientPinnedFile.open(link, maximumBytes: 1024) }
        try Data("different provider bytes".utf8).write(to: asset)
        #expect(throws: LocalTestClientProviderError.self) { try file.verifyBinding() }
        try FileManager.default.removeItem(at: asset)
        try bytes.write(to: asset)
        #expect(throws: LocalTestClientProviderError.self) { try file.verifyBinding() }
    }

    @Test("Mach-O dependency parser is bounded and retains actual load references")
    func dependencyMetadata() throws {
        let root = try privateFixtureDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let asset = root.appendingPathComponent("synthetic-macho")
        let reference = "/usr/lib/libSystem.B.dylib"
        var command = Data()
        func append(_ value: UInt32, to data: inout Data) {
            data.append(contentsOf: [UInt8(value & 255), UInt8((value >> 8) & 255), UInt8((value >> 16) & 255), UInt8(value >> 24)])
        }
        let stringBytes = Array(reference.utf8) + [0]
        let commandSize = ((24 + stringBytes.count + 7) / 8) * 8
        for value in [UInt32(0x0c), UInt32(commandSize), 24, 0, 0, 0] { append(value, to: &command) }
        command.append(contentsOf: stringBytes)
        command.append(Data(repeating: 0, count: commandSize - command.count))
        var binary = Data()
        for value in [UInt32(0xfeedfacf), 0x0100000c, 0, 2, 1, UInt32(commandSize), 0, 0] { append(value, to: &binary) }
        binary.append(command)
        try binary.write(to: asset)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: asset.path)
        let file = try LocalTestClientPinnedFile.open(asset, maximumBytes: 1024)
        defer { file.close() }
        let image = try LocalTestClientMachO.read(file: file)
        #expect(image.architectures == ["arm64"])
        #expect(image.libraries == [reference])
        #expect(image.runPaths.isEmpty)
    }

    private func sampleManifest() -> LocalTestClientProviderManifest {
        func asset(_ name: String, code: Bool = false) -> LocalTestClientProviderManifest.Asset {
            .init(path: "/provider/\(name)", byteCount: 64, sha256: String(repeating: "a", count: 64),
                  sourceURL: "https://example.invalid/reviewed/\(name)", license: "Reviewed fixture",
                  codeDirectoryHashHex: code ? String(repeating: "b", count: 40) : nil, linkedLibraries: [], runPaths: [])
        }
        #if arch(arm64)
        let architecture = "arm64"
        #else
        let architecture = "x86_64"
        #endif
        return .init(schemaVersion: 1, version: "11.1.2", machine: "pc-q35-11.1", networkDevice: "e1000e",
                     hostArchitecture: architecture, executable: asset("qemu", code: true), libraries: [],
                     firmware: [.init(mode: .uefiX64, networkROM: asset("efi-e1000e.rom"), bios: nil,
                                      uefiCode: asset("code.fd"), uefiVariablesTemplate: asset("vars.fd"), matchingPairIdentity: "synthetic-reviewed-pair")])
    }

    private func fixtureProvider(_ firmware: FirmwareMode) -> ValidatedLocalTestClientProvider {
        let source = LocalTestClientProvider(manifestURL: URL(fileURLWithPath: "/provider/manifest.json"), expectedManifestSHA256: String(repeating: "a", count: 64),
            trustedGuardianURL: URL(fileURLWithPath: "/app/guardian"), trustedGuardianSHA256: String(repeating: "b", count: 64),
            trustedGuardianCodeDirectoryHashHex: String(repeating: "c", count: 40))
        return .init(providerIdentitySHA256: source.expectedManifestSHA256, executableURL: URL(fileURLWithPath: "/provider/qemu"),
                     executableSHA256: String(repeating: "d", count: 64), codeDirectoryHashHex: String(repeating: "e", count: 40),
                     guardianURL: source.trustedGuardianURL, guardianSHA256: source.trustedGuardianSHA256,
                     guardianCodeDirectoryHashHex: source.trustedGuardianCodeDirectoryHashHex,
                     version: "11.1.2", machine: "pc-q35-11.1", hostArchitecture: "arm64",
                     biosURL: firmware == .legacyBIOS ? URL(fileURLWithPath: "/provider/bios.bin") : nil,
                     networkROMURL: URL(fileURLWithPath: "/provider/nic.rom"), networkROMSHA256: String(repeating: "a", count: 64),
                     uefiCodeURL: firmware == .uefiX64 ? URL(fileURLWithPath: "/provider/code.fd") : nil,
                     uefiVariablesTemplateURL: firmware == .uefiX64 ? URL(fileURLWithPath: "/provider/vars.fd") : nil,
                     uefiVariablesTemplateSHA256: firmware == .uefiX64 ? String(repeating: "b", count: 64) : nil,
                     selectedFirmware: firmware, source: source)
    }

    private func fixtureResources(_ firmware: FirmwareMode) -> LocalTestClientResourceArguments {
        .init(qmpSocketURL: URL(fileURLWithPath: "/private/tmp/client/qmp.sock"),
              serialLogURL: URL(fileURLWithPath: "/private/tmp/client/serial.log"),
              serialPipeBaseURL: URL(fileURLWithPath: "/private/tmp/client/serial"),
              variablesURL: firmware == .uefiX64 ? URL(fileURLWithPath: "/private/tmp/client/vars.fd") : nil,
              diskURL: URL(fileURLWithPath: "/private/tmp/client/disk.raw"))
    }

    private func privateFixtureDirectory() throws -> URL {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".IPXease-provider-fixture-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        return root
    }
}
