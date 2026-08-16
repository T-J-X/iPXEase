import CryptoKit
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Boot readiness truth")
struct ReadinessTests {
    @Test("provider display hints cannot contradict mounted Windows family")
    func providerDisplayHintPreservesWindowsIdentity() {
        var windows11 = ISOClassification(
            family: .windows11,
            displayName: "Windows 11",
            version: "26100"
        )
        windows11.applyImportDisplayName("Windows 10 consumer editions")
        #expect(windows11.displayName == "Windows 11")

        windows11.applyImportDisplayName("Windows 11 IoT Enterprise LTSC 2024")
        #expect(windows11.displayName == "Windows 11 IoT Enterprise LTSC 2024")

        var windows10 = ISOClassification(
            family: .windows10,
            displayName: "Windows 10",
            version: "19045"
        )
        windows10.applyImportDisplayName("Windows 11")
        #expect(windows10.displayName == "Windows 10")
    }

    @Test("retained mounted Windows build repairs a stale legacy family and label")
    func normalizesLegacyWindowsIdentityFromBuildEvidence() {
        var windows11 = ISOClassification(
            family: .windows10,
            displayName: "Windows 10 IoT Enterprise LTSC 2024",
            version: "26100"
        )
        windows11.normalizeMountedWindowsIdentity()
        #expect(windows11.family == .windows11)
        #expect(windows11.displayName == "Windows 11 IoT Enterprise LTSC 2024")

        var windows10 = ISOClassification(
            family: .windows11,
            displayName: "Windows 11",
            windowsMedia: WindowsMediaMetadata(
                qualificationID: "fixture",
                build: 19_045,
                servicingBuild: 1,
                language: "en-US",
                bootIndex: 1,
                editions: ["Enterprise"]
            )
        )
        windows10.normalizeMountedWindowsIdentity()
        #expect(windows10.family == .windows10)
        #expect(windows10.displayName == "Windows 10")

        var unverified = ISOClassification(
            family: .windows10,
            displayName: "Windows 10",
            version: "unknown"
        )
        unverified.normalizeMountedWindowsIdentity()
        #expect(unverified.family == .windows10)
        #expect(unverified.displayName == "Windows 10")
    }

    @Test("catalog load applies evidence-bound Windows normalization to legacy rows")
    func catalogLoadNormalizesLegacyWindowsIdentity() async throws {
        let fixture = try makeReadyFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        var legacy = fixture.image
        legacy.classification.family = .windows10
        legacy.classification.displayName = "Windows 10 IoT Enterprise LTSC 2024"
        legacy.classification.version = "26100"

        let store = CatalogStore(catalogURL: fixture.root.appendingPathComponent("catalog.sqlite3"))
        try await store.save(ImageCatalog(revision: 1, images: [legacy]))
        let loaded = try await store.load()
        let image = try #require(loaded.images.first)
        #expect(image.classification.family == .windows11)
        #expect(image.classification.displayName == "Windows 11 IoT Enterprise LTSC 2024")
        #expect(image.state == .ready)
    }

    @Test("catalog load repairs missing partition metadata from the managed ISO header")
    func catalogLoadRepairsPartitionLayout() async throws {
        let fixture = try makeReadyFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }

        var header = Data(repeating: 0, count: 1_024)
        header[510] = 0x55
        header[511] = 0xAA
        header[446 + 4] = 0x83
        header[446 + 8] = 1
        header[446 + 12] = 32
        let isoURL = fixture.root.appendingPathComponent("Images/\(fixture.image.storedFilename!)")
        try header.write(to: isoURL)

        var legacy = fixture.image
        legacy.byteCount = Int64(header.count)
        let legacySHA256 = readinessSHA256(header)
        legacy.sha256 = legacySHA256
        legacy.sourceIntegrity = SourceIntegrityRecord(
            byteCount: Int64(header.count),
            sha256: legacySHA256
        )
        legacy.classification.partitionLayout = nil

        let store = CatalogStore(catalogURL: fixture.root.appendingPathComponent("catalog.sqlite3"))
        try await store.save(ImageCatalog(revision: 1, images: [legacy]))
        let library = try ManagedLibrary(root: fixture.root, mounter: nil)
        let snapshot = try await library.catalogSnapshot()
        let repaired = try #require(snapshot.images.first)

