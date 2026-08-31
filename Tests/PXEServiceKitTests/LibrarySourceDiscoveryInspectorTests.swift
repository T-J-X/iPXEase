import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Bounded library-source discovery inspection")
struct LibrarySourceDiscoveryInspectorTests {
    @Test("family classification ignores names and requires complete deterministic marker sets")
    func deterministicFamilyClassification() {
        let windows = Self.evidence(
            filename: "definitely-ubuntu.iso",
            windowsMedia: .init(
                sourcesBootWIM: true,
                bootBCD: true,
                bootSDI: true,
                bootManager: true
            )
        )
        #expect(BoundedLibrarySourceDiscoveryInspector.family(from: windows) == .windows)

        let linux = Self.evidence(
            filename: "Windows_11_Enterprise.iso",
            kernelCandidates: ["CASPER/VMLINUZ"],
            initrdCandidates: ["CASPER/INITRD"]
        )
        #expect(BoundedLibrarySourceDiscoveryInspector.family(from: linux) == .linux)

        let guessedOnly = Self.evidence(filename: "windows-server-ubuntu-linux.iso")
        #expect(BoundedLibrarySourceDiscoveryInspector.family(from: guessedOnly) == .unknown)

        let missingMarkerCases: [ISOEvidenceBundle.WindowsMediaEvidence] = [
            .init(sourcesBootWIM: false, bootBCD: true, bootSDI: true, bootManager: true),
            .init(sourcesBootWIM: true, bootBCD: false, bootSDI: true, bootManager: true),
            .init(sourcesBootWIM: true, bootBCD: true, bootSDI: false, bootManager: true),
            .init(sourcesBootWIM: true, bootBCD: true, bootSDI: true, bootManager: false),
        ]
        for facts in missingMarkerCases {
            #expect(BoundedLibrarySourceDiscoveryInspector.family(
                from: Self.evidence(filename: "Windows.iso", windowsMedia: facts)
            ) == .unknown)
        }

        var conflicting = windows
        conflicting.kernelCandidates = ["CASPER/VMLINUZ"]
        conflicting.initrdCandidates = ["CASPER/INITRD"]
        #expect(BoundedLibrarySourceDiscoveryInspector.family(from: conflicting) == .unknown)
    }

    @Test("validated ISO extents read the same exact bounded bytes for small and sparse huge files")
    func exactReadsDoNotScaleWithISOSize() async throws {
        let root = try Self.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = ISO9660FixtureBuilder.makeStandardsShapedISO()
        let smallURL = root.appendingPathComponent("small.iso")
        let hugeURL = root.appendingPathComponent("huge.iso")
        try fixture.image.write(to: smallURL)
        try fixture.image.write(to: hugeURL)
        let hugeWriter = try FileHandle(forWritingTo: hugeURL)
        try hugeWriter.truncate(atOffset: 8 * 1_024 * 1_024 * 1_024)
        try hugeWriter.close()

        let extractor = ISOEvidenceBundleDiscoveryExtractor()
        let small = try await Self.extract(smallURL, using: extractor)
        let huge = try await Self.extract(hugeURL, using: extractor)
        #expect(small.readByteCount == fixture.expectedReadByteCount)
        #expect(huge.readByteCount == fixture.expectedReadByteCount)
        #expect(small.readByteCount == huge.readByteCount)
        #expect(small.readByteCount <= ISOEvidenceBundleExtractor.maximumTotalReadBytes)
    }

    @Test("thirty slow-disk observations remain represented within the total budget")
    func thirtyItemBudgetKeepsEveryObservation() async throws {
        let root = try Self.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let sourceID = UUID()
        var observations: [DiscoveredLibraryImage] = []
        for index in 0..<31 {
            let url = root.appendingPathComponent(String(format: "%02d.iso", index))
            try Data([UInt8(index)]).write(to: url)
            observations.append(try Self.observation(at: url, sourceID: sourceID))
        }

        let extractor = FixedDiscoveryExtractor(
            maximumReadBytes: 64,
            readByteCount: 64,
            bundle: Self.evidence(
                filename: "ignored.iso",
                kernelCandidates: ["CASPER/VMLINUZ"],
                initrdCandidates: ["CASPER/INITRD"]
            )
        )
        let inspector = BoundedLibrarySourceDiscoveryInspector(
            extractor: extractor,
            totalReadByteLimit: 30 * extractor.maximumReadBytes
        )
        let rootDescriptor = open(
            root.path,
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        #expect(rootDescriptor >= 0)
        defer { if rootDescriptor >= 0 { Darwin.close(rootDescriptor) } }

        let results = try await inspector.inspect(
            observations,
            sourceRevision: 9,
            rootURL: root,
            rootDescriptor: rootDescriptor
        )
        #expect(results.count == 31)
        #expect(results.prefix(30).allSatisfy {
            $0.discoveryInspection.state == .inspected
                && $0.discoveryInspection.family == .linux
                && $0.discoveryInspection.sourceRevision == 9
        })
        #expect(results[30].availability == .available)
        #expect(results[30].discoveryInspection == .unavailable)
    }

    @Test("path replacement fails closed and cancellation propagates")
    func replacementAndCancellationFailClosed() async throws {
        let root = try Self.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let originalURL = root.appendingPathComponent("replace.iso")
        let replacementURL = root.appendingPathComponent("replacement.tmp")
        try Data([1]).write(to: originalURL)
        try Data([2]).write(to: replacementURL)
        let sourceID = UUID()
        let observation = try Self.observation(at: originalURL, sourceID: sourceID)
        let rootDescriptor = open(
            root.path,
            O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        )
        #expect(rootDescriptor >= 0)
        defer { if rootDescriptor >= 0 { Darwin.close(rootDescriptor) } }

        let replacing = BoundedLibrarySourceDiscoveryInspector(
            extractor: ReplacingDiscoveryExtractor(
                originalURL: originalURL,
                replacementURL: replacementURL,
                bundle: Self.evidence(
                    filename: "ignored.iso",
                    kernelCandidates: ["VMLINUZ"],
                    initrdCandidates: ["INITRD"]
                )
            ),
            totalReadByteLimit: 64
        )
        let replaced = try await replacing.inspect(
            [observation],
            sourceRevision: 2,
            rootURL: root,
            rootDescriptor: rootDescriptor
        )
        #expect(replaced[0].availability == .changed)
        #expect(replaced[0].discoveryInspection == .unavailable)

        let currentObservation = try Self.observation(at: originalURL, sourceID: sourceID)
        let cancelling = BoundedLibrarySourceDiscoveryInspector(
            extractor: SuspendingDiscoveryExtractor(),
            totalReadByteLimit: 64
        )
        let task = Task {
            try await cancelling.inspect(
                [currentObservation],
                sourceRevision: 3,
                rootURL: root,
                rootDescriptor: rootDescriptor
            )
        }
        task.cancel()
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }

    private static func evidence(
        filename: String,
        kernelCandidates: [String] = [],
        initrdCandidates: [String] = [],
        windowsMedia: ISOEvidenceBundle.WindowsMediaEvidence = .none
    ) -> ISOEvidenceBundle {
        ISOEvidenceBundle(
            filename: filename,
            volumeLabel: "WINDOWS UBUNTU LINUX",
            iso9660: true,
            elTorito: .init(bios: true, uefi: true),
            efiFiles: [],
            interestingFiles: [:],
            observedStrings: ["Windows", "Ubuntu", "Linux"],
            kernelCandidates: kernelCandidates,
            initrdCandidates: initrdCandidates,
            windowsMedia: windowsMedia
        )
    }

    private static func extract(
        _ url: URL,
        using extractor: ISOEvidenceBundleDiscoveryExtractor
    ) async throws -> LibrarySourceDiscoveryEvidenceExtraction {
        let descriptor = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else { throw CocoaError(.fileReadNoPermission) }
        defer { Darwin.close(descriptor) }
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0 else {
            throw CocoaError(.fileReadUnknown)
        }
        return try await extractor.extract(
            descriptor: descriptor,
            filename: url.lastPathComponent,
            byteCount: Int64(metadata.st_size)
        )
    }

    private static func observation(
        at url: URL,
        sourceID: UUID
    ) throws -> DiscoveredLibraryImage {
        let values = try url.resourceValues(forKeys: [
            .fileSizeKey,
            .contentModificationDateKey,
        ])
        return DiscoveredLibraryImage(
            id: UUID(),
            sourceID: sourceID,
            relativePath: url.lastPathComponent,
            filename: url.lastPathComponent,
            byteCount: Int64(try #require(values.fileSize)),
            modificationDate: try #require(values.contentModificationDate),
            discoveredAt: Date(timeIntervalSince1970: 2_400_000_000)
        )
    }

    private static func makeTemporaryDirectory() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "PXEDiscoveryInspectorTests-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }
}

