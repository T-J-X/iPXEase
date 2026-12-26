import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Windows driver boot preparation")
struct WindowsDriverBootPreparationTests {
    private let base = Data(([
        "@echo off", "setlocal", "wpeinit",
        "echo protected source preparation",
        "if defined PXE_UNATTEND (",
        "start \"\" /wait X:\\setup.exe /installfrom %PXE_INSTALL_IMAGE% /unattend:%PXE_UNATTEND%",
        ") else (",
        "start \"\" /wait X:\\setup.exe /installfrom %PXE_INSTALL_IMAGE%",
        ")",
    ].joined(separator: "\r\n") + "\r\n").utf8)

    @Test("both attended and unattended Setup stage the identical loaded package")
    func loadedDriverIsAlsoStagedIntoTarget() throws {
        let profileID = UUID()
        let manifest = fixture()
        let data = try WindowsDriverBootPreparation.installScript(
            base: base, profileID: profileID, manifest: manifest
        )
        let script = try #require(String(data: data, encoding: .utf8))
        let root = "X:\\IPXeaseDrivers\\\(profileID.uuidString)"
        #expect(script.contains("drvload \"%PXE_DRIVER_ROOT%\\driver.inf\""))
        #expect(script.components(separatedBy: "/InstallDrivers \"\(root)\"").count == 3)
        #expect(script.contains("/unattend:%PXE_UNATTEND%"))
        let loading = try #require(script.range(of: "drvload"))
        let handoff = try #require(script.range(of: "echo protected source preparation"))
        #expect(loading.lowerBound < handoff.lowerBound)
        #expect(script.contains("if errorlevel 1 goto ipxease_driver_failed"))
        for file in manifest.files {
            #expect(script.contains("%PXE_DRIVER_ROOT%\\\(file.filename)"))
        }
    }

    @Test("two profiles for one ISO have distinct routes and injection names")
    func packageInjectionIsProfileBound() throws {
        let imageID = UUID()
        let first = try WindowsDriverBootPreparation.wimBootFiles(
            imageID: imageID, profileID: UUID(), manifest: fixture()
        )
        let second = try WindowsDriverBootPreparation.wimBootFiles(
            imageID: imageID, profileID: UUID(), manifest: fixture()
        )
        #expect(Set(first.map(\.source)).isDisjoint(with: second.map(\.source)))
        #expect(Set(first.map(\.destinationName)).isDisjoint(with: second.map(\.destinationName)))
        #expect(first.allSatisfy { $0.source.rawValue.hasPrefix("assets/\(imageID.uuidString)/drivers/") })
    }

