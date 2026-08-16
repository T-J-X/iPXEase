import CryptoKit
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Source-observation mounted-evidence classification", .serialized)
struct SourceObservationMountedClassificationTests {
    // MARK: - Stubs

    private final class MountedEvidenceClassifier: ISOClassifying, @unchecked Sendable {
        private let lock = NSLock()
        private var mountedCount = 0
        private var filenameOnlyCount = 0

        var mountedCalls: Int { lock.withLock { mountedCount } }
        var filenameOnlyCalls: Int { lock.withLock { filenameOnlyCount } }

        private func recordMounted() { lock.withLock { mountedCount += 1 } }
        private func recordFilenameOnly() { lock.withLock { filenameOnlyCount += 1 } }

        func classify(
            sourceFilename: String,
            mountedAt root: URL?
        ) async throws -> ISOClassification {
            guard root != nil else {
                recordFilenameOnly()
                return ISOClassification(family: .unknown, displayName: "")
            }
            recordMounted()
            return ISOClassification(
                family: .ubuntu,
                displayName: "Ubuntu Server 24.04",
                version: "24.04",
                architecture: .x86_64,
                supportedFirmware: [.uefiX64, .bios],
                observedFirmware: [.uefiX64],
                requiredRelativePaths: ["casper/vmlinuz", "casper/initrd"],
                recommendation: "Mounted volume evidence identified Ubuntu Server 24.04.",
                kernelArguments: nil
            )
        }
    }

    private struct StubSourceMounting: DiskImageMounting {
        let mountPoint: URL
        var failWith: (any Error)?

        func mountReadOnly(imageURL: URL) async throws -> MountedDiskImage {
            if let failWith { throw failWith }
            return MountedDiskImage(
                deviceIdentifier: "disk5",
                mountPoint: mountPoint,
                sourceImageURL: imageURL
            )
        }

        func unmount(_ image: MountedDiskImage) async throws {}
    }

    /// Simulates the built-in recipe pack recognizing a distribution by
    /// filename: filename-only classification returns a family verdict, which
    /// the metadata-fast admission records on the referenced card.
    private struct FilenameAwareClassifier: ISOClassifying {
        func classify(
            sourceFilename: String,
            mountedAt root: URL?
        ) async throws -> ISOClassification {
            ISOClassification(
                family: .custom,
                displayName: "CachyOS",
                version: "260628",
                architecture: .x86_64,
                supportedFirmware: [.uefiX64],
                observedFirmware: [.uefiX64],
                requiredRelativePaths: ["cachyos/vmlinuz"],
                recommendation: "Identified by filename; verification pending.",
                kernelArguments: nil
            )
        }
    }

    // MARK: - Fixture

    private struct Fixture {
        let parentRoot: URL
        let libraryRoot: URL
        let catalogURL: URL
        let observedISO: URL
        let source: LibrarySource
        let observation: DiscoveredLibraryImage
    }

