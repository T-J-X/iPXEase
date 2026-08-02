import CryptoKit
import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Read-only ISO descriptor verification")
struct ReadOnlyISODescriptorVerifierTests {
    private static let chunkByteCount = 4 * 1_024 * 1_024

    @Test("verification requires a read-only regular descriptor")
    func rejectsInvalidWritableAndDirectoryDescriptors() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let fileURL = root.appendingPathComponent("writable.iso")
        try Data("writable".utf8).write(to: fileURL)

        await #expect(throws: ServiceError.importFailed(
            "The test ISO must be supplied through a read-only file handle."
        )) {
            _ = try await ReadOnlyISODescriptorVerifier.verify(
                descriptor: -1,
                label: "test ISO"
            )
        }

        let writableDescriptor = open(fileURL.path, O_RDWR | O_CLOEXEC)
        #expect(writableDescriptor >= 0)
        defer { if writableDescriptor >= 0 { close(writableDescriptor) } }
        await #expect(throws: ServiceError.importFailed(
            "The test ISO must be supplied through a read-only file handle."
        )) {
            _ = try await ReadOnlyISODescriptorVerifier.verify(
                descriptor: writableDescriptor,
                label: "test ISO"
            )
        }

        let directoryDescriptor = open(root.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        #expect(directoryDescriptor >= 0)
        defer { if directoryDescriptor >= 0 { close(directoryDescriptor) } }
        await #expect(throws: ServiceError.importFailed(
            "The test ISO is not a regular file."
        )) {
            _ = try await ReadOnlyISODescriptorVerifier.verify(
                descriptor: directoryDescriptor,
                label: "test ISO"
            )
        }
    }

    @Test("hashing starts at zero without changing the descriptor offset")
    func hashesFromZeroAndRestoresOffset() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let fileURL = root.appendingPathComponent("offset.iso")
        let bytes = Data(repeating: 0x5A, count: Self.chunkByteCount + 257)
        try bytes.write(to: fileURL)
        let descriptor = open(fileURL.path, O_RDONLY | O_CLOEXEC)
        #expect(descriptor >= 0)
        defer { if descriptor >= 0 { close(descriptor) } }
        #expect(lseek(descriptor, 321, SEEK_SET) == 321)

        let verification = try await ReadOnlyISODescriptorVerifier.verify(
            descriptor: descriptor,
            expectedByteCount: Int64(bytes.count),
            expectedSHA256: sha256(bytes),
            label: "test ISO"
        )

        #expect(verification.byteCount == Int64(bytes.count))
        #expect(verification.sha256 == sha256(bytes))
        #expect(verification.seal.byteCount == Int64(bytes.count))
        #expect(lseek(descriptor, 0, SEEK_CUR) == 321)
    }

    @Test("hashing is independent of concurrent seeks through a duplicate descriptor")
    func concurrentSharedOffsetSeeksCannotChangeDigest() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let fileURL = root.appendingPathComponent("shared-offset.iso")
        let bytes = Data((0..<(Self.chunkByteCount * 2 + 513)).map {
            UInt8(truncatingIfNeeded: $0 &* 37)
        })
        try bytes.write(to: fileURL)
        let descriptor = open(fileURL.path, O_RDONLY | O_CLOEXEC)
        #expect(descriptor >= 0)
        defer { if descriptor >= 0 { close(descriptor) } }
        let duplicateDescriptor = fcntl(descriptor, F_DUPFD_CLOEXEC, 0)
        #expect(duplicateDescriptor >= 0)
        defer { if duplicateDescriptor >= 0 { close(duplicateDescriptor) } }
        #expect(lseek(duplicateDescriptor, 211, SEEK_SET) == 211)

        let verification = try await ReadOnlyISODescriptorVerifier.verify(
            descriptor: descriptor,
            expectedByteCount: Int64(bytes.count),
            expectedSHA256: sha256(bytes),
            label: "test ISO",
            chunkObserver: { consumed in
                let sentinel = off_t(211 + consumed % 997)
                _ = lseek(duplicateDescriptor, sentinel, SEEK_SET)
            }
        )

        let expectedOffset = off_t(211 + Int64(bytes.count) % 997)
        #expect(verification.sha256 == sha256(bytes))
        #expect(lseek(descriptor, 0, SEEK_CUR) == expectedOffset)
    }

    @Test("cancellation is checked at the chunk boundary and restores offset")
    func cancellationRestoresOffset() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let fileURL = root.appendingPathComponent("cancel.iso")
        try Data(repeating: 0x43, count: Self.chunkByteCount * 2).write(to: fileURL)
        let descriptor = open(fileURL.path, O_RDONLY | O_CLOEXEC)
        #expect(descriptor >= 0)
        defer { if descriptor >= 0 { close(descriptor) } }
        #expect(lseek(descriptor, 73, SEEK_SET) == 73)

        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await ReadOnlyISODescriptorVerifier.verify(
                descriptor: descriptor,
                label: "test ISO"
            )
        }
        await #expect(throws: CancellationError.self) {
            _ = try await task.value
        }
        #expect(lseek(descriptor, 0, SEEK_CUR) == 73)
    }

    @Test("a file truncated after the first chunk is rejected as shorter")
    func detectsShortFileAndRestoresOffset() async throws {
        let fixture = try mutationFixture(named: "short.iso")
        defer { fixture.closeAndRemove() }
        #expect(lseek(fixture.readDescriptor, 19, SEEK_SET) == 19)

        await #expect(throws: ServiceError.importFailed(
            "The test ISO became shorter while it was being verified."
        )) {
            _ = try await ReadOnlyISODescriptorVerifier.verify(
                descriptor: fixture.readDescriptor,
                label: "test ISO",
                chunkObserver: { consumed in
                    if consumed == Int64(Self.chunkByteCount) {
                        _ = ftruncate(fixture.mutationDescriptor, off_t(Self.chunkByteCount))
                    }
                }
            )
        }
        var metadata = stat()
        #expect(fstat(fixture.mutationDescriptor, &metadata) == 0)
        #expect(metadata.st_size == Self.chunkByteCount)
        #expect(lseek(fixture.readDescriptor, 0, SEEK_CUR) == 19)
    }

    @Test("a file extended after the first chunk is rejected as grown")
    func detectsGrownFileAndRestoresOffset() async throws {
        let fixture = try mutationFixture(named: "grown.iso")
        defer { fixture.closeAndRemove() }
        #expect(lseek(fixture.readDescriptor, 29, SEEK_SET) == 29)

        await #expect(throws: ServiceError.importFailed(
            "The test ISO grew while it was being verified."
        )) {
            _ = try await ReadOnlyISODescriptorVerifier.verify(
                descriptor: fixture.readDescriptor,
                label: "test ISO",
                chunkObserver: { consumed in
                    if consumed == Int64(Self.chunkByteCount) {
                        _ = ftruncate(
                            fixture.mutationDescriptor,
                            off_t(Self.chunkByteCount * 2 + 1)
                        )
                    }
                }
            )
        }
        var metadata = stat()
        #expect(fstat(fixture.mutationDescriptor, &metadata) == 0)
        #expect(metadata.st_size == Self.chunkByteCount * 2 + 1)
        #expect(lseek(fixture.readDescriptor, 0, SEEK_CUR) == 29)
    }

    @Test("metadata changes during hashing are rejected")
    func detectsMetadataChangeAndRestoresOffset() async throws {
        let fixture = try mutationFixture(named: "metadata.iso")
        defer { fixture.closeAndRemove() }
        var initialMetadata = stat()
        #expect(fstat(fixture.mutationDescriptor, &initialMetadata) == 0)
        let changedMode = initialMetadata.st_mode ^ mode_t(S_IXUSR)
        #expect(lseek(fixture.readDescriptor, 37, SEEK_SET) == 37)

        await #expect(throws: ServiceError.importFailed(
            "The test ISO changed while it was being verified."
        )) {
            _ = try await ReadOnlyISODescriptorVerifier.verify(
                descriptor: fixture.readDescriptor,
                label: "test ISO",
                chunkObserver: { consumed in
                    if consumed == Int64(Self.chunkByteCount) {
                        _ = fchmod(fixture.mutationDescriptor, changedMode)
                    }
                }
            )
        }
        var finalMetadata = stat()
        #expect(fstat(fixture.mutationDescriptor, &finalMetadata) == 0)
        #expect(finalMetadata.st_mode == changedMode)
        #expect(lseek(fixture.readDescriptor, 0, SEEK_CUR) == 37)
    }

    @Test("a security-scoped bookmark binds the exact descriptor")
    func bookmarkBindsExactDescriptor() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let bytes = Data("same bytes, different files".utf8)
        let selectedURL = root.appendingPathComponent("selected.iso")
        let decoyURL = root.appendingPathComponent("decoy.iso")
        try bytes.write(to: selectedURL)
        try bytes.write(to: decoyURL)
        let selectedDescriptor = open(selectedURL.path, O_RDONLY | O_CLOEXEC)
        #expect(selectedDescriptor >= 0)
        defer { if selectedDescriptor >= 0 { close(selectedDescriptor) } }

        let exact = try await ReadOnlyISODescriptorVerifier.verifySecurityScopedFileBookmark(
            descriptor: selectedDescriptor,
            bookmarkData: try bookmark(for: selectedURL),
            expectedByteCount: Int64(bytes.count),
            expectedSHA256: sha256(bytes),
            label: "referenced ISO",
            bookmarkLabel: "referenced ISO",
            staleRecoveryInstruction: "Choose the ISO again."
        )
        #expect(exact.sha256 == sha256(bytes))

        await #expect(throws: ServiceError.importFailed(
            "The referenced ISO bookmark does not identify the verified file descriptor."
        )) {
            _ = try await ReadOnlyISODescriptorVerifier.verifySecurityScopedFileBookmark(
                descriptor: selectedDescriptor,
                bookmarkData: try bookmark(for: decoyURL),
                label: "referenced ISO",
                bookmarkLabel: "referenced ISO",
                staleRecoveryInstruction: "Choose the ISO again."
            )
        }
        await #expect(throws: ServiceError.importFailed(
            "The referenced ISO bookmark could not be resolved safely."
        )) {
            _ = try await ReadOnlyISODescriptorVerifier.verifySecurityScopedFileBookmark(
                descriptor: selectedDescriptor,
                bookmarkData: Data("not-a-bookmark".utf8),
                label: "referenced ISO",
                bookmarkLabel: "referenced ISO",
                staleRecoveryInstruction: "Choose the ISO again."
            )
        }
    }

    @Test("source verification binds the full persisted observation fingerprint")
    func sourceVerificationBindsPersistedFingerprint() async throws {
        let fixture = try SourceObservationFixture.make()
        defer { fixture.closeAndRemove() }

        let verified = try await ReadOnlyISODescriptorVerifier.verifySourceObservation(
            descriptor: fixture.descriptor,
            source: fixture.source,
            observation: fixture.observation,
            fileBookmarkData: fixture.fileBookmark
        )
        #expect(verified.byteCount == fixture.observation.byteCount)

        var wrongByteCount = fixture.observation
        wrongByteCount.byteCount += 1
        await #expect(throws: ServiceError.importFailed(
            "The source ISO no longer matches its saved observation fingerprint."
        )) {
            _ = try await ReadOnlyISODescriptorVerifier.verifySourceObservation(
                descriptor: fixture.descriptor,
                source: fixture.source,
                observation: wrongByteCount,
                fileBookmarkData: fixture.fileBookmark
            )
        }

        var wrongDate = fixture.observation
        wrongDate.modificationDate = wrongDate.modificationDate.addingTimeInterval(-1)
        await #expect(throws: ServiceError.importFailed(
            "The source ISO no longer matches its saved observation fingerprint."
        )) {
            _ = try await ReadOnlyISODescriptorVerifier.verifySourceObservation(
                descriptor: fixture.descriptor,
                source: fixture.source,
                observation: wrongDate,
                fileBookmarkData: fixture.fileBookmark
            )
        }

        if fixture.observation.fileResourceIdentifier != nil {
            var wrongFileIdentifier = fixture.observation
            wrongFileIdentifier.fileResourceIdentifier = Data("wrong-file-id".utf8)
            await #expect(throws: ServiceError.importFailed(
                "The source ISO no longer matches its saved observation fingerprint."
            )) {
                _ = try await ReadOnlyISODescriptorVerifier.verifySourceObservation(
                    descriptor: fixture.descriptor,
                    source: fixture.source,
                    observation: wrongFileIdentifier,
                    fileBookmarkData: fixture.fileBookmark
                )
            }
        }

        if fixture.observation.volumeIdentifier != nil {
            var wrongVolumeIdentifier = fixture.observation
            wrongVolumeIdentifier.volumeIdentifier = Data("wrong-volume-id".utf8)
            await #expect(throws: ServiceError.importFailed(
                "The source ISO no longer matches its saved observation fingerprint."
            )) {
                _ = try await ReadOnlyISODescriptorVerifier.verifySourceObservation(
                    descriptor: fixture.descriptor,
                    source: fixture.source,
                    observation: wrongVolumeIdentifier,
                    fileBookmarkData: fixture.fileBookmark
                )
            }
        }
    }

    @Test("source traversal rejects symlink and ancestor escapes")
    func sourceTraversalRejectsEscapes() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let sourceRoot = root.appendingPathComponent("Source", isDirectory: true)
        let outsideRoot = root.appendingPathComponent("Outside", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outsideRoot, withIntermediateDirectories: true)
        let outsideURL = outsideRoot.appendingPathComponent("escape.iso")
        try Data("escaped ISO".utf8).write(to: outsideURL)
        try FileManager.default.createSymbolicLink(
            at: sourceRoot.appendingPathComponent("Linked"),
            withDestinationURL: outsideRoot
        )
        let source = try librarySource(for: sourceRoot)
        let observation = try discoveredObservation(
            sourceID: source.id,
            relativePath: "Linked/escape.iso",
            fileURL: outsideURL
        )
        let descriptor = open(outsideURL.path, O_RDONLY | O_CLOEXEC)
        #expect(descriptor >= 0)
        defer { if descriptor >= 0 { close(descriptor) } }

        await #expect(throws: ServiceError.importFailed(
            "The saved source observation crosses an unsafe directory component."
        )) {
            _ = try await ReadOnlyISODescriptorVerifier.verifySourceObservation(
                descriptor: descriptor,
                source: source,
                observation: observation,
                fileBookmarkData: try bookmark(for: outsideURL)
            )
        }

        var ancestor = observation
        ancestor.relativePath = "../Outside/escape.iso"
        await #expect(throws: ServiceError.importFailed(
            "The saved source observation is invalid and cannot be verified."
        )) {
            _ = try await ReadOnlyISODescriptorVerifier.verifySourceObservation(
                descriptor: descriptor,
                source: source,
                observation: ancestor,
                fileBookmarkData: try bookmark(for: outsideURL)
            )
        }
    }

    @Test("source verification rejects a different file bookmark and descriptor")
    func sourceVerificationRequiresExactThreeWayBinding() async throws {
        let fixture = try SourceObservationFixture.make()
        defer { fixture.closeAndRemove() }
        let decoyURL = fixture.root.appendingPathComponent("decoy.iso")
        try Data(contentsOf: fixture.fileURL).write(to: decoyURL)

        await #expect(throws: ServiceError.importFailed(
            "The source-relative ISO, selected bookmark, and verified descriptor do not identify the same file."
        )) {
            _ = try await ReadOnlyISODescriptorVerifier.verifySourceObservation(
                descriptor: fixture.descriptor,
                source: fixture.source,
                observation: fixture.observation,
                fileBookmarkData: try bookmark(for: decoyURL)
            )
        }

        let decoyDescriptor = open(decoyURL.path, O_RDONLY | O_CLOEXEC)
        #expect(decoyDescriptor >= 0)
        defer { if decoyDescriptor >= 0 { close(decoyDescriptor) } }
        await #expect(throws: ServiceError.importFailed(
            "The source-relative ISO, selected bookmark, and verified descriptor do not identify the same file."
        )) {
            _ = try await ReadOnlyISODescriptorVerifier.verifySourceObservation(
                descriptor: decoyDescriptor,
                source: fixture.source,
                observation: fixture.observation,
                fileBookmarkData: fixture.fileBookmark
            )
        }
    }

    @Test("ManagedLibrary verification and commit remain separate phases")
    func managedLibraryTwoPhaseBridge() async throws {
        let parentRoot = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: parentRoot) }
        let sourceRoot = parentRoot.appendingPathComponent("User ISOs", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceRoot, withIntermediateDirectories: true)
        let fileURL = sourceRoot.appendingPathComponent("observed.iso")
        let bytes = Data("unmatched observed ISO".utf8)
        try bytes.write(to: fileURL)
        let source = try librarySource(for: sourceRoot)
        let observed = try discoveredObservation(
            sourceID: source.id,
            relativePath: fileURL.lastPathComponent,
            fileURL: fileURL
        )
        let libraryRoot = parentRoot.appendingPathComponent("Library", isDirectory: true)
        let library = try ManagedLibrary(root: libraryRoot, mounter: nil)
        let store = CatalogStore(catalogURL: libraryRoot.appendingPathComponent("catalog.sqlite3"))
        try await store.upsertLibrarySource(source)
        let scanStarted = observed.discoveredAt.addingTimeInterval(-1)
        try await store.commitLibrarySourceScan(PXECore.LibrarySourceScanResult(
            sourceID: source.id,
            expectedSourceRevision: source.revision,
            startedAt: scanStarted,
            completedAt: observed.discoveredAt,
            outcome: .completed,
            availability: .available,
            images: [observed],
            visitedEntryCount: 1
        ))
        let persistedSource = try #require(try await store.listLibrarySources().first)
        let request = PXECore.LibrarySourceObservationReconciliationRequest(
            sourceID: source.id,
            observationID: observed.id,
            expectedSourceRevision: persistedSource.revision,
            bookmarkData: try bookmark(for: fileURL)
        )
        let descriptor = open(fileURL.path, O_RDONLY | O_CLOEXEC)
        #expect(descriptor >= 0)
        defer { if descriptor >= 0 { close(descriptor) } }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)

        let commandID = UUID()
        let preparation = try await library.prepareLibrarySourceObservationReconciliation(
            fromReadOnlyFileHandle: handle,
            request: request,
            commandID: commandID
        )
        let evidence: VerifiedLibrarySourceObservation
        guard case .verified(let verified) = preparation else {
            Issue.record("A new reconciliation unexpectedly returned a replay receipt")
            return
        }
        evidence = verified
        #expect(evidence.request == request)
        #expect(evidence.observationFingerprintSHA256 == observed.observationFingerprintSHA256)
        #expect(evidence.contentSHA256 == sha256(bytes))
        #expect(evidence.verifiedByteCount == Int64(bytes.count))

        let committed = try await library.commitLibrarySourceObservationReconciliation(
            evidence,
            revalidatingReadOnlyFileHandle: handle,
            commandID: commandID,
            deadline: Date().addingTimeInterval(30)
        )
        let result = committed.result
        #expect(result.commandID == commandID)
        #expect(result.disposition == .verifiedUnmatched)
        #expect(result.contentSHA256 == sha256(bytes))
        #expect(result.sourceRevision == request.expectedSourceRevision + 1)
        let persistedObservation = try #require(
            try await store.listDiscoveredLibraryImages(sourceID: source.id).first
        )
        #expect(persistedObservation.identity == result.identity)
    }

    private func mutationFixture(named filename: String) throws -> MutationFixture {
        let root = try makeTemporaryDirectory()
        let fileURL = root.appendingPathComponent(filename)
        try Data(repeating: 0x4D, count: Self.chunkByteCount * 2).write(to: fileURL)
        let readDescriptor = open(fileURL.path, O_RDONLY | O_CLOEXEC)
        let mutationDescriptor = open(fileURL.path, O_RDWR | O_CLOEXEC)
        guard readDescriptor >= 0, mutationDescriptor >= 0 else {
            if readDescriptor >= 0 { close(readDescriptor) }
            if mutationDescriptor >= 0 { close(mutationDescriptor) }
            try? FileManager.default.removeItem(at: root)
            throw CocoaError(.fileReadNoPermission)
        }
        return MutationFixture(
            root: root,
            readDescriptor: readDescriptor,
            mutationDescriptor: mutationDescriptor
        )
    }
}