    @Test("all five VMD files survive the pinned loader name limit and match batch lookups")
    func vmdAliasesSurvivePinnedLoader() throws {
        let profileID = UUID()
        let imageID = UUID()
        let filenames = ["iaStorVD.inf", "iaStorVD.cat", "iaStorVD.sys", "RstMwService.exe", "RstMwEventLogMsg.dll"]
        let manifest = WindowsDriverPayloadManifest(
            sourceID: UUID(), infFilename: "iaStorVD.inf",
            files: filenames.map {
                .init(filename: $0, byteCount: 20, sha256: String(repeating: "a", count: 64))
            }
        )
        let bootFiles = try WindowsDriverBootPreparation.wimBootFiles(
            imageID: imageID, profileID: profileID, manifest: manifest
        )
        let script = try #require(String(data: WindowsDriverBootPreparation.installScript(
            base: base, profileID: profileID, manifest: manifest
        ), encoding: .utf8))
        let aliases = bootFiles.map(\.destinationName)
        #expect(Set(aliases).count == 5)
        // v2.9.0 stores at most 31 name bytes plus a separate NUL terminator.
        #expect(aliases.allSatisfy { $0.utf8.allSatisfy { $0 < 128 } && $0.utf8.count <= 31 })
        #expect(Set(aliases.map { String($0.prefix(31)) }).count == 5)
        for (original, bootFile) in zip(filenames, bootFiles) {
            #expect(script.contains("if not exist \"%~dp0\(bootFile.destinationName)\""))
            #expect(script.contains("copy /b \"%~dp0\(bootFile.destinationName)\" \"%PXE_DRIVER_ROOT%\\\(original)\""))
            #expect(bootFile.source.rawValue == "assets/\(imageID.uuidString)/drivers/\(profileID.uuidString)/\(original)")
        }
        #expect(script.contains("drvload \"%PXE_DRIVER_ROOT%\\iaStorVD.inf\""))
        #expect(try WindowsDriverBootPreparation.wimBootFiles(
            imageID: imageID, profileID: profileID, manifest: manifest
        ) == bootFiles)
        let qualification = WindowsMediaQualification(
            isoSHA256: String(repeating: "a", count: 64), isoByteCount: 1,
            displayName: "Driver injection mechanics fixture",
            metadata: WindowsMediaMetadata(
                qualificationID: "driver-injection-fixture", build: 26_100,
                servicingBuild: 1, language: "en-US", bootIndex: 2,
                // Explicit executing-build assumptions for these synthetic
                // mechanics; this fixture is not source-inspection proof.
                editions: ["Windows mechanics fixture"],
                bootBuild: 26_100, bootServicingBuild: 1
            ), requiredFiles: []
        )
        let image = ManagedBootImage(
            id: imageID, originalFilename: "fixture.iso", storedFilename: "\(imageID.uuidString).iso",
            byteCount: 1, sha256: qualification.isoSHA256, importedAt: Date(),
            classification: qualification.classification(), state: .ready
        )
        let endpoint = try HTTPServerEndpoint(address: IPv4Address("192.0.2.80"), port: 8080)
        let candidate = try BootImageScriptFactory.makeBootEntry(
            image, endpoint: endpoint, libraryRoot: URL(fileURLWithPath: "/unused"),
            windowsSetupProfileID: profileID, windowsDriverFiles: bootFiles,
            windowsInstallScriptProfileID: profileID
        )
        let entry = try #require(candidate)
        guard case .windows(_, let fullFiles) = entry.payload else {
            Issue.record("The Windows injection fixture did not create a Windows payload")
            return
        }
        #expect(fullFiles.allSatisfy { $0.destinationName.utf8.count <= 31 })
        #expect(Set(fullFiles.map(\.destinationName)).count == fullFiles.count)
        let rendered = try PXECore.IPXEScriptRenderer.renderBootScript(endpoint: endpoint, entry: entry)
        for alias in aliases {
            #expect(rendered.contains("initrd --name \(alias) "))
        }
    }

    @Test("duplicate Windows names and excessive packages fail before creating boot or batch files")
    func rejectsDuplicateOrExcessiveInjection() {
        var duplicate = fixture()
        duplicate.files.append(.init(filename: "DRIVER.SYS", byteCount: 40, sha256: String(repeating: "d", count: 64)))
        #expect(throws: ServiceError.self) {
            try WindowsDriverBootPreparation.wimBootFiles(imageID: UUID(), profileID: UUID(), manifest: duplicate)
        }
        #expect(throws: ServiceError.self) {
            try WindowsDriverBootPreparation.installScript(base: base, profileID: UUID(), manifest: duplicate)
        }
        var excessive = fixture()
        excessive.files += (0..<14).map {
            .init(filename: "companion\($0).sys", byteCount: 1, sha256: String(repeating: "e", count: 64))
        }
        #expect(throws: ServiceError.self) {
            try WindowsDriverBootPreparation.wimBootFiles(imageID: UUID(), profileID: UUID(), manifest: excessive)
        }
        #expect(throws: ServiceError.self) {
            try WindowsDriverBootPreparation.installScript(base: base, profileID: UUID(), manifest: excessive)
        }
    }

    @Test("unsafe names and changed handoff templates fail before producing a script")
    func rejectsUnsafeOrUnexpectedInput() {
        var manifest = fixture()
        manifest.infFilename = "driver.inf&echo-error"
        manifest.files[0].filename = manifest.infFilename
        #expect(throws: (any Error).self) {
            try WindowsDriverBootPreparation.installScript(base: base, profileID: UUID(), manifest: manifest)
        }
        #expect(throws: (any Error).self) {
            try WindowsDriverBootPreparation.installScript(
                base: Data("@echo off\r\n".utf8), profileID: UUID(), manifest: fixture()
            )
        }
    }

    @Test("historical customization JSON decodes without a driver delivery selection")
    func legacyCustomizationDoesNotSelectDrivers() throws {
        let original = BootInstallCustomizationProfile(displayName: "Existing", notes: "keep notes", driverSourceID: UUID())
        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(BootInstallCustomizationProfile.self, from: encoded)
        #expect(decoded == original)
        #expect(decoded.windowsDriverPayload == nil)
        #expect(decoded.driverSourceID == original.driverSourceID)
    }

    private func fixture() -> WindowsDriverPayloadManifest {
        .init(sourceID: UUID(), infFilename: "driver.inf", files: [
            .init(filename: "driver.inf", byteCount: 20, sha256: String(repeating: "a", count: 64)),
            .init(filename: "driver.cat", byteCount: 30, sha256: String(repeating: "b", count: 64)),
            .init(filename: "driver.sys", byteCount: 40, sha256: String(repeating: "c", count: 64)),
        ])
    }
}
