import CryptoKit
import Foundation
import PXECore
@testable import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Boot readiness truth")
struct ReadinessTests {
    @Test("filename-only classification stays unknown")
    func rejectsFilenameOnlyClassification() async throws {
        for filename in ["ubuntu-24.04.2.iso", "windows11.iso"] {
            let classification = try await BundledISOClassifier().classify(
                sourceFilename: filename,
                mountedAt: nil
            )

            #expect(classification.family == .unknown)
            #expect(classification.architecture == .unknown)
            #expect(classification.recipeID == nil)
            #expect(classification.supportedFirmware.isEmpty)
            #expect(classification.requiredRelativePaths.isEmpty)
            #expect(classification.recommendation?.contains("Filename") == true)
        }
    }

    @Test("Windows inspection stays action-required and stages no boot assets")
    func quarantinesWindowsMedia() async throws {
        let root = try readinessTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        for (path, contents) in [
            ("sources/boot.wim", "wim"),
            ("sources/product.ini", "BuildNumber = 26100"),
            ("boot/bcd", "bcd"),
            ("boot/boot.sdi", "sdi"),
        ] {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data(contents.utf8).write(to: url)
        }

        let classification = try await BundledISOClassifier().classify(
            sourceFilename: "installer.iso",
            mountedAt: root
        )

        #expect(classification.family == .windows11)
        #expect(classification.architecture == .unknown)
        #expect(classification.recipeID == nil)
        #expect(classification.supportedFirmware.isEmpty)
        #expect(classification.requiredRelativePaths.isEmpty)
        #expect(classification.recommendation?.contains("disabled") == true)
    }

    @Test("Windows and Secure Boot claims cannot become Ready")
    func rejectsUnqualifiedBootPaths() throws {
        let fixture = try makeReadyFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let validator = BootReadinessValidator()
        let endpoint = try HTTPServerEndpoint(address: IPv4Address("192.0.2.1"), port: 8080)

        var windows = fixture.image
        windows.classification.family = .windows11
        let windowsResult = validator.assess(
            image: windows,
            libraryRoot: fixture.root,
            endpoint: endpoint,
            requireRecordedIntegrity: false
        )
        #expect(!windowsResult.isReady)
        #expect(windowsResult.message?.contains("Windows") == true)
        #expect(windowsResult.message?.contains("disabled") == true)

        var secureBoot = fixture.image
        secureBoot.classification.supportedFirmware.insert(.secureBootX64)
        let secureBootResult = validator.assess(
            image: secureBoot,
            libraryRoot: fixture.root,
            endpoint: endpoint,
            requireRecordedIntegrity: false
        )
        #expect(!secureBootResult.isReady)
        #expect(secureBootResult.message?.contains("Secure Boot") == true)
        #expect(secureBootResult.message?.contains("Action Required") == true)
    }

