import CryptoKit
import Darwin
import Foundation
import Testing
@testable import PXEServiceKit

@Suite("Ordinary import copy-digest authority")
struct ImportCopyDigestTests {
    @Test("an uninspected import and durable replay retain the synchronized copy's exact bytes and digest")
    func uninspectedImportAndReplayKeepExactDigest() async throws {
        let fixture = try Fixture(byteCount: 4 * 1_024 * 1_024 + 17)
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let operationID = UUID()
        let library = try fixture.makeLibrary()
        let imported = try await library.importISO(
            from: fixture.source, options: Self.options, operationID: operationID
        )
        let storedFilename = try #require(imported.storedFilename)
        let destination = fixture.imagesDirectory.appendingPathComponent(storedFilename)
        let record = try #require(await library.operationRecord(operationID))
        let target = try #require(record.targets.first(where: { $0.role == .managedISO }))

        #expect(imported.state == .unsupported)
        #expect(imported.sha256 == fixture.digest)
        #expect(imported.byteCount == Int64(fixture.bytes.count))
        #expect(target.identity.sha256 == fixture.digest)
        #expect(target.identity.byteCount == Int64(fixture.bytes.count))
        #expect(record.stage == .complete)
        #expect(try Data(contentsOf: destination) == fixture.bytes)
        try target.verifyCurrentTarget(at: destination)
        #expect(try Data(contentsOf: fixture.source) == fixture.bytes)

        let reopened = try fixture.makeLibrary()
        let replayed = try await reopened.importISO(
            from: fixture.source, options: Self.options, operationID: operationID
        )
        #expect(replayed.id == imported.id)
        #expect(replayed.sha256 == fixture.digest)
        #expect(replayed.byteCount == Int64(fixture.bytes.count))
        #expect(replayed.state == .unsupported)
        #expect(try await reopened.catalogSnapshot().images.map(\.id) == [imported.id])
        #expect(await reopened.operationRecord(operationID)?.targets == record.targets)
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.imagesDirectory.path) == [storedFilename])
    }

    @Test("same-size post-copy tampering is rejected and cleanup preserves the changed target across restart", arguments: SameSizeMutation.allCases)
    func changedCopyCannotBeCommittedOrDeleted(_ mutation: SameSizeMutation) async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let operationID = UUID()
        let imagesDirectory = fixture.imagesDirectory
        let replacementBytes = Data(repeating: 0x42, count: fixture.bytes.count)
        let library = try fixture.makeLibrary { point in
            guard point == .importCopySynchronized else { return }
            let temporary = try Self.temporaryCopy(in: imagesDirectory)
            switch mutation {
            case .inPlace:
                try Self.overwrite(temporary, with: replacementBytes)
            case .atomicReplacement:
                try Self.atomicallyReplace(temporary, with: replacementBytes)
            }
        }

        await #expect(throws: LibraryOperationJournalError.self) {
            try await library.importISO(from: fixture.source, options: Self.options, operationID: operationID)
        }
        let record = try #require(await library.operationRecord(operationID))
        let target = try #require(record.targets.first(where: { $0.role == .managedISO }))
        let destination = URL(fileURLWithPath: target.stagedPath)
        #expect(record.stage == .cleanupPending)
        #expect(record.catalogRevision == nil)
        #expect(record.lastFailure?.isRetriable == true)
        let reachedPreparedStage = record.history.contains {
            $0.stage == .staged || $0.stage == .catalogCommitted
        }
        #expect(!reachedPreparedStage)
        #expect(target.identity.sha256 == fixture.digest)
        #expect(try await library.catalogSnapshot().images.isEmpty)
        #expect(try Data(contentsOf: destination) == replacementBytes)
        #expect(try Data(contentsOf: fixture.source) == fixture.bytes)

        let reopened = try fixture.makeLibrary()
        let pending = try await reopened.reconcileOperations()
        #expect(pending.map(\.id) == [operationID])
        #expect(await reopened.operationRecord(operationID)?.stage == .cleanupPending)
        #expect(try await reopened.catalogSnapshot().images.isEmpty)
        #expect(try Data(contentsOf: destination) == replacementBytes)
        #expect(try Data(contentsOf: fixture.source) == fixture.bytes)
    }

    @Test("a changed copy length cannot create a prepared target or catalog image", arguments: [-1, 1])
    func changedCopyLengthIsRejected(_ delta: Int) async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let operationID = UUID()
        let imagesDirectory = fixture.imagesDirectory
        let changedBytes = Data(repeating: 0x31, count: fixture.bytes.count + delta)
        let library = try fixture.makeLibrary { point in
            guard point == .importCopySynchronized else { return }
            try Self.overwrite(Self.temporaryCopy(in: imagesDirectory), with: changedBytes)
        }

        await #expect(throws: LibraryOperationJournalError.self) {
            try await library.importISO(from: fixture.source, options: Self.options, operationID: operationID)
        }
        let record = try #require(await library.operationRecord(operationID))
        #expect(record.stage == .failed)
        #expect(record.targets.isEmpty)
        #expect(record.catalogRevision == nil)
        #expect(try await library.catalogSnapshot().images.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: imagesDirectory.path).isEmpty)
        #expect(try Data(contentsOf: fixture.source) == fixture.bytes)
    }

    @Test("a symlink substituted after copying never acquires target or cleanup authority")
    func symlinkCopyCannotAuthorizeSourceDeletion() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let operationID = UUID()
        let imagesDirectory = fixture.imagesDirectory
        let source = fixture.source
        let library = try fixture.makeLibrary { point in
            guard point == .importCopySynchronized else { return }
            let temporary = try Self.temporaryCopy(in: imagesDirectory)
            try FileManager.default.removeItem(at: temporary)
            try FileManager.default.createSymbolicLink(at: temporary, withDestinationURL: source)
        }

        await #expect(throws: LibraryOperationJournalError.self) {
            try await library.importISO(from: source, options: Self.options, operationID: operationID)
        }
        let record = try #require(await library.operationRecord(operationID))
        #expect(record.stage == .cleanupPending)
        #expect(record.targets.isEmpty)
        #expect(record.catalogRevision == nil)
        #expect(try await library.catalogSnapshot().images.isEmpty)
        #expect(try Data(contentsOf: source) == fixture.bytes)
        let temporary = try Self.temporaryCopy(in: imagesDirectory)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: temporary.path) == source.path)
        let reopened = try fixture.makeLibrary()
        #expect(try await reopened.reconcileOperations().map(\.id) == [operationID])
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: temporary.path) == source.path)
        #expect(try Data(contentsOf: source) == fixture.bytes)
    }

    @Test("full post-rename verification rejects byte changes and same-byte inode replacement", arguments: SameSizeMutation.allCases)
    func fullPostRenameVerificationStillChecksBytesAndInode(_ mutation: SameSizeMutation) throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let original = fixture.root.appendingPathComponent("temporary.iso")
        let staged = fixture.root.appendingPathComponent("staged.iso")
        try fixture.bytes.write(to: original)
        let target = try LibraryOperationTarget.capturePrehashedRegularFile(
            role: .managedISO, originalURL: original, stagedURL: staged,
            byteCount: Int64(fixture.bytes.count), sha256: fixture.digest
        )
        try FileManager.default.moveItem(at: original, to: staged)
        try target.verifyCurrentTarget(at: staged)
        switch mutation {
        case .inPlace:
            try Self.overwrite(staged, with: Data(repeating: 0x42, count: fixture.bytes.count))
        case .atomicReplacement:
            // Same bytes make the inode check consequential independently of SHA-256.
            try Self.atomicallyReplace(staged, with: fixture.bytes)
        }

        #expect(throws: LibraryOperationJournalError.self) {
            try target.verifyCurrentTarget(at: staged)
        }
        #expect(try Data(contentsOf: fixture.source) == fixture.bytes)
    }

    @Test("failures after full verification recover only the exact owned copy", arguments: CleanupInterruption.allCases)
    func postVerificationFailurePreservesDurableCleanup(_ interruption: CleanupInterruption) async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let operationID = UUID()
        let library = try fixture.makeLibrary { point in
            if point == .importISOMoved { throw FixtureError.injected }
            if interruption == .duringCleanup && point == .cleanupPendingPersisted {
                throw FixtureError.injected
            }
        }

        await #expect(throws: FixtureError.self) {
            try await library.importISO(from: fixture.source, options: Self.options, operationID: operationID)
        }
        let record = try #require(await library.operationRecord(operationID))
        let target = try #require(record.targets.first(where: { $0.role == .managedISO }))
        #expect(target.identity.sha256 == fixture.digest)
        #expect(record.catalogRevision == nil)
        #expect(try await library.catalogSnapshot().images.isEmpty)
        switch interruption {
        case .beforeCleanup:
            #expect(record.stage == .failed)
            #expect(!FileManager.default.fileExists(atPath: target.stagedPath))
        case .duringCleanup:
            #expect(record.stage == .cleanupPending)
            #expect(try Data(contentsOf: URL(fileURLWithPath: target.stagedPath)) == fixture.bytes)
        }

        let reopened = try fixture.makeLibrary()
        #expect(try await reopened.reconcileOperations().isEmpty)
        #expect(await reopened.operationRecord(operationID)?.stage == .failed)
        #expect(try await reopened.catalogSnapshot().images.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.imagesDirectory.path).isEmpty)
        #expect(try Data(contentsOf: fixture.source) == fixture.bytes)
    }

    private static let options = ImportOptions(inspectMountedContents: false, minimumFreeSpaceReserve: 0)

    enum SameSizeMutation: String, CaseIterable, Sendable {
        case inPlace
        case atomicReplacement
    }

    enum CleanupInterruption: String, CaseIterable, Sendable {
        case beforeCleanup
        case duringCleanup
    }

    private static func temporaryCopy(in imagesDirectory: URL) throws -> URL {
        let copies = try FileManager.default.contentsOfDirectory(at: imagesDirectory, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix(".import-") && $0.pathExtension == "tmp" }
        guard copies.count == 1, let copy = copies.first else { throw FixtureError.unexpectedCopies }
        return copy
    }

    private static func overwrite(_ url: URL, with bytes: Data) throws {
        let output = try FileHandle(forWritingTo: url)
        defer { try? output.close() }
        try output.seek(toOffset: 0)
        try output.write(contentsOf: bytes)
        try output.truncate(atOffset: UInt64(bytes.count))
        try output.synchronize()
    }

    private static func atomicallyReplace(_ url: URL, with bytes: Data) throws {
        let replacement = url.deletingLastPathComponent().appendingPathComponent("replacement-\(UUID().uuidString).tmp")
        try bytes.write(to: replacement)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: replacement.path)
        guard Darwin.rename(replacement.path, url.path) == 0 else { throw FixtureError.renameFailed }
    }

    private struct Fixture {
        let root: URL
        let source: URL
        let bytes: Data
        let digest: String
        let storage: DeterministicManagedLibraryStorage
        var imagesDirectory: URL { storage.root.appendingPathComponent("Images", isDirectory: true) }

        init(byteCount: Int = 4_096) throws {
            root = FileManager.default.temporaryDirectory
                .appendingPathComponent("PXEImportCopyDigest-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(
                at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
            source = root.appendingPathComponent("operator-source.iso")
            bytes = Data(repeating: 0x31, count: byteCount)
            digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            try bytes.write(to: source)
            storage = try DeterministicManagedLibraryStorage(root: root.appendingPathComponent("Library", isDirectory: true))
        }

        func makeLibrary(
            faultInjector: @escaping @Sendable (ManagedLibraryFaultPoint) throws -> Void = { _ in }
        ) throws -> ManagedLibrary {
            try ManagedLibrary(
                root: storage.root, mounter: nil, gemmaClassifier: nil, faultInjector: faultInjector,
                availableCapacity: DeterministicManagedLibraryStorage.availableCapacity,
                storageBudget: storage.budget
            )
        }
    }

    private enum FixtureError: Error {
        case injected
        case unexpectedCopies
        case renameFailed
    }
}
