import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Managed Windows import uses actual installation metadata")
struct ManagedLibraryWindowsInspectionTests {
    @Test("An unlisted Windows ISO imports and persists its inspected generic boot preparation")
    func unlistedMediaImportsWithActualFacts() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let library = try fixture.makeLibrary()
        let imported = try await library.importISO(from: fixture.source)

        #expect(imported.state == .ready)
        #expect(imported.classification.family == .windows11)
        #expect(imported.classification.recipeID == "org.pxestudio.windows.x64")
        #expect(imported.classification.windowsMedia?.build == 26_300)
        #expect(imported.classification.windowsMedia?.servicingBuild == 9_457)
        #expect(imported.classification.windowsMedia?.bootIndex == 2)
        #expect(imported.classification.windowsMedia?.editions == ["Windows 11 IoT Enterprise"])
        #expect(imported.classification.version == "26300.9457")
        #expect(imported.classification.recipePackID == RecipePackManifest.builtInCore.packID)
        #expect(imported.classification.recipePackManifestSHA256?.count == 64)
        #expect(imported.sourceIntegrityState == .verified)
        #expect(imported.extractedAssetIntegrityState == .verified)
        #expect(imported.extractedAssetIntegrity?.map(\.relativePath) == ["boot/bcd", "boot/boot.sdi", "sources/boot.wim"])
        let digest = try #require(imported.sha256)
        #expect(WindowsMediaQualificationCatalog.match(sha256: digest, byteCount: imported.byteCount) == nil)
        #expect(await fixture.mounter.unmountCount == 1)
        #expect(!FileManager.default.fileExists(atPath: fixture.parent.appendingPathComponent("State/iso-mount.json").path))
        let storedName = try #require(imported.storedFilename)
        #expect(try Data(contentsOf: fixture.libraryRoot.appendingPathComponent("Images/\(storedName)")) == fixture.sourceBytes)
        #expect(try Data(contentsOf: fixture.source) == fixture.sourceBytes)