    private static func makeFixture() async throws -> Fixture {
        let parentRoot = FileManager.default.temporaryDirectory.appendingPathComponent(
            "PXESourceObservationMountedTests-\(UUID().uuidString)",
            isDirectory: true
        )
        let libraryRoot = parentRoot.appendingPathComponent("Library", isDirectory: true)
        _ = try ManagedLibrary(root: libraryRoot, mounter: nil)

        let sourceRoot = parentRoot.appendingPathComponent("User ISOs", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceRoot, withIntermediateDirectories: true)
        let observedISO = sourceRoot.appendingPathComponent("ubuntu-24.04.4-desktop-amd64.iso")
        try Data((0..<32_897).map { UInt8(truncatingIfNeeded: $0 &* 13) }).write(to: observedISO)
        let source = LibrarySource(
            id: UUID(),
            name: "Mounted-evidence ISOs",
            bookmarkData: try sourceObservationRuntimeBookmark(for: sourceRoot),
            folderDisplayHint: sourceRoot.lastPathComponent,
            availability: .available
        )
        let observation = try sourceObservationRuntimeObservation(
            id: UUID(),
            sourceID: source.id,
            fileURL: observedISO
        )
        let catalogURL = libraryRoot.appendingPathComponent("catalog.sqlite3")
        let store = CatalogStore(catalogURL: catalogURL)
        try await store.upsertLibrarySource(source)
        let scanAt = Date()
        try await store.commitLibrarySourceScan(.init(
            sourceID: source.id,
            expectedSourceRevision: source.revision,
            startedAt: scanAt,
            completedAt: scanAt,
            outcome: .completed,
            availability: .available,
            images: [observation],
            visitedEntryCount: 1
        ))
        let persistedSource = try #require(
            try await store.listLibrarySources().first { $0.id == source.id }
        )
        let persistedObservation = try #require(
            try await store.listDiscoveredLibraryImages(sourceID: source.id)
                .first { $0.id == observation.id }
        )
        return Fixture(
            parentRoot: parentRoot,
            libraryRoot: libraryRoot,
            catalogURL: catalogURL,
            observedISO: observedISO,
            source: persistedSource,
            observation: persistedObservation
        )
    }

    private static func makeLibrary(
        fixture: Fixture,
        classifier: any ISOClassifying,
        mounter: any DiskImageMounting
    ) throws -> ManagedLibrary {
        try ManagedLibrary(root: fixture.libraryRoot, classifier: classifier, mounter: mounter)
    }

    private func makeReconciliationRequest(
        fixture: Fixture,
        intent: LibrarySourceObservationReconciliationIntent = .verifyOnly,
        admissionEvidence: LibrarySourceObservationAdmissionEvidence? = nil
    ) throws -> LibrarySourceObservationReconciliationRequest {
        var request = LibrarySourceObservationReconciliationRequest(
            sourceID: fixture.source.id,
            observationID: fixture.observation.id,
            expectedSourceRevision: fixture.source.revision,
            bookmarkData: try sourceObservationRuntimeBookmark(for: fixture.observedISO),
            intent: intent,
            admissionEvidence: admissionEvidence
        )
        request.sourceLease = try sourceObservationRuntimeLease(
            for: request,
            observationFingerprintSHA256: fixture.observation.observationFingerprintSHA256,
            contentSHA256: admissionEvidence?.contentSHA256,
            byteCount: fixture.observation.byteCount
        )
        return request
    }

    // MARK: - Tests

    @Test("full-path admission classifies with mounted volume evidence and reaches Ready")
    func fullPathAdmissionUsesMountedEvidence() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let classifier = MountedEvidenceClassifier()
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let library = try Self.makeLibrary(
            fixture: fixture,
            classifier: classifier,
            mounter: StubSourceMounting(mountPoint: mountPoint)
        )

        // Verify (full hash, mounted classification computed but not yet
        // persisted): the classifier must have seen a mounted root.
        let verifyRequest = try makeReconciliationRequest(fixture: fixture)
        let verifyPreparation = try await library.prepareLibrarySourceObservationReconciliation(
            fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            request: verifyRequest,
            commandID: UUID()
        )
        guard case .verified(let verified) = verifyPreparation else {
            Issue.record("The verification preparation was not verified")
            return
        }
        #expect(verified.classification.family == .ubuntu)
        #expect(classifier.mountedCalls == 1)
        #expect(classifier.filenameOnlyCalls == 0)
        let verifiedResult = try await library.commitLibrarySourceObservationReconciliation(
            verified,
            revalidatingReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            commandID: UUID(),
            deadline: Date().addingTimeInterval(30)
        )
        #expect(verifiedResult.result.disposition == .verifiedUnmatched)

        // Admit the verified bytes: the mounted-evidence classification
        // reaches the card, which is Ready with the family verdict.
        let verifiedIdentity = verifiedResult.result.identity
        let admissionRequest = try makeReconciliationRequest(
            fixture: fixture,
            intent: .addReference,
            admissionEvidence: .init(identity: verifiedIdentity)
        )
        var admissionRequestWithRevision = admissionRequest
        admissionRequestWithRevision.expectedSourceRevision = verifiedResult.result.sourceRevision
        admissionRequestWithRevision.sourceLease = try sourceObservationRuntimeLease(
            for: admissionRequestWithRevision,
            observationFingerprintSHA256: verifiedIdentity.observationFingerprintSHA256,
            contentSHA256: verifiedIdentity.contentSHA256,
            byteCount: verifiedIdentity.verifiedByteCount
        )
        let admissionPreparation = try await library.prepareLibrarySourceObservationReconciliation(
            fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            request: admissionRequestWithRevision,
            commandID: UUID()
        )
        guard case .verified(let admitted) = admissionPreparation else {
            Issue.record("The admission preparation was not verified")
            return
        }
        #expect(admitted.classification.family == .ubuntu)
        #expect(classifier.mountedCalls == 2)
        let admittedResult = try await library.commitLibrarySourceObservationReconciliation(
            admitted,
            revalidatingReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            commandID: UUID(),
            deadline: Date().addingTimeInterval(30)
        )
        #expect(admittedResult.result.disposition == .admittedReferenced)
        let imageID = try #require(admittedResult.result.canonicalImageID)
        let store = CatalogStore(catalogURL: fixture.catalogURL)
        let image = try #require(try await store.load().images.first { $0.id == imageID })
        #expect(image.classification.family == .ubuntu)
        // Schema 13: a referenced-only card stays actionRequired until
        // preparation creates the managed primary; the family verdict is
        // recorded and ready to prepare.
        #expect(image.state == .actionRequired)
        #expect(image.classification.supportedFirmware == [.uefiX64, .bios])

        // The source-inspection ledger is clean after both mounts.
        let sourceLedgerURL = fixture.libraryRoot
            .deletingLastPathComponent()
            .appendingPathComponent("State/source-iso-mount.json")
        #expect(!FileManager.default.fileExists(atPath: sourceLedgerURL.path))
    }

    @Test("a failed inspection mount falls back to filename-only classification")
    func failedInspectionFallsBackToFilenameOnly() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let classifier = MountedEvidenceClassifier()
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let library = try Self.makeLibrary(
            fixture: fixture,
            classifier: classifier,
            mounter: StubSourceMounting(
                mountPoint: mountPoint,
                failWith: ServiceError.importFailed("Synthetic inspection failure.")
            )
        )
        let verifyRequest = try makeReconciliationRequest(fixture: fixture)
        let preparation = try await library.prepareLibrarySourceObservationReconciliation(
            fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            request: verifyRequest,
            commandID: UUID()
        )
        guard case .verified(let verified) = preparation else {
            Issue.record("The verification preparation was not verified")
            return
        }
        // The mount failed, so the deterministic classifier saw no mounted
        // evidence; the admission still proceeds with the honest fallback.
        #expect(verified.classification.family == .unknown)
        #expect(classifier.mountedCalls == 0)
        #expect(classifier.filenameOnlyCalls == 1)
        let result = try await library.commitLibrarySourceObservationReconciliation(
            verified,
            revalidatingReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            commandID: UUID(),
            deadline: Date().addingTimeInterval(30)
        )
        #expect(result.result.disposition == .verifiedUnmatched)
    }

    @Test("a swapped source file fails verification closed before any inspection mount")
    func swappedSourceFileFailsClosedBeforeInspection() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let classifier = MountedEvidenceClassifier()
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let library = try Self.makeLibrary(
            fixture: fixture,
            classifier: classifier,
            mounter: StubSourceMounting(mountPoint: mountPoint)
        )
        let verifyRequest = try makeReconciliationRequest(fixture: fixture)
        let descriptor = try FileHandle(forReadingFrom: fixture.observedISO)
        defer { try? descriptor.close() }
        // Swap the path entry to a new inode: the verification's own
        // bookmark layer must reject the observation fail-closed before any
        // mount is attempted (the mount-time descriptor-seal cross-check is
        // the second layer behind it).
        let replacement = fixture.parentRoot.appendingPathComponent("replacement.iso")
        try Data(contentsOf: fixture.observedISO).write(to: replacement)
        try FileManager.default.replaceItemAt(
            fixture.observedISO,
            withItemAt: replacement
        )
        await #expect(throws: ServiceError.self) {
            _ = try await library.prepareLibrarySourceObservationReconciliation(
                fromReadOnlyFileHandle: descriptor,
                request: verifyRequest,
                commandID: UUID()
            )
        }
        #expect(classifier.mountedCalls == 0)
        #expect(classifier.filenameOnlyCalls == 0)
    }

    @Test("a family-known metadata-fast card survives the catalog save round-trip")
    func familyKnownFastCardSurvivesSaveRoundTrip() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let classifier = FilenameAwareClassifier()
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let library = try Self.makeLibrary(
            fixture: fixture,
            classifier: classifier,
            mounter: StubSourceMounting(mountPoint: mountPoint)
        )
        // Metadata-fast admission records the filename-known family verdict
        // (CachyOS -> custom) on the referenced card with a pending identity.
        var request = try makeReconciliationRequest(
            fixture: fixture,
            intent: .addReference,
            admissionEvidence: .init(
                observationFingerprintSHA256: fixture.observation.observationFingerprintSHA256,
                contentSHA256: nil,
                verifiedByteCount: fixture.observation.byteCount
            )
        )
        request.preferMetadataVerification = true
        let preparation = try await library.prepareLibrarySourceObservationReconciliation(
            fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            request: request,
            commandID: UUID()
        )
        guard case .verified(let verified) = preparation else {
            Issue.record("The metadata-fast preparation was not verified")
            return
        }
        let admitted = try await library.commitLibrarySourceObservationReconciliation(
            verified,
            revalidatingReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            commandID: UUID(),
            deadline: Date().addingTimeInterval(30)
        )
        #expect(admitted.result.disposition == .admittedReferenced)

        let store = CatalogStore(catalogURL: fixture.catalogURL)
        var catalog = try await store.load()
        let image = try #require(catalog.images.first { $0.id == admitted.result.canonicalImageID })
        #expect(image.classification.family == .custom)
        #expect(image.state == .actionRequired)

        // The whole-catalog save round-trip (reconcile/import paths) must
        // accept the identity-backed family verdict.
        catalog.revision += 1
        try await store.save(catalog)
        let reloaded = try await store.load()
        let reloadedImage = try #require(reloaded.images.first { $0.id == image.id })
        #expect(reloadedImage.classification.family == .custom)
        #expect(reloadedImage.classification.displayName == "CachyOS")
    }

    @Test("a stale observation downgrades orphaned referenced-card claims")
    func staleObservationDowngradesOrphanedClaims() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let classifier = FilenameAwareClassifier()
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let library = try Self.makeLibrary(
            fixture: fixture,
            classifier: classifier,
            mounter: StubSourceMounting(mountPoint: mountPoint)
        )
        var request = try makeReconciliationRequest(
            fixture: fixture,
            intent: .addReference,
            admissionEvidence: .init(
                observationFingerprintSHA256: fixture.observation.observationFingerprintSHA256,
                contentSHA256: nil,
                verifiedByteCount: fixture.observation.byteCount
            )
        )
        request.preferMetadataVerification = true
        let preparation = try await library.prepareLibrarySourceObservationReconciliation(
            fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            request: request,
            commandID: UUID()
        )
        guard case .verified(let verified) = preparation else {
            Issue.record("The metadata-fast preparation was not verified")
            return
        }
        let admitted = try await library.commitLibrarySourceObservationReconciliation(
            verified,
            revalidatingReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            commandID: UUID(),
            deadline: Date().addingTimeInterval(30)
        )
        let imageID = try #require(admitted.result.canonicalImageID)

        // The file changes on disk; the next scan stales the identity. The
        // referenced card must be downgraded so the schema-13 boot-claims
        // check still passes without an active identity binding.
        try Data((0..<24_001).map { UInt8(truncatingIfNeeded: $0 &* 11) }).write(
            to: fixture.observedISO
        )
        let changedObservation = try sourceObservationRuntimeObservation(
            id: fixture.observation.id,
            sourceID: fixture.source.id,
            // A fresh URL instance: URL caches resource values per instance.
            fileURL: URL(fileURLWithPath: fixture.observedISO.path)
        )
        let store = CatalogStore(catalogURL: fixture.catalogURL)
        let scanAt = Date()
        try await store.commitLibrarySourceScan(.init(
            sourceID: fixture.source.id,
            expectedSourceRevision: admitted.result.sourceRevision,
            startedAt: scanAt,
            completedAt: scanAt,
            outcome: .completed,
            availability: .available,
            images: [changedObservation],
            visitedEntryCount: 1
        ))

        let catalog = try await store.load()
        let image = try #require(catalog.images.first { $0.id == imageID })
        let listing = try await store.listDiscoveredLibraryImages(sourceID: fixture.source.id)
        #expect(image.classification.family == .unknown)
        #expect(image.classification.supportedFirmware.isEmpty)
        #expect(image.classification.requiredRelativePaths.isEmpty)
        #expect(image.state == .actionRequired)
        #expect(listing.first?.identity?.state == .stale)
    }
}