        #expect(repaired.classification.partitionLayout == .mbr)
        #expect(repaired.classification.supportedFirmware == legacy.classification.supportedFirmware)
    }

    @Test("filename-only classification stays unknown")
    func rejectsFilenameOnlyClassification() async throws {
        for filename in ["ubuntu-24.04.4.iso", "windows11.iso"] {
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

    @Test("derivative filename hints expose metadata without boot evidence")
    func detectsDerivativeFilenameHintsWithoutBootEvidence() async throws {
        let cases: [(filename: String, name: String, base: PXEServiceKit.OperatingSystemFamily)] = [
            ("cachyos-desktop-linux-260628.iso", "CachyOS", .archLinux),
            ("Nobara-43-Official.iso", "Nobara", .fedora),
            ("bazzite-nvidia-open-stable-live-amd64.iso", "Bazzite", .fedora),
            ("pop-os_22.04_amd64.iso", "Pop!_OS", .ubuntu)
        ]

        for item in cases {
            let classification = try await BundledISOClassifier().classify(
                sourceFilename: item.filename,
                mountedAt: nil
            )

            #expect(classification.family == .custom)
            #expect(classification.displayName == item.name)
            #expect(classification.detectedBaseFamily == item.base)
            #expect(classification.architecture == .unknown)
            #expect(classification.supportedFirmware.isEmpty)
            #expect(classification.requiredRelativePaths.isEmpty)
            #expect(classification.recipeID == nil)
            #expect(classification.recommendation?.contains("filename only") == true)
        }
    }

    @Test("mounted loader facts are reported separately from validated firmware")
    func observesMountedFirmwareLoadersWithoutReadinessClaims() async throws {
        let root = try readinessTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        for path in ["EFI/BOOT/BOOTX64.EFI", "isolinux/isolinux.bin"] {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data("loader".utf8).write(to: url)
        }

        let classification = try await BundledISOClassifier().classify(
            sourceFilename: "cachyos-desktop.iso",
            mountedAt: root
        )

        #expect(classification.observedFirmware == [.bios, .uefiX64])
        #expect(classification.supportedFirmware.isEmpty)
        #expect(classification.recipeID == nil)
    }

    @Test("catalog reconciliation repairs imported derivative hints without readiness")
    func reconcilesPersistedDerivativeFilenameHints() async throws {
        let fixture = try makeReadyFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        var legacy = fixture.image
        legacy.originalFilename = "cachyos-desktop-linux-260628.iso"
        legacy.classification = ISOClassification(
            family: .unknown,
            displayName: "Unverified ISO",
            recommendation: "Filename text is not boot-readiness evidence."
        )
        legacy.state = .unsupported
        legacy.statusMessage = "Metadata unavailable"

        try await CatalogStore(catalogURL: fixture.root.appendingPathComponent("catalog.sqlite3"))
            .save(ImageCatalog(revision: 1, images: [legacy]))
        let library = try ManagedLibrary(root: fixture.root, mounter: nil)
        let repaired = try #require(try await library.catalogSnapshot().images.first)

        #expect(repaired.classification.family == .custom)
        #expect(repaired.classification.displayName == "CachyOS")
        #expect(repaired.classification.detectedBaseFamily == .archLinux)
        #expect(repaired.state == .actionRequired)
        #expect(repaired.classification.recipeID == nil)
        #expect(repaired.classification.supportedFirmware.isEmpty)
        #expect(repaired.classification.requiredRelativePaths.isEmpty)
        #expect(repaired.statusMessage?.contains("filename only") == true)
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

    @Test("mounted Windows metadata decodes UTF-16 and preserves Windows 11 build identity")
    func decodesUTF16WindowsBuildMetadata() async throws {
        let root = try readinessTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        for (path, contents) in [
            ("sources/boot.wim", "wim"),
            ("boot/bcd", "bcd"),
        ] {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data(contents.utf8).write(to: url)
        }
        let metadataURL = root.appendingPathComponent("sources/idwbinfo.txt")
        let metadata = "BuildNumber = 26100\r\nProductName = Windows 11"
        let metadataBytes = try #require(metadata.data(using: .utf16LittleEndian))
        var encodedMetadata = Data([0xFF, 0xFE])
        encodedMetadata.append(metadataBytes)
        try encodedMetadata.write(to: metadataURL)

        let classification = try await BundledISOClassifier().classify(
            sourceFilename: "windows10-renamed.iso",
            mountedAt: root
        )

        #expect(classification.family == .windows11)
        #expect(classification.displayName == "Windows 11")
        #expect(classification.supportedFirmware.isEmpty)
        #expect(classification.recommendation?.contains("disabled") == true)
    }

    @Test("mounted Windows media uses an explicit Windows 11 filename hint when build metadata is absent")
    func usesBoundedWindows11FilenameHint() async throws {
        let root = try readinessTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        for (path, contents) in [
            ("sources/boot.wim", "wim"),
            ("boot/bcd", "bcd"),
            ("sources/idwbinfo.txt", "[BUILDINFO]\r\nBuildArch=amd64\r\nBuildType=fre\r\n")
        ] {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data(contents.utf8).write(to: url)
        }

        let classification = try await BundledISOClassifier().classify(
            sourceFilename: "en-us_windows_11_consumer_editions_25h2.iso",
            mountedAt: root
        )

        #expect(classification.family == .windows11)
        #expect(classification.displayName == "Windows 11")
        #expect(classification.recommendation?.contains("disabled") == true)
    }

    @Test("CachyOS detection uses its derivative recipe without inventing readiness")
    func detectsCachyOSAsCustomDerivative() async throws {
        let root = try readinessTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        for (path, contents) in [
            ("arch/boot/x86_64/vmlinuz-linux", "kernel"),
            ("arch/boot/x86_64/initramfs-linux.img", "initramfs"),
        ] {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data(contents.utf8).write(to: url)
        }

        let classification = try await BundledISOClassifier().classify(
            sourceFilename: "cachyos-desktop-linux.iso",
            mountedAt: root
        )

        #expect(classification.family == .custom)
        #expect(classification.displayName == "CachyOS")
        #expect(classification.recipeID == "org.pxestudio.cachyos")
        #expect(classification.detectedBaseFamily == .archLinux)
        #expect(classification.architecture == .x86_64)
        #expect(classification.supportedFirmware == [.bios, .uefiX64])
        #expect(classification.recommendation?.contains("detection-only") == true)
    }

    @Test("Unqualified Windows and Secure Boot claims cannot become Ready")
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
        #expect(windowsResult.message?.contains("Exact Windows media metadata") == true)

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
        try Data("Ubuntu 24.04.4 LTS".utf8).write(to: diskInfo)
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

    @Test("readiness validation honors an interruption before hashing")
    func honorsInterruptionCheck() throws {
        let fixture = try makeReadyFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }

        let result = BootReadinessValidator(interruptionCheck: {
            throw ReadinessInterruption.requested
        }).assess(
            image: fixture.image,
            libraryRoot: fixture.root,
            endpoint: try HTTPServerEndpoint(address: IPv4Address("192.0.2.1"), port: 8080),
            requireRecordedIntegrity: false
        )

        #expect(!result.isReady)
        #expect(result.message == "Boot readiness validation was interrupted.")
    }

    @Test("stale extracted assets fail fresh readiness")
    func suppressesStaleAssets() throws {
        let fixture = try makeReadyFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let kernel = fixture.root.appendingPathComponent("Assets/\(fixture.image.id.uuidString)/casper/vmlinuz")
        try Data("changed-kernel".utf8).write(to: kernel)

        let result = BootReadinessValidator().assess(
            image: fixture.image,
            libraryRoot: fixture.root,
            endpoint: try HTTPServerEndpoint(address: IPv4Address("192.0.2.1"), port: 8080),
            requireRecordedIntegrity: true
        )

        #expect(!result.isReady)
        #expect(result.message?.contains("stale") == true)
    }

    @Test("legacy optimistic Ready records are demoted on catalog load")
    func demotesUnverifiedLegacyReadyRecord() async throws {
        let fixture = try makeReadyFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        var legacy = fixture.image
        legacy.sourceIntegrityState = nil
        legacy.sourceIntegrity = nil
        legacy.extractedAssetIntegrityState = nil
        legacy.extractedAssetIntegrity = nil
        try await CatalogStore(catalogURL: fixture.root.appendingPathComponent("catalog.sqlite3"))
            .save(ImageCatalog(revision: 1, images: [legacy]))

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
            try await library.importISO(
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

private enum ReadinessInterruption: Error {
    case requested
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
        originalFilename: "ubuntu-24.04.4.iso",
        storedFilename: "\(imageID.uuidString).iso",
        byteCount: Int64(isoData.count),
        sha256: readinessSHA256(isoData),
        importedAt: Date(),
        classification: ISOClassification(
            family: .ubuntu,
            displayName: "Ubuntu",
            version: "24.04.4",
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
