import CryptoKit
import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Windows driver publication uses the executing Windows PE build")
struct WindowsDriverPublicationCapabilityTests {
    @Test("older or unrecorded Windows PE cannot inherit a newer install image's driver capability", arguments: [Int?(19_041), nil])
    func rejectsUnsupportedBootBuildWithoutReplacingActive(_ bootBuild: Int?) async throws {
        let fixture = try DriverPublicationFixture(bootBuild: bootBuild)
        defer { fixture.remove() }
        let publisher = try fixture.publisher()

        // A real no-driver publication establishes that the media, session and
        // fixture paths are admitted before exercising the driver-only guard.
        let baseline = try await publisher.publish(
            catalog: fixture.catalog, profiles: [fixture.profile(withDrivers: false)],
            serverAddress: fixture.endpoint.address.rawValue, httpPort: Int(fixture.endpoint.port)
        )
        let menuBefore = try Data(contentsOf: baseline.generationURL.appendingPathComponent("menu.ipxe"))
        let baselineManifest = try fixture.manifest(for: baseline)
        #expect(baselineManifest.profileIDs == [fixture.profileID])
        #expect(!baselineManifest.assets.contains { $0.route.contains("/drivers/") })

        var rejection: String?
        do {
            _ = try await publisher.publish(
                catalog: fixture.catalog, profiles: [fixture.profile(withDrivers: true)],
                serverAddress: fixture.endpoint.address.rawValue, httpPort: Int(fixture.endpoint.port)
            )
            Issue.record("Unsupported Windows PE unexpectedly published attached drivers.")
        } catch ServiceError.invalidConfiguration(let message) {
            rejection = message
        }
        let message = try #require(rejection)
        #expect(message.contains("Windows PE 24H2 or later boot media"))
        let validatedActive = try await publisher.validatedActivePublication()
        let active = try #require(validatedActive)
        #expect(active.generationID == baseline.generationID)
        #expect(active.generationURL == baseline.generationURL)
        let menuAfter = try Data(contentsOf: active.generationURL.appendingPathComponent("menu.ipxe"))
        #expect(menuAfter == menuBefore)
        #expect(active.payloadsAreSelfContained)
    }

    @Test("Windows PE 26100 with install build 26300 publishes sealed profile-bound drivers and Setup handoff")
    func publishesSupportedBootBuild() async throws {
        let fixture = try DriverPublicationFixture(bootBuild: 26_100)
        defer { fixture.remove() }
        let publisher = try fixture.publisher()
        let publication = try await publisher.publish(
            catalog: fixture.catalog, profiles: [fixture.profile(withDrivers: true)],
            serverAddress: fixture.endpoint.address.rawValue, httpPort: Int(fixture.endpoint.port)
        )
        let validatedActive = try await publisher.validatedActivePublication()
        let active = try #require(validatedActive)
        #expect(active.generationID == publication.generationID)
        #expect(active.payloadsAreSelfContained)
        let manifest = try fixture.manifest(for: active)
        #expect(manifest.imageIDs == [fixture.image.id])
        #expect(manifest.profileIDs == [fixture.profileID])
        // This policy seam exercises publication mechanics. It does not issue
        // a physical boot qualification or campaign admission.
        #expect(manifest.qualificationAdmissions?.isEmpty == true)

        let driverPrefix = "/assets/\(fixture.image.id.uuidString)/drivers/\(fixture.profileID.uuidString)/"
        let driverAssets = manifest.assets.filter { $0.route.hasPrefix(driverPrefix) }
        #expect(Set(driverAssets.map(\.route)) == Set(fixture.driverManifest.files.map { driverPrefix + $0.filename }))
        for file in fixture.driverManifest.files {
            let asset = try #require(driverAssets.first { $0.route == driverPrefix + file.filename })
            let publishedURL = active.generationURL.appendingPathComponent(asset.relativePath)
            let published = try Data(contentsOf: publishedURL)
            let original = try Data(contentsOf: fixture.driverSource.appendingPathComponent(file.filename))
            #expect(published == original)
            #expect(asset.byteCount == file.byteCount)
            #expect(asset.sha256 == file.sha256)
            #expect(DriverPublicationFixture.digest(published) == file.sha256)
            try fixture.requireReadOnlyRegularFile(publishedURL)
        }

        let batchRoute = "/assets/\(fixture.image.id.uuidString)/session/install-\(fixture.profileID.uuidString).bat"
        let batchAsset = try #require(manifest.assets.first { $0.route == batchRoute })
        let batchURL = active.generationURL.appendingPathComponent(batchAsset.relativePath)
        let batchData = try Data(contentsOf: batchURL)
        let batch = try #require(String(data: batchData, encoding: .utf8))
        #expect(batch.contains("drvload \"%PXE_DRIVER_ROOT%\\example.inf\""))
        let installDrivers = "/InstallDrivers \"X:\\IPXeaseDrivers\\\(fixture.profileID.uuidString)\""
        #expect(batch.components(separatedBy: installDrivers).count == 3)
        #expect(batch.contains("exit /b 6"))
        #expect(DriverPublicationFixture.digest(batchData) == batchAsset.sha256)
        try fixture.requireReadOnlyRegularFile(batchURL)

        let scriptRoute = "/boot/profile/\(fixture.profileID.uuidString).ipxe"
        let profileScript = try #require(manifest.scripts.first { $0.route == scriptRoute })
        let scriptData = try Data(contentsOf: active.generationURL.appendingPathComponent(profileScript.relativePath))
        let script = try #require(String(data: scriptData, encoding: .utf8))
        #expect(script.contains(batchRoute))
        for file in fixture.driverManifest.files {
            let alias = WindowsDriverBootPreparation.injectedFilename(profileID: fixture.profileID, filename: file.filename)
            #expect(script.contains(driverPrefix + file.filename))
            #expect(script.contains(alias))
            #expect(batch.contains(alias))
        }
    }
}