private func sourceObservationRuntimeBookmark(for url: URL) throws -> Data {
    try url.bookmarkData(
        options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
        includingResourceValuesForKeys: nil,
        relativeTo: nil
    )
}

private func sourceObservationRuntimeLease(
    for request: LibrarySourceObservationReconciliationRequest,
    observationFingerprintSHA256: String,
    contentSHA256: String?,
    byteCount: Int64
) throws -> LibrarySourceLease {
    let issuedAt = Date().addingTimeInterval(-1)
    return LibrarySourceLease(
        sessionID: UUID(),
        sourceID: request.sourceID,
        sourceRevision: request.expectedSourceRevision,
        observationID: request.observationID,
        generation: 1,
        bookmarkSHA256: request.bookmarkSHA256,
        observationFingerprintSHA256: observationFingerprintSHA256,
        contentSHA256: contentSHA256,
        verifiedByteCount: byteCount,
        issuedAt: issuedAt,
        expiresAt: issuedAt.addingTimeInterval(120)
    )
}

private func sourceObservationRuntimeObservation(
    id: UUID,
    sourceID: UUID,
    fileURL: URL
) throws -> DiscoveredLibraryImage {
    let values = try fileURL.resourceValues(forKeys: [
        .fileSizeKey,
        .contentModificationDateKey,
        .fileResourceIdentifierKey,
        .volumeIdentifierKey,
    ])
    return DiscoveredLibraryImage(
        id: id,
        sourceID: sourceID,
        relativePath: fileURL.lastPathComponent,
        filename: fileURL.lastPathComponent,
        byteCount: Int64(try #require(values.fileSize)),
        modificationDate: try #require(values.contentModificationDate),
        fileResourceIdentifier: sourceObservationRuntimeArchive(values.fileResourceIdentifier),
        volumeIdentifier: sourceObservationRuntimeArchive(values.volumeIdentifier),
        discoveredAt: Date()
    )
}

private func sourceObservationRuntimeArchive(
    _ identifier: (any NSCopying & NSSecureCoding & NSObjectProtocol)?
) -> Data? {
    guard let identifier else { return nil }
    return try? NSKeyedArchiver.archivedData(
        withRootObject: identifier,
        requiringSecureCoding: true
    )
}