private struct FixedDiscoveryExtractor: LibrarySourceDiscoveryEvidenceExtracting {
    let maximumReadBytes: Int
    let readByteCount: Int
    let bundle: ISOEvidenceBundle

    func extract(
        descriptor: Int32,
        filename: String,
        byteCount: Int64
    ) async throws -> LibrarySourceDiscoveryEvidenceExtraction {
        try Task.checkCancellation()
        return .init(bundle: bundle, readByteCount: readByteCount)
    }
}

private struct ReplacingDiscoveryExtractor: LibrarySourceDiscoveryEvidenceExtracting {
    let maximumReadBytes = 64
    let originalURL: URL
    let replacementURL: URL
    let bundle: ISOEvidenceBundle

    func extract(
        descriptor: Int32,
        filename: String,
        byteCount: Int64
    ) async throws -> LibrarySourceDiscoveryEvidenceExtraction {
        try FileManager.default.removeItem(at: originalURL)
        try FileManager.default.moveItem(at: replacementURL, to: originalURL)
        return .init(bundle: bundle, readByteCount: 1)
    }
}

private struct SuspendingDiscoveryExtractor: LibrarySourceDiscoveryEvidenceExtracting {
    let maximumReadBytes = 64

    func extract(
        descriptor: Int32,
        filename: String,
        byteCount: Int64
    ) async throws -> LibrarySourceDiscoveryEvidenceExtraction {
        try await Task.sleep(for: .seconds(60))
        throw CancellationError()
    }
}
