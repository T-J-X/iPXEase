import Foundation
import CryptoKit
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Mounted ISO identity precedence")
struct MountedISOIdentityPrecedenceTests {
    @Test("Debian content wins over the retained misleading Ubuntu filename")
    func debianContentWinsOverUbuntuFilename() async throws {
        let root = try fixture(files: [
            ".disk/info": "Debian GNU/Linux 12.12.0 amd64 netinst",
            "install.amd/vmlinuz": "kernel",
            "install.amd/initrd.gz": "initrd"
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let result = try await BundledISOClassifier().classify(
            sourceFilename: "ubuntu-24.04-amd64.iso", mountedAt: root
        )
        #expect(result.family == .debian)
        #expect(result.displayName == "Debian")
        #expect(result.version == "12.12.0")
        #expect(result.requiredRelativePaths == ["install.amd/vmlinuz", "install.amd/initrd.gz"])
        #expect(!result.supportedFirmware.contains(.secureBootX64))
    }

    @Test("Ubuntu content wins over a misleading Debian filename")
    func ubuntuContentWinsOverDebianFilename() async throws {
        let root = try fixture(files: [
            ".disk/info": "Ubuntu-Server 24.04.4 LTS \"Noble Numbat\" - Release amd64 (20260101)",
            "casper/vmlinuz": "kernel", "casper/initrd": "initrd"
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let result = try await BundledISOClassifier().classify(
            sourceFilename: "debian-12-amd64.iso", mountedAt: root
        )
        #expect(result.family == .ubuntu)
        #expect(result.displayName == "Ubuntu")
        #expect(result.version == "24.04.4")
        #expect(result.requiredRelativePaths == ["casper/vmlinuz", "casper/initrd"])
        #expect(!result.supportedFirmware.contains(.secureBootX64))
    }

    @Test("Fedora general family beats Ubuntu filename without claiming a prepared install tree")
    func fedoraContentWinsOverUbuntuFilename() async throws {
        let root = try fixture(files: [
            ".treeinfo": "[general]\nfamily = Fedora\nversion = 44\n",
            "images/pxeboot/vmlinuz": "kernel", "images/pxeboot/initrd.img": "initrd"
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let result = try await BundledISOClassifier().classify(
            sourceFilename: "ubuntu-24.04.iso", mountedAt: root
        )
        #expect(result.family == .fedora)
        #expect(result.requiredRelativePaths == ["images/pxeboot/vmlinuz", "images/pxeboot/initrd.img"])
        #expect(result.recommendation?.contains("extracted install tree") == true)
        #expect(!result.supportedFirmware.contains(.secureBootX64))
    }

    @Test("Conflicting mounted identity declarations remain Action Required", arguments: Conflict.allCases)
    func conflictingMountedIdentityRemainsBlocked(_ conflict: Conflict) async throws {
        var files = [
            "casper/vmlinuz": "ubuntu kernel", "casper/initrd": "ubuntu initrd",
            "install.amd/vmlinuz": "debian kernel", "install.amd/initrd.gz": "debian initrd",
            "images/pxeboot/vmlinuz": "fedora kernel", "images/pxeboot/initrd.img": "fedora initrd"
        ]
        switch conflict {
        case .diskHeaders:
            files[".disk/info"] = "Ubuntu 24.04.4 LTS amd64\nDebian GNU/Linux 12.12.0 amd64 netinst\n"
        case .diskAndTree:
            files[".disk/info"] = "Debian GNU/Linux 12.12.0 amd64 netinst"
            files[".treeinfo"] = "[general]\nfamily = Fedora\nversion = 44\n"
        case .duplicateTreeFamily:
            files[".treeinfo"] = "[general]\nfamily = Ubuntu\nfamily = Debian GNU/Linux\n"
        case .windowsAndLinux:
            files[".disk/info"] = "Debian GNU/Linux 12.12.0 amd64 netinst"
            files["sources/boot.wim"] = "wim"
            files["boot/bcd"] = "bcd"
        }
        let root = try fixture(files: files)
        defer { try? FileManager.default.removeItem(at: root) }
        let result = try await BundledISOClassifier().classify(
            sourceFilename: "ubuntu-24.04.iso", mountedAt: root
        )
        #expect(result.family == .unknown)
        #expect(result.recipeID == nil)
        #expect(result.supportedFirmware.isEmpty)
        #expect(result.requiredRelativePaths.isEmpty)
        #expect(result.recommendation?.contains("Conflicting") == true)
    }

    @Test("Correct family metadata cannot fall back to another family's assets")
    func missingDeclaredFamilyAssetsDoNotUseFilenameAssets() async throws {
        let root = try fixture(files: [
            ".disk/info": "Debian GNU/Linux 12.12.0 amd64 netinst",
            "casper/vmlinuz": "kernel", "casper/initrd": "initrd"
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let result = try await BundledISOClassifier().classify(
            sourceFilename: "ubuntu-24.04.4.iso", mountedAt: root
        )
        #expect(result.family == .unknown)
        #expect(result.displayName == "Debian")
        #expect(result.recipeID == nil)
        #expect(result.supportedFirmware.isEmpty)
        #expect(result.requiredRelativePaths.isEmpty)
        #expect(result.recommendation?.contains("Kernel and initrd were not found") == true)
    }

    @Test("Content precedence preserves the validated-release gate")
    func contentPrecedenceDoesNotQualifyUnknownRelease() async throws {
        let root = try fixture(files: [
            ".disk/info": "Ubuntu 99.0 LTS amd64",
            "casper/vmlinuz": "kernel", "casper/initrd": "initrd"
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let result = try await BundledISOClassifier().classify(
            sourceFilename: "debian-12.iso", mountedAt: root
        )
        #expect(result.family == .ubuntu)
        #expect(result.version == "99.0")
        #expect(result.recipeID == nil)
        #expect(result.recommendation?.contains("outside the validated range") == true)
        #expect(!result.supportedFirmware.contains(.secureBootX64))
    }

    @Test("Metadata comments and other tree sections are not identity conflicts")
    func ignoresNonIdentityMetadataMentions() async throws {
        let root = try fixture(files: [
            ".disk/info": "Ubuntu 24.04.4 LTS amd64\n# Debian compatibility notes\n",
            ".treeinfo": "[notes]\nfamily = Fedora\n[general]\n# family = Debian\n",
            "casper/vmlinuz": "kernel", "casper/initrd": "initrd"
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let result = try await BundledISOClassifier().classify(
            sourceFilename: "debian-12.iso", mountedAt: root
        )
        #expect(result.family == .ubuntu)
        #expect(result.requiredRelativePaths == ["casper/vmlinuz", "casper/initrd"])
    }

    @Test("Filename without mounted content remains unverified")
    func filenameWithoutMountStillHasNoBootAuthority() async throws {
        let result = try await BundledISOClassifier().classify(
            sourceFilename: "ubuntu-24.04-amd64.iso", mountedAt: nil
        )
        #expect(result.family == .unknown)
        #expect(result.recipeID == nil)
        #expect(result.supportedFirmware.isEmpty)
        #expect(result.requiredRelativePaths.isEmpty)
    }

    @Test("Declared ARM64 media cannot inherit an x64 recipe from normal casper paths", arguments: [
        "Ubuntu 24.04.4 LTS arm64",
        "Ubuntu-Server 24.04.4 LTS \"Noble Numbat\" - Release arm64 (20260101)"
    ])
    func arm64DeclarationCannotUseX64Recipe(_ header: String) async throws {
        let root = try fixture(files: [
            ".disk/info": header,
            "casper/vmlinuz": "kernel", "casper/initrd": "initrd",
            "EFI/BOOT/BOOTAA64.EFI": "arm64 loader"
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let result = try await BundledISOClassifier().classify(
            sourceFilename: "ubuntu-24.04.4-amd64.iso", mountedAt: root
        )
        #expect(result.family == .ubuntu)
        #expect(result.architecture == .arm64)
        #expect(result.recipeID == nil)
        #expect(result.kernelArguments == nil)
        #expect(result.supportedFirmware.isEmpty)
        #expect(result.requiredRelativePaths.isEmpty)
        #expect(result.recommendation?.contains("ARM64") == true)
        let readiness = try assessment(result, libraryRoot: root)
        #expect(!readiness.isReady)
    }

    @Test("Conflicting mounted architecture fields and EFI targets cannot retain x64 readiness", arguments: ArchitectureConflict.allCases)
    func conflictingArchitecturesCannotUseX64Recipe(_ conflict: ArchitectureConflict) async throws {
        var files = [
            ".disk/info": "Ubuntu 24.04.4 LTS amd64",
            "casper/vmlinuz": "kernel", "casper/initrd": "initrd"
        ]
        switch conflict {
        case .diskDeclarations:
            files[".disk/info"] = "Ubuntu 24.04.4 LTS amd64\nUbuntu 24.04.4 LTS arm64\n"
        case .treeField:
            files[".treeinfo"] = "[general]\nfamily = Ubuntu\narch = aarch64\n"
        case .sameHeader:
            files[".disk/info"] = "Ubuntu 24.04.4 LTS amd64 arm64"
        case .efiTargets:
            files["EFI/BOOT/BOOTX64.EFI"] = "x64 loader"
            files["EFI/BOOT/BOOTAA64.EFI"] = "arm64 loader"
        case .metadataAndLoader:
            files[".disk/info"] = "Ubuntu 24.04.4 LTS arm64"
            files["EFI/BOOT/BOOTX64.EFI"] = "x64 loader"
        }
        let root = try fixture(files: files)
        defer { try? FileManager.default.removeItem(at: root) }
        let result = try await BundledISOClassifier().classify(
            sourceFilename: "ubuntu-24.04.4-amd64.iso", mountedAt: root
        )
        #expect(result.family == .ubuntu)
        #expect(result.architecture == .unknown)
        #expect(result.recipeID == nil)
        #expect(result.recipePackID == nil)
        #expect(result.kernelArguments == nil)
        #expect(result.supportedFirmware.isEmpty)
        #expect(result.requiredRelativePaths.isEmpty)
        #expect(result.recommendation != nil)
        let readiness = try assessment(result, libraryRoot: root)
        #expect(!readiness.isReady)
    }

    @Test("Unsupported or 32-bit declared architectures cannot default to x64", arguments: ["i386", "riscv64"])
    func unsupportedArchitectureCannotDefaultToX64(_ architecture: String) async throws {
        let root = try fixture(files: [
            ".disk/info": "Ubuntu 24.04.4 LTS",
            ".treeinfo": "[general]\nfamily = Ubuntu\narch = \(architecture)\n",
            "casper/vmlinuz": "kernel", "casper/initrd": "initrd"
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let result = try await BundledISOClassifier().classify(
            sourceFilename: "ubuntu-24.04.4-amd64.iso", mountedAt: root
        )
        #expect(result.family == .ubuntu)
        #expect(result.architecture == .unknown)
        #expect(result.recipeID == nil)
        #expect(result.supportedFirmware.isEmpty)
        #expect(result.requiredRelativePaths.isEmpty)
        #expect(result.recommendation?.contains("x64") == true)
        let readiness = try assessment(result, libraryRoot: root)
        #expect(!readiness.isReady)
    }

    @Test("An ARM64 EFI target vetoes assumed x64 readiness without declaring OS architecture")
    func arm64LoaderAloneDoesNotDeclareOSArchitecture() async throws {
        let root = try fixture(files: [
            ".disk/info": "Ubuntu 24.04.4 LTS",
            "casper/vmlinuz": "kernel", "casper/initrd": "initrd",
            "EFI/BOOT/BOOTAA64.EFI": "arm64 loader"
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let result = try await BundledISOClassifier().classify(
            sourceFilename: "ubuntu-24.04.4-amd64.iso", mountedAt: root
        )
        #expect(result.family == .ubuntu)
        #expect(result.architecture == .unknown)
        #expect(result.recipeID == nil)
        #expect(result.supportedFirmware.isEmpty)
        #expect(result.requiredRelativePaths.isEmpty)
        #expect(result.recommendation?.contains("OS architecture is not verified") == true)
        let readiness = try assessment(result, libraryRoot: root)
        #expect(!readiness.isReady)
    }

    @Test("The accepted x64 Ubuntu metadata route retains its existing recipe selection")
    func x64DeclaredContentRetainsRecipeSelection() async throws {
        let root = try fixture(files: [
            ".disk/info": "Ubuntu-Server 24.04.4 LTS \"Noble Numbat\" - Release amd64 (20260101)",
            "casper/vmlinuz": "kernel", "casper/initrd": "initrd",
            "EFI/BOOT/BOOTX64.EFI": "x64 loader"
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let result = try await BundledISOClassifier().classify(
            sourceFilename: "debian-arm64.iso", mountedAt: root
        )
        #expect(result.family == .ubuntu)
        #expect(result.architecture == .x86_64)
        #expect(result.recipeID == "org.pxestudio.ubuntu.lts")
        #expect(result.kernelArguments == ["ip=dhcp", "boot=casper"])
        #expect(result.requiredRelativePaths == ["casper/vmlinuz", "casper/initrd"])
        #expect(result.recommendation == nil)
        #expect(!result.supportedFirmware.contains(.secureBootX64))
        let readiness = try assessment(result, libraryRoot: root)
        #expect(readiness.isReady)
        #expect(BootClientPublicationPolicy.blockReason(for: .ubuntu) == .ubuntuQ0Q1EvidenceRequired)
    }

    @Test("Architecture words in filenames, comments and unrelated sections are not mounted declarations")
    func unrelatedArchitectureWordsAreNotAuthority() async throws {
        let root = try fixture(files: [
            ".disk/info": "Ubuntu 24.04.4 LTS amd64\n# arm64 example\n",
            ".treeinfo": "[notes]\narch = arm64\n[general]\n# arch = riscv64\n",
            "casper/vmlinuz": "kernel", "casper/initrd": "initrd"
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let result = try await BundledISOClassifier().classify(
            sourceFilename: "debian-arm64.iso", mountedAt: root
        )
        #expect(result.family == .ubuntu)
        #expect(result.architecture == .x86_64)
        #expect(result.recipeID == "org.pxestudio.ubuntu.lts")
        #expect(result.recommendation == nil)
    }

    @Test("A symbolic-link ARM64 loader is excluded by the existing safe file reader")
    func symbolicLinkLoaderCannotBecomeArchitectureEvidence() async throws {
        let root = try fixture(files: [
            ".disk/info": "Ubuntu 24.04.4 LTS amd64",
            "casper/vmlinuz": "kernel", "casper/initrd": "initrd",
            "other-loader": "arm64 loader"
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let loader = root.appendingPathComponent("EFI/BOOT/BOOTAA64.EFI")
        try FileManager.default.createDirectory(at: loader.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: loader, withDestinationURL: root.appendingPathComponent("other-loader"))
        let result = try await BundledISOClassifier().classify(
            sourceFilename: "ubuntu-24.04.4-amd64.iso", mountedAt: root
        )
        #expect(result.architecture == .x86_64)
        #expect(result.recipeID == "org.pxestudio.ubuntu.lts")
        #expect(result.recommendation == nil)
    }

    @Test("Official-style long Debian amd64 headers keep recognition despite a Ubuntu filename", arguments: [
        "Debian GNU/Linux 12.12.0 \"Bookworm\" - Official amd64 DVD Binary-1 with firmware 20260209-09:59",
        "Debian GNU/Linux 12.12.0 \"Bookworm\" - Official amd64 NETINST with firmware 20260209-10:01"
    ])
    func officialDebianAMD64HeaderRetainsRecognition(_ header: String) async throws {
        let root = try fixture(files: [
            ".disk/info": header,
            "install.amd/vmlinuz": "kernel", "install.amd/initrd.gz": "initrd"
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let result = try await BundledISOClassifier().classify(
            sourceFilename: "ubuntu-24.04.4-amd64.iso", mountedAt: root
        )
        #expect(result.family == .debian)
        #expect(result.architecture == .x86_64)
        #expect(result.version == "12.12.0")
        #expect(result.requiredRelativePaths == ["install.amd/vmlinuz", "install.amd/initrd.gz"])
        #expect(result.recommendation?.contains("unsupported architecture") != true)
        #expect(!result.supportedFirmware.contains(.secureBootX64))
    }

    @Test("Official-style long Debian arm64 headers cannot inherit x64 claims", arguments: [
        "Debian GNU/Linux 12.12.0 \"Bookworm\" - Official arm64 DVD Binary-1 with firmware 20260209-09:59",
        "Debian GNU/Linux 12.12.0 \"Bookworm\" - Official arm64 NETINST with firmware 20260209-10:01"
    ])
    func officialDebianARM64HeaderVetoesX64Claims(_ header: String) async throws {
        let root = try fixture(files: [
            ".disk/info": header,
            "live/vmlinuz": "kernel", "live/initrd.img": "initrd"
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let result = try await BundledISOClassifier().classify(
            sourceFilename: "ubuntu-24.04.4-amd64.iso", mountedAt: root
        )
        #expect(result.family == .debian)
        #expect(result.architecture == .arm64)
        #expect(result.recipeID == nil)
        #expect(result.supportedFirmware.isEmpty)
        #expect(result.requiredRelativePaths.isEmpty)
        #expect(result.recommendation?.contains("ARM64") == true)
        let readiness = try assessment(result, libraryRoot: root)
        #expect(!readiness.isReady)
    }

    @Test("Edition prose, absent architecture and comments preserve the prior x64 route", arguments: [
        "Ubuntu 24.04.4 LTS amd64 Desktop nightly installer edition",
        "Ubuntu 24.04.4 LTS Desktop nightly installer edition",
        "Ubuntu 24.04.4 LTS amd64 # arm64 lab example\n# Debian 12 arm64 example\n"
    ])
    func editionProseAndCommentsDoNotVetoX64(_ header: String) async throws {
        let root = try fixture(files: [
            ".disk/info": header,
            ".treeinfo": "[general] # generated metadata\narch = amd64 # arm64 lab example\n",
            "casper/vmlinuz": "kernel", "casper/initrd": "initrd"
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let result = try await BundledISOClassifier().classify(
            sourceFilename: "debian-arm64.iso", mountedAt: root
        )
        #expect(result.family == .ubuntu)
        #expect(result.architecture == .x86_64)
        #expect(result.recipeID == "org.pxestudio.ubuntu.lts")
        #expect(result.requiredRelativePaths == ["casper/vmlinuz", "casper/initrd"])
        #expect(result.recommendation == nil)
    }

    enum ArchitectureConflict: String, CaseIterable, Sendable {
        case diskDeclarations, treeField, sameHeader, efiTargets, metadataAndLoader
    }

    /// An otherwise complete controlled structural-readiness fixture. Its x64
    /// positive control must pass; negative cases then fail for their returned
    /// classification rather than for missing source or boot-asset authority.
    private func assessment(_ classification: ISOClassification, libraryRoot: URL) throws -> BootReadinessAssessment {
        let imageID = UUID()
        let storedFilename = imageID.uuidString + ".iso"
        let source = Data("controlled managed ISO fixture".utf8)
        let sourceURL = libraryRoot.appendingPathComponent("Images/" + storedFilename)
        try FileManager.default.createDirectory(at: sourceURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try source.write(to: sourceURL)
        for path in ["casper/vmlinuz", "casper/initrd", "install.amd/vmlinuz", "install.amd/initrd.gz", "live/vmlinuz", "live/initrd.img"] {
            let assetURL = libraryRoot.appendingPathComponent("Assets/" + imageID.uuidString + "/" + path)
            try FileManager.default.createDirectory(at: assetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(("controlled " + path).utf8).write(to: assetURL)
        }
        let digest = SHA256.hash(data: source).map { String(format: "%02x", $0) }.joined()
        let image = ManagedBootImage(
            id: imageID, originalFilename: "ubuntu-24.04.4-amd64.iso", storedFilename: storedFilename,
            byteCount: Int64(source.count), sha256: digest, importedAt: Date(), classification: classification,
            state: .actionRequired
        )
        let endpoint = try HTTPServerEndpoint(address: IPv4Address("192.0.2.1"), port: 8080)
        return BootReadinessValidator().assess(
            image: image, libraryRoot: libraryRoot, endpoint: endpoint,
            requireRecordedIntegrity: false
        )
    }

    enum Conflict: String, CaseIterable, Sendable {
        case diskHeaders, diskAndTree, duplicateTreeFamily, windowsAndLinux
    }

    private func fixture(files: [String: String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("IPXease-mounted-identity-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        do {
            for (path, text) in files {
                let url = root.appendingPathComponent(path)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(text.utf8).write(to: url)
            }
            return root
        } catch {
            try? FileManager.default.removeItem(at: root)
            throw error
        }
    }
}