private struct MutationFixture: Sendable {
    let root: URL
    let readDescriptor: Int32
    let mutationDescriptor: Int32

    func closeAndRemove() {
        close(readDescriptor)
        close(mutationDescriptor)
        try? FileManager.default.removeItem(at: root)
    }
}

private struct SourceObservationFixture: Sendable {
    let root: URL
    let fileURL: URL
    let source: PXECore.LibrarySource
    let observation: PXECore.DiscoveredLibraryImage
    let fileBookmark: Data
    let descriptor: Int32

    static func make() throws -> Self {
        let root = try makeTemporaryDirectory()
        let nested = root.appendingPathComponent("Nested", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let fileURL = nested.appendingPathComponent("observed.iso")
        try Data("observed ISO bytes".utf8).write(to: fileURL)
        let source = try librarySource(for: root)
        let observation = try discoveredObservation(
            sourceID: source.id,
            relativePath: "Nested/observed.iso",
            fileURL: fileURL
        )
        let descriptor = open(fileURL.path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else {
            try? FileManager.default.removeItem(at: root)
            throw CocoaError(.fileReadNoPermission)
        }
        return Self(
            root: root,
            fileURL: fileURL,
            source: source,
            observation: observation,
            fileBookmark: try bookmark(for: fileURL),
            descriptor: descriptor
        )
    }

    func closeAndRemove() {
        close(descriptor)
        try? FileManager.default.removeItem(at: root)
    }
}

private func makeTemporaryDirectory() throws -> URL {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("PXE-verifier-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

private func sha256(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

private func bookmark(for url: URL) throws -> Data {
    try url.bookmarkData(
        options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
        includingResourceValuesForKeys: nil,
        relativeTo: nil
    )
}

private func librarySource(for root: URL) throws -> PXECore.LibrarySource {
    let bookmarkData = try bookmark(for: root)
    return PXECore.LibrarySource(
        name: "Observed ISOs",
        bookmarkData: bookmarkData,
        folderDisplayHint: root.lastPathComponent,
        isRecursive: true,
        availability: .available
    )
}

private func discoveredObservation(
    sourceID: UUID,
    relativePath: String,
    fileURL: URL
) throws -> PXECore.DiscoveredLibraryImage {
    let values = try fileURL.resourceValues(forKeys: [
        .fileSizeKey,
        .contentModificationDateKey,
        .fileResourceIdentifierKey,
        .volumeIdentifierKey,
    ])
    let byteCount = Int64(try #require(values.fileSize))
    let modificationDate = try #require(values.contentModificationDate)
    return PXECore.DiscoveredLibraryImage(
        id: UUID(),
        sourceID: sourceID,
        relativePath: relativePath,
        filename: fileURL.lastPathComponent,
        byteCount: byteCount,
        modificationDate: modificationDate,
        fileResourceIdentifier: archiveIdentifier(values.fileResourceIdentifier),
        volumeIdentifier: archiveIdentifier(values.volumeIdentifier),
        discoveredAt: Date()
    )
}

private func archiveIdentifier(
    _ identifier: (any NSCopying & NSSecureCoding & NSObjectProtocol)?
) -> Data? {
    guard let identifier else { return nil }
    return try? NSKeyedArchiver.archivedData(
        withRootObject: identifier,
        requiringSecureCoding: true
    )
}