        let reopened = try fixture.makeLibrary()
        let persisted = try #require(try await reopened.catalogSnapshot().images.first)
        #expect(persisted.state == .ready)
        #expect(persisted.classification == imported.classification)
        #expect(persisted.sourceIntegrity?.sha256 == imported.sourceIntegrity?.sha256)
        #expect(persisted.sourceIntegrity?.byteCount == imported.sourceIntegrity?.byteCount)
        #expect(persisted.extractedAssetIntegrity == imported.extractedAssetIntegrity)
    }

    @Test("Malformed or incomplete Windows media remains imported and cannot receive a boot recipe",
          arguments: [Failure.corruptBootWIM, .missingSetupHost, .esdOnly])
    func invalidMediaStaysActionRequired(failure: Failure) async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        switch failure {
        case .corruptBootWIM: try Data("not-a-wim".utf8).write(to: fixture.media("sources/boot.wim"))
        case .missingSetupHost: try FileManager.default.removeItem(at: fixture.media("sources/setuphost.exe"))
        case .esdOnly:
            try FileManager.default.moveItem(at: fixture.media("sources/install.wim"),
                                            to: fixture.media("sources/install.esd"))
        }
        let library = try fixture.makeLibrary()
        let imported = try await library.importISO(from: fixture.source)
        #expect(imported.state == .actionRequired)
        #expect(imported.classification.recipeID == nil)
        #expect(imported.classification.windowsMedia == nil)
        #expect(imported.classification.requiredRelativePaths.isEmpty)
        #expect(imported.classification.supportedFirmware.isEmpty)
        #expect(imported.classification.recipePackID == nil)
        #expect(imported.classification.recipePackManifestSHA256 == nil)
        #expect(imported.classification.recommendation?.contains(failure.messageToken) == true)
        #expect(imported.statusMessage == imported.classification.recommendation)
        #expect(imported.sourceIntegrityState == .verified)
        #expect(imported.extractedAssetIntegrityState != .verified)
        #expect(await fixture.mounter.unmountCount == 1)
        #expect(!FileManager.default.fileExists(atPath: fixture.libraryRoot.appendingPathComponent("Assets/\(imported.id.uuidString)").path))
        #expect(try Data(contentsOf: fixture.source) == fixture.sourceBytes)
        let persisted = try #require(try await library.catalogSnapshot().images.first)
        #expect(persisted.id == imported.id)
        #expect(persisted.state == .actionRequired)
        #expect(persisted.classification.recipeID == nil)
    }

    enum Failure: Sendable {
        case corruptBootWIM, missingSetupHost, esdOnly
        var messageToken: String {
            switch self {
            case .corruptBootWIM: "WIM"
            case .missingSetupHost: "sources/setuphost.exe"
            case .esdOnly: "ESD"
            }
        }
    }

    /// The mounter is the sole fixture seam. This exercises the production
    /// catalog, classifier, inspector, extraction, readiness and recipe binding;
    /// its synthetic files do not establish a real ISO or client boot result.
    private struct Fixture {
        let parent: URL
        let libraryRoot: URL
        let mountedRoot: URL
        let source: URL
        let sourceBytes = Data(repeating: 0x49, count: 512 * 1_024)
        let mounter: FixtureMounter

        init() throws {
            parent = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
                .appendingPathComponent("ManagedWindowsInspection-\(UUID().uuidString)", isDirectory: true)
            libraryRoot = parent.appendingPathComponent("Library", isDirectory: true)
            mountedRoot = parent.appendingPathComponent("MountedWindows", isDirectory: true)
            source = parent.appendingPathComponent("windows10-arm64-misleading-name.iso")
            mounter = FixtureMounter(root: mountedRoot)
            for path in ["sources", "boot", "efi/boot"] {
                try FileManager.default.createDirectory(at: mountedRoot.appendingPathComponent(path),
                                                        withIntermediateDirectories: true)
            }
            try sourceBytes.write(to: source)
            try Data("fixture-bcd".utf8).write(to: media("boot/bcd"))
            try Data("fixture-sdi".utf8).write(to: media("boot/boot.sdi"))
            try executable(subsystem: 2).write(to: media("setup.exe"))
            try executable(subsystem: 2).write(to: media("sources/setuphost.exe"))
            try executable(subsystem: 10).write(to: media("efi/boot/bootx64.efi"))
            try wim(entries: [image(1, name: "Windows PE", type: "WindowsPE", build: 26_100),
                              image(2, name: "Windows Setup", type: "WindowsPE", build: 26_100)],
                    bootIndex: 2).write(to: media("sources/boot.wim"))
            try wim(entries: [image(1, name: "Windows 11 IoT Enterprise", type: "Client", build: 26_300)])
                .write(to: media("sources/install.wim"))
        }

        func media(_ path: String) -> URL { mountedRoot.appendingPathComponent(path) }

        func makeLibrary() throws -> ManagedLibrary {
            try ManagedLibrary(root: libraryRoot, mounter: mounter, gemmaClassifier: nil,
                               availableCapacity: { _ in 32 * 1_024 * 1_024 * 1_024 })
        }

        private func image(_ index: Int, name: String, type: String, build: UInt32) -> String {
            """
            <IMAGE INDEX="\(index)"><NAME>\(name)</NAME><WINDOWS><ARCH>9</ARCH>
            <EDITIONID>\(type == "Client" ? "IoTEnterprise" : "WindowsPE")</EDITIONID><INSTALLATIONTYPE>\(type)</INSTALLATIONTYPE>
            <LANGUAGES><LANGUAGE>en-US</LANGUAGE><DEFAULT>en-US</DEFAULT></LANGUAGES>
            <VERSION><MAJOR>10</MAJOR><MINOR>0</MINOR><BUILD>\(build)</BUILD><SPBUILD>9457</SPBUILD></VERSION></WINDOWS></IMAGE>
            """
        }

        private func wim(entries: [String], bootIndex: Int = 0) throws -> Data {
            var xml = Data([0xFF, 0xFE])
            xml.append(try #require(("<WIM>" + entries.joined() + "</WIM>").data(using: .utf16LittleEndian)))
            var header = Data(repeating: 0, count: 208)
            header.replaceSubrange(0..<8, with: [0x4D, 0x53, 0x57, 0x49, 0x4D, 0, 0, 0])
            put(208, at: 8, size: 4, in: &header)
            put(0x10D00, at: 12, size: 4, in: &header)
            put(1, at: 40, size: 2, in: &header)
            put(1, at: 42, size: 2, in: &header)
            put(UInt64(entries.count), at: 44, size: 4, in: &header)
            put(UInt64(bootIndex), at: 120, size: 4, in: &header)
            put(UInt64(xml.count), at: 72, size: 7, in: &header)
            header[79] = 2
            put(208, at: 80, size: 8, in: &header)
            put(UInt64(xml.count), at: 88, size: 8, in: &header)
            header.append(xml)
            return header
        }

        private func executable(subsystem: UInt16) -> Data {
            var data = Data(repeating: 0, count: 1_024)
            data[0] = 0x4D; data[1] = 0x5A
            put(0x80, at: 0x3C, size: 4, in: &data)
            data.replaceSubrange(0x80..<0x84, with: [0x50, 0x45, 0, 0])
            put(0x8664, at: 0x84, size: 2, in: &data)
            put(1, at: 0x86, size: 2, in: &data)
            put(240, at: 0x94, size: 2, in: &data)
            put(0x22, at: 0x96, size: 2, in: &data)
            put(0x20B, at: 0x98, size: 2, in: &data)
            put(0x1000, at: 0x98 + 16, size: 4, in: &data)
            put(0x1000, at: 0x98 + 32, size: 4, in: &data)
            put(0x200, at: 0x98 + 36, size: 4, in: &data)
            put(0x2000, at: 0x98 + 56, size: 4, in: &data)
            put(0x200, at: 0x98 + 60, size: 4, in: &data)
            put(UInt64(subsystem), at: 0x98 + 68, size: 2, in: &data)
            put(16, at: 0x98 + 108, size: 4, in: &data)
            put(0x200, at: 0x188 + 8, size: 4, in: &data)
            put(0x1000, at: 0x188 + 12, size: 4, in: &data)
            put(0x200, at: 0x188 + 16, size: 4, in: &data)
            put(0x200, at: 0x188 + 20, size: 4, in: &data)
            put(0x6000_0020, at: 0x188 + 36, size: 4, in: &data)
            data[512] = 0xC3
            return data
        }

        private func put(_ value: UInt64, at offset: Int, size: Int, in data: inout Data) {
            for index in 0..<size { data[offset + index] = UInt8(truncatingIfNeeded: value >> (index * 8)) }
        }
    }

    private actor FixtureMounter: DiskImageMounting {
        let root: URL
        private(set) var unmountCount = 0
        init(root: URL) { self.root = root }
        func mountReadOnly(imageURL: URL) async throws -> MountedDiskImage {
            MountedDiskImage(deviceIdentifier: "disk99", mountPoint: root, sourceImageURL: imageURL)
        }
        func unmount(_ image: MountedDiskImage) async throws { unmountCount += 1 }
    }
}