    @Test("empty and symbolic-link boot assets never match a recipe")
    func rejectsEmptyAndLinkedAssets() async throws {
        let root = try readinessTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let diskInfo = root.appendingPathComponent(".disk/info")
        let kernel = root.appendingPathComponent("casper/vmlinuz")
        let initrd = root.appendingPathComponent("casper/initrd")
        try FileManager.default.createDirectory(at: diskInfo.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: kernel.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("Ubuntu 24.04.2 LTS".utf8).write(to: diskInfo)
        try Data().write(to: kernel)
        try Data("initrd".utf8).write(to: initrd)

        let empty = try await BundledISOClassifier().classify(sourceFilename: "ubuntu.iso", mountedAt: root)
        #expect(empty.family == .unknown)
        #expect(empty.recipeID == nil)

        try FileManager.default.removeItem(at: kernel)
        let realKernel = root.appendingPathComponent("real-kernel")
        try Data("kernel".utf8).write(to: realKernel)
        try FileManager.default.createSymbolicLink(at: kernel, withDestinationURL: realKernel)
        let linked = try await BundledISOClassifier().classify(sourceFilename: "ubuntu.iso", mountedAt: root)
        #expect(linked.family == .unknown)
        #expect(linked.recipeID == nil)
    }

    @Test("mismatched layouts fail static readiness")
    func rejectsMismatchedLayout() throws {
        let fixture = try makeReadyFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        var image = fixture.image
        image.classification.requiredRelativePaths = ["images/pxeboot/vmlinuz", "images/pxeboot/initrd.img"]

        let result = BootReadinessValidator().assess(
            image: image,
            libraryRoot: fixture.root,
            endpoint: try HTTPServerEndpoint(address: IPv4Address("192.0.2.1"), port: 8080),
            requireRecordedIntegrity: false
        )
        #expect(!result.isReady)
    }

    @Test("stale extracted assets are suppressed from generated menus")
    func suppressesStaleAssets() async throws {
        let fixture = try makeReadyFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let kernel = fixture.root.appendingPathComponent("Assets/\(fixture.image.id.uuidString)/casper/vmlinuz")
        try Data("changed-kernel".utf8).write(to: kernel)

        let publication = try await BootScriptPublisher(libraryRoot: fixture.root).publish(
            catalog: ImageCatalog(images: [fixture.image]),
            serverAddress: "192.0.2.1",
            httpPort: 8080
        )
        let imageScript = publication.generationURL
            .appendingPathComponent("Images/\(fixture.image.id.uuidString).ipxe")
        #expect(!FileManager.default.fileExists(atPath: imageScript.path))
        let menu = try String(
            contentsOf: publication.generationURL.appendingPathComponent("menu.ipxe"),
            encoding: .utf8
        )
        #expect(!menu.contains(fixture.image.id.uuidString.lowercased()))
    }

    @Test("legacy optimistic Ready records are demoted on catalog load")
    func demotesUnverifiedLegacyReadyRecord() async throws {
        let fixture = try makeReadyFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        var legacy = fixture.image
        let store = CatalogStore(catalogURL: fixture.root.appendingPathComponent("catalog.sqlite3"))
        let canonical = PXECore.CanonicalImage(
            id: legacy.id,
            contentSHA256: legacy.sha256,
            byteCount: legacy.byteCount,
            displayName: legacy.classification.displayName,
            classification: PXECore.OperatingSystemDescriptor(family: .ubuntu, name: "Test", release: "1", architecture: .x86_64),
            state: PXECore.BootImageStatus(rawValue: legacy.state.rawValue) ?? .importing,
            statusMessage: nil,
            importedAt: legacy.importedAt,
            updatedAt: legacy.importedAt,
            locations: []
        )
        try await store.saveCanonicalImage(canonical)
        let location = PXECore.ImageLocation(
            id: UUID(), canonicalImageID: legacy.id, ownership: .managed, relativePath: "Images/\(legacy.storedFilename)",
            bookmarkData: nil, bookmarkSHA256: nil, volumeIdentifierHint: nil, isAvailable: true, verifiedAt: legacy.importedAt, createdAt: legacy.importedAt
        )
        try await store.addLocation(location)

        let library = try ManagedLibrary(root: fixture.root, mounter: nil)
        let loaded = try #require(try await library.catalogSnapshot().images.first)
        #expect(loaded.state == .actionRequired)
        #expect(loaded.statusMessage?.contains("integrity evidence") == true)
    }

    @Test("a source that grows after admission cannot exceed reserved copy work")
    func rejectsGrowingSource() async throws {
        let root = try readinessTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("growing.iso")
        try Data(repeating: 0xA5, count: 8 * 1_024 * 1_024).write(to: source)
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let grower = SourceGrower(url: source)
        let library = try ManagedLibrary(root: root.appendingPathComponent("Library"), mounter: nil)

        await #expect(throws: ServiceError.self) {
            try await library.importLibraryImage(
                fromReadOnlyFileHandle: input,
                originalFilename: "growing.iso",
                options: ImportOptions(minimumFreeSpaceReserve: 0),
                progress: { progress in
                    if progress.phase == .copying, progress.bytesCopied > 0 {
                        try? await grower.appendOnce()
                    }
                }
            )
        }
        let managedImages = root.appendingPathComponent("Library/Images")
        #expect((try FileManager.default.contentsOfDirectory(atPath: managedImages.path)).isEmpty)
    }
}

private func makeReadyFixture() throws -> (root: URL, image: ManagedBootImage) {
    let root = try readinessTemporaryDirectory()
    let imageID = UUID()
    let isoData = Data("iso".utf8)
    let kernelData = Data("kernel".utf8)
    let initrdData = Data("initrd".utf8)
    let iso = root.appendingPathComponent("Images/\(imageID.uuidString).iso")
    let kernel = root.appendingPathComponent("Assets/\(imageID.uuidString)/casper/vmlinuz")
    let initrd = root.appendingPathComponent("Assets/\(imageID.uuidString)/casper/initrd")
    try FileManager.default.createDirectory(at: iso.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: kernel.deletingLastPathComponent(), withIntermediateDirectories: true)
    try isoData.write(to: iso)
    try kernelData.write(to: kernel)
    try initrdData.write(to: initrd)
    let image = ManagedBootImage(
        id: imageID,
        originalFilename: "ubuntu-24.04.2.iso",
        storedFilename: "\(imageID.uuidString).iso",
        byteCount: Int64(isoData.count),
        sha256: readinessSHA256(isoData),
        importedAt: Date(),
        classification: ISOClassification(
            family: .ubuntu,
            displayName: "Ubuntu",
            version: "24.04.2",
            architecture: .x86_64,
            supportedFirmware: [.bios, .uefiX64],
            requiredRelativePaths: ["casper/vmlinuz", "casper/initrd"],
            recipeID: "org.pxestudio.ubuntu.lts",
            kernelArguments: ["ip=dhcp", "boot=casper"]
        ),
        state: .ready,
        sourceIntegrityState: .verified,
        sourceIntegrity: SourceIntegrityRecord(byteCount: Int64(isoData.count), sha256: readinessSHA256(isoData)),
        extractedAssetIntegrityState: .verified,
        extractedAssetIntegrity: [
            ExtractedAssetIntegrityRecord(
                relativePath: "casper/vmlinuz",
                byteCount: Int64(kernelData.count),
                sha256: readinessSHA256(kernelData)
            ),
            ExtractedAssetIntegrityRecord(
                relativePath: "casper/initrd",
                byteCount: Int64(initrdData.count),
                sha256: readinessSHA256(initrdData)
            ),
        ]
    )
    return (root, image)
}

private func readinessSHA256(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

private func readinessTemporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("PXEReadinessTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private actor SourceGrower {
    let url: URL
    var didAppend = false

    init(url: URL) { self.url = url }

    func appendOnce() throws {
        guard !didAppend else { return }
        didAppend = true
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data([0xFF]))
        try handle.synchronize()
    }
}