/// All bytes and inspection facts are synthetic and disposable. The receipt
/// binds these fixture facts to their fixture source identity; it is not proof
/// that a WIM was parsed, a driver was signed, or a Windows install succeeded.
private struct DriverPublicationFixture {
    let root: URL
    let library: URL
    let driverSource: URL
    let endpoint: HTTPServerEndpoint
    let image: ManagedBootImage
    let profileID = UUID()
    let reference: WindowsDriverDeliveryReference
    let driverManifest: WindowsDriverPayloadManifest
    let context: WindowsBootPublicationContext
    let wimboot: URL

    var catalog: ImageCatalog { ImageCatalog(revision: 1, images: [image]) }

    init(bootBuild: Int?) throws {
        // The publisher standardizes its library URL. On Darwin that can turn
        // physical /private/var temporary paths back into the /var symlink,
        // which the driver importer's O_NOFOLLOW traversal correctly rejects.
        // Use a disposable directory under the physical user cache instead.
        let cache = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        guard let physicalPath = realpath(cache.path, nil) else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        let physicalCache = URL(fileURLWithPath: String(cString: physicalPath), isDirectory: true)
        free(physicalPath)
        let fixtureRoot = physicalCache.appendingPathComponent("ipxease-driver-publication-\(UUID().uuidString)", isDirectory: true)
        try #require(fixtureRoot.standardizedFileURL.path == fixtureRoot.path)
        root = fixtureRoot
        library = fixtureRoot.appendingPathComponent("library", isDirectory: true)
        driverSource = fixtureRoot.appendingPathComponent("source", isDirectory: true)
        endpoint = try HTTPServerEndpoint(address: IPv4Address("192.0.2.44"), port: 8_080)
        wimboot = fixtureRoot.appendingPathComponent("wimboot")
        do {
            for directory in [fixtureRoot, library, driverSource] {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            }
            let imageID = UUID()
            let sourceData = Data(repeating: 0xA3, count: 4_096)
            let sourceDigest = Self.digest(sourceData)
            let storedFilename = "\(imageID.uuidString).iso"
            try Self.write(sourceData, to: library.appendingPathComponent("Images/\(storedFilename)"))
            let assetRoot = library.appendingPathComponent("Assets/\(imageID.uuidString)")
            let sourcePaths = ["boot/bcd", "boot/boot.sdi", "sources/boot.wim", "sources/install.wim", "sources/setuphost.exe", "setup.exe", "efi/boot/bootx64.efi"]
            let records = try sourcePaths.map { path -> WindowsMediaQualification.RequiredFile in
                let bytes = Data(repeating: path.hasSuffix(".wim") ? 0xB4 : 0xC5, count: 256)
                if ["boot/bcd", "boot/boot.sdi", "sources/boot.wim"].contains(path) {
                    try Self.write(bytes, to: assetRoot.appendingPathComponent(path))
                }
                return .init(relativePath: path, byteCount: Int64(bytes.count), sha256: path.hasSuffix(".wim") ? nil : Self.digest(bytes))
            }.sorted { $0.relativePath < $1.relativePath }
            var metadata = WindowsMediaMetadata(
                qualificationID: WindowsMediaQualificationResolver.inspectionIDPrefix + sourceDigest,
                build: 26_300, servicingBuild: 9_457, language: "en-US", bootIndex: 2,
                editions: ["Windows 11 IoT Enterprise"], bootBuild: bootBuild,
                bootServicingBuild: bootBuild == nil ? nil : 1_742
            )
            metadata.inspectedSource = try WindowsMediaQualificationResolver.recordInspection(
                metadata: metadata, isoSHA256: sourceDigest, isoByteCount: Int64(sourceData.count),
                requiredFiles: records, supportedFirmware: [.bios, .uefiX64]
            )
            let descriptor = WindowsMediaQualification(
                isoSHA256: sourceDigest, isoByteCount: Int64(sourceData.count),
                displayName: "Synthetic Windows driver publication", metadata: metadata, requiredFiles: records
            )
            var candidate = ManagedBootImage(
                id: imageID, originalFilename: "synthetic-windows.iso", storedFilename: storedFilename,
                byteCount: Int64(sourceData.count), sha256: sourceDigest, importedAt: Date(),
                classification: descriptor.classification(recipeID: WindowsMediaQualificationResolver.inspectedRecipeID), state: .ready,
                sourceIntegrityState: .verified,
                sourceIntegrity: SourceIntegrityRecord(byteCount: Int64(sourceData.count), sha256: sourceDigest)
            )
            _ = try #require(WindowsMediaQualificationResolver.resolve(image: candidate, historicalQualifications: []))
            let assessment = BootReadinessValidator(windowsMediaQualifications: []).assess(
                image: candidate, libraryRoot: library, endpoint: endpoint, requireRecordedIntegrity: false
            )
            try #require(assessment.isReady, Comment(rawValue: assessment.message ?? "Fixture must reach driver publication."))
            candidate.sourceIntegrity = assessment.sourceIntegrity
            candidate.extractedAssetIntegrityState = .verified
            candidate.extractedAssetIntegrity = assessment.assetIntegrity
            image = candidate

            let inf = """
            [Version]
            Signature="$Windows NT$"
            Provider=Example
            Class=SCSIAdapter
            CatalogFile=example.cat
            [Manufacturer]
            Example=Example,NTamd64
            [Example.NTamd64]
            %Device%=Install,PCI\\VEN_8086&DEV_467F
            [Install]
            CopyFiles=Payload
            [Payload]
            example.sys
            """
            try Data(inf.utf8).write(to: driverSource.appendingPathComponent("example.inf"))
            try Data(repeating: 0xD6, count: 193).write(to: driverSource.appendingPathComponent("example.cat"))
            try Data(repeating: 0xE7, count: 194).write(to: driverSource.appendingPathComponent("example.sys"))
            reference = try WindowsDriverPayloadImporter.importDirectory(driverSource, sourceID: UUID(), libraryRoot: library)
            driverManifest = try WindowsDriverPayloadImporter.resolveAndValidate(reference, libraryRoot: library)
            try Data("synthetic-wimboot".utf8).write(to: wimboot)
            let now = Date()
            let expires = now.addingTimeInterval(3_600)
            let sessionID = UUID()
            let admission = try WindowsSMBSessionAdmission(
                sessionID: sessionID, shareName: "PXEStudio-0123456789abcdef0123456789abcdef",
                principal: "pxe-session", clientBinding: "test-client", credentialReference: UUID(), expiresAt: expires
            )
            let bootstrap = Data(repeating: 0x5A, count: 64 * 1_024)
            let handoff = try WindowsSMBCredentialHandoff(
                sessionID: sessionID, brokerAddress: endpoint.address, brokerPort: 9_091,
                oneTimeToken: String(repeating: "a", count: 64), tokenFingerprint: String(repeating: "b", count: 16),
                bootstrapExecutable: bootstrap, bootstrapSHA256: Self.digest(bootstrap)
            )
            let bindingRoot = fixtureRoot.appendingPathComponent("binding", isDirectory: true)
            try FileManager.default.createDirectory(at: bindingRoot, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            let bindingURL = bindingRoot.appendingPathComponent("pxease-media.iso")
            let bindingData = Data(repeating: 0xA5, count: 34 * 1_024)
            try bindingData.write(to: bindingURL, options: .withoutOverwriting)
            guard chmod(bindingURL.path, 0o400) == 0, chmod(bindingRoot.path, 0o500) == 0 else {
                throw ServiceError.invalidConfiguration("Could not seal the synthetic media-binding fixture.")
            }
            let binding = WindowsSetupMediaBindingArtifact(
                containerURL: bindingURL, byteCount: Int64(bindingData.count), sha256: Self.digest(bindingData),
                markerByteCount: Int64(SystemWindowsSetupMediaBindingBuilder.markerData.count),
                markerSHA256: SystemWindowsSetupMediaBindingBuilder.markerSHA256
            )
            let baseScript = [
                "@echo off", "setlocal", "wpeinit", "if defined PXE_UNATTEND (",
                "start \"\" /wait X:\\setup.exe /installfrom %PXE_INSTALL_IMAGE% /unattend:%PXE_UNATTEND%",
                ") else (", "start \"\" /wait X:\\setup.exe /installfrom %PXE_INSTALL_IMAGE%", ")",
            ].joined(separator: "\r\n") + "\r\n"
            context = WindowsBootPublicationContext(
                imageID: imageID, shareName: admission.shareName, admission: admission,
                serverAddress: endpoint.address, createdAt: now, expiresAt: expires,
                installScript: Data(baseScript.utf8), winpeshlConfiguration: Data("[LaunchApps]\r\ninstall.bat\r\n".utf8),
                credentialHandoff: handoff, mediaBinding: binding
            )
        } catch {
            Self.removeOwnedFixture(fixtureRoot)
            throw error
        }
    }

    func profile(withDrivers: Bool) -> BootProfile {
        BootProfile(
            id: profileID, name: "Synthetic driver test", imageID: image.id, isDefault: true,
            allowedFirmware: [.uefiX64], installMode: .manual, windowsSMBMode: .authenticatedSession,
            customization: withDrivers ? BootInstallCustomizationProfile(driverSourceID: reference.sourceID, windowsDriverPayload: reference) : nil
        )
    }

    func publisher() throws -> BootScriptPublisher {
        let capacity: @Sendable (URL) throws -> Int64? = { _ in 100 * 1_024 * 1_024 * 1_024 }
        let budget = try BootPayloadStorageBudget(capacityRoot: library, availableCapacity: capacity)
        return BootScriptPublisher(
            libraryRoot: library, faultInjector: { _, _ in }, availableCapacity: capacity,
            windowsWimbootURL: wimboot, windowsPublicationContexts: [image.id: context], windowsMediaQualifications: [],
            publicationBlockReasonForFamily: { _ in nil }, bootPayloadStorageBudget: budget
        )
    }

    func manifest(for publication: BootPublication) throws -> BootGenerationManifest {
        try JSONDecoder().decode(BootGenerationManifest.self, from: Data(contentsOf: publication.generationURL.appendingPathComponent("manifest.json")))
    }

    func requireReadOnlyRegularFile(_ url: URL) throws {
        var stamp = stat()
        try #require(lstat(url.path, &stamp) == 0)
        #expect(stamp.st_mode & S_IFMT == S_IFREG)
        #expect(stamp.st_mode & 0o222 == 0)
    }

    func remove() { Self.removeOwnedFixture(root) }

    private static func removeOwnedFixture(_ root: URL) {
        // Immutable publication and binding directories must become writable
        // before deleting this test's unique disposable subtree.
        _ = chmod(root.path, 0o700)
        if let entries = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) {
            for case let url as URL in entries {
                var stamp = stat()
                if lstat(url.path, &stamp) == 0, stamp.st_mode & S_IFMT == S_IFDIR {
                    _ = chmod(url.path, 0o700)
                }
            }
        }
        try? FileManager.default.removeItem(at: root)
    }

    private static func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try data.write(to: url)
    }

    static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
}
