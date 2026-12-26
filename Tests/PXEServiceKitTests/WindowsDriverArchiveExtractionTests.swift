import CryptoKit
import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Bounded driver archive extraction proposal")
struct WindowsDriverArchiveExtractionTests {
    @Test("Cancellation retains admission through the noncooperative adapter and exact physical completion")
    func cancellationRetainsWorker() async throws {
        let fixture = try ArchiveFixture(); defer { fixture.close() }
        let source = try await PreparedWindowsDriverArchive.prepare(.init(sourceURL: fixture.archive,
            expectedSHA256: WindowsServicingEncoding.sha256(fixture.archiveBytes), format: .zip))
        let worker = ArchiveGateWorker(fixture: fixture)
        let coordinator = try WindowsDriverArchiveCoordinator(worker: worker, publicKey: worker.publicKey,
            algorithm: .ed25519, approvedStacks: [fixture.context.stack], tools: fixture.context.extractionTools)
        let task = Task {
            try await coordinator.extract(source, deadline: Date().addingTimeInterval(10),
                validateAuthority: {}, didReserve: { _ in }, didAuthorizeTransfer: {})
        }
        guard await archiveWait({ await worker.didEnter }) else {
            task.cancel(); await worker.release(); _ = try? await task.value
            Issue.record("The bounded fake extraction adapter never began"); return
        }
        task.cancel()
        guard await archiveWait({ await worker.didReceiveCancellation }) else {
            await worker.release(); _ = try? await task.value
            Issue.record("Cancellation was not delivered to the owned adapter"); return
        }
        #expect(await coordinator.isOccupied)
        await #expect(throws: WindowsServicingError.busy) {
            try await coordinator.extract(source, deadline: Date().addingTimeInterval(10),
                validateAuthority: {}, didReserve: { _ in }, didAuthorizeTransfer: {})
        }
        await worker.release()
        await #expect(throws: (any Error).self) { try await task.value }
        #expect(!(await coordinator.isOccupied))
        #expect(await coordinator.verifiedCompletion?.completion.activeMountCount == 0)
        #expect(try Data(contentsOf: fixture.archive) == fixture.archiveBytes)
    }
    @Test("Source preparation retains exact read-only bytes and detects later modification")
    func sourceIdentity() async throws {
        let fixture = try ArchiveFixture(); defer { fixture.close() }
        let job = try await PreparedWindowsDriverArchive.prepare(.init(sourceURL: fixture.archive,
            expectedSHA256: WindowsServicingEncoding.sha256(fixture.archiveBytes), format: .zip))
        #expect(job.request.input.relativePath == "source.zip")
        #expect(job.request.maximumExpandedBytes == 4 * 1_024 * 1_024 * 1_024)
        #expect(fcntl(job.source.fileDescriptor, F_GETFL) & O_ACCMODE == O_RDONLY)
        try Data([0x50, 0x4b, 0x03, 0x04, 1, 2, 3, 4]).write(to: fixture.archive)
        await #expect(throws: (any Error).self) { try await job.reverify() }
    }
    @Test("No pathname, alternate stream, device name or normalization alias becomes an extracted member",
          arguments: ["../driver.inf", "folder/../driver.inf", "C:/driver.inf", "driver.inf:payload", "CON.inf",
                      "folder/driver.inf.", "folder/driver.inf ", "folder\\driver.inf", ".hidden/driver.inf"])
    func unsafePaths(path: String) throws {
        #expect(throws: (any Error).self) { try WindowsDriverArchiveEvidence.validatePath(path) }
    }
    @Test("Exact signed inventory remains review-only and preserves empty incidental files")
    func resultShape() throws {
        let fixture = try ArchiveFixture(); defer { fixture.close() }
        try WindowsDriverArchiveEvidence.validate(fixture.result, context: fixture.context, request: fixture.request)
        #expect(fixture.result.requiresReview)
        #expect(fixture.result.files.contains(where: { $0.byteCount == 0 }))
        let wrong = WindowsDriverArchiveExtractionResult(challenge: fixture.result.challenge,
            contextSHA256: fixture.result.contextSHA256, requestSHA256: fixture.result.requestSHA256,
            inputSHA256Before: String(repeating: "0", count: 64), inputSHA256After: fixture.result.inputSHA256After,
            extractionTools: fixture.result.extractionTools, files: fixture.result.files,
            inventory: fixture.result.inventory, requiresReview: true)
        #expect(throws: WindowsServicingError.invalidWorkerEvidence) {
            try WindowsDriverArchiveEvidence.validate(wrong, context: fixture.context, request: fixture.request)
        }
    }
    @Test("Durable source recovery has a real exact flat-package handoff without granting trust")
    func retainedSourceAndPackage() async throws {
        let fixture = try ArchiveFixture(); defer { fixture.close() }
        let store = try fixture.store()
        let record = try await store.persist(fixture.verified)
        let restored = try fixture.store()
        let saved = try #require(try restored.reviews().first)
        #expect(saved.review.receiptSHA256 == record.review.receiptSHA256)
        let inspection = try await restored.verify(saved)
        #expect(inspection.disposition == .inventoryReady)
        let package = try await restored.prepareFlatPackage(saved, infRelativePath: "driver.inf")
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: package.path)) ==
            ["driver.inf", "driver.cat", "driver.sys"])
        #expect(try Data(contentsOf: package.appendingPathComponent("driver.inf")) == fixture.contents["driver.inf"])
        try restored.discard(saved)
        #expect((try restored.reviews()).isEmpty)
        #expect(try Data(contentsOf: fixture.archive) == fixture.archiveBytes)
    }
    @Test("Restart resumes an exact owned source discard after receipt and member unlink")
    func discardRecovery() async throws {
        let fixture = try ArchiveFixture(); defer { fixture.close() }
        let store = try fixture.store()
        let record = try await store.persist(fixture.verified)
        let intent = store.root.appendingPathComponent(".deletion.json")
        try WindowsServicingEncoding.data(record).write(to: intent)
        guard chmod(intent.path, 0o400) == 0 else { throw WindowsServicingError.unsafeSource }
        let original = store.root.appendingPathComponent(record.review.id.uuidString, isDirectory: true)
        let tombstone = store.root.appendingPathComponent(".discard-" + record.review.id.uuidString, isDirectory: true)
        try FileManager.default.moveItem(at: original, to: tombstone)
        try FileManager.default.removeItem(at: tombstone.appendingPathComponent("receipt.json"))
        try FileManager.default.removeItem(at: tombstone.appendingPathComponent("files/driver.sys"))
        let restored = try fixture.store()
        #expect((try restored.reviews()).isEmpty)
        #expect((try FileManager.default.contentsOfDirectory(atPath: store.root.path)).isEmpty)
        #expect(try Data(contentsOf: fixture.archive) == fixture.archiveBytes)
    }
    @Test("Low capacity and cancelled copy preserve the archive and remove only owned partial output", arguments: [false, true])
    func partialCopy(cancel: Bool) async throws {
        let fixture = try ArchiveFixture(); defer { fixture.close() }
        let store = try fixture.store(capacity: cancel ? 100 * 1_024 * 1_024 * 1_024 : 0)
        let task = Task {
            if cancel { withUnsafeCurrentTask { $0?.cancel() } }
            return try await store.persist(fixture.verified)
        }
        await #expect(throws: (any Error).self) { try await task.value }
        #expect((try FileManager.default.contentsOfDirectory(atPath: store.root.path)).isEmpty)
        #expect(try Data(contentsOf: fixture.archive) == fixture.archiveBytes)
    }
    @Test("A changed retained member or extra cached package file cannot enter driver import")
    func retainedTamperRejects() async throws {
        let fixture = try ArchiveFixture(); defer { fixture.close() }
        let store = try fixture.store()
        let record = try await store.persist(fixture.verified)
        let package = try await store.prepareFlatPackage(record, infRelativePath: "driver.inf")
        let foreign = Data("not part of the reviewed closure".utf8)
        try foreign.write(to: package.appendingPathComponent("extra.sys"))
        await #expect(throws: WindowsServicingError.sourceChanged) {
            try await store.prepareFlatPackage(record, infRelativePath: "driver.inf")
        }
        let sys = store.root.appendingPathComponent(record.review.id.uuidString + "/files/driver.sys")
        guard chmod(sys.path, 0o600) == 0 else { throw WindowsServicingError.unsafeSource }
        try foreign.write(to: sys)
        await #expect(throws: (any Error).self) { try await store.verify(record) }
        #expect(try Data(contentsOf: fixture.archive) == fixture.archiveBytes)
    }
}

private func archiveWait(_ condition: @escaping @Sendable () async -> Bool) async -> Bool {
    let deadline = ContinuousClock.now.advanced(by: .seconds(2))
    while ContinuousClock.now < deadline {
        if await condition() { return true }
        do { try await Task.sleep(for: .milliseconds(10)) } catch { return false }
    }
    return await condition()
}

private actor ArchiveGateWorker: WindowsDriverArchiveWorkerAdapting {
    nonisolated let publicKey: Data
    private let key: Curve25519.Signing.PrivateKey
    private let fixture: ArchiveFixture
    private var gate: CheckedContinuation<Void, Never>?
    private var released = false
    private var returned = false
    private(set) var didEnter = false
    private(set) var didReceiveCancellation = false
    init(fixture: ArchiveFixture) {
        let key = Curve25519.Signing.PrivateKey(); self.key = key; publicKey = key.publicKey.rawRepresentation
        self.fixture = fixture
    }
    func authenticate(_ challenge: WindowsServicingWorkerChallenge) async throws -> WindowsServicingSignedEnvelope {
        try signed(WindowsDriverExtractionContext(challenge: challenge, stack: fixture.context.stack,
            extractionTools: fixture.context.extractionTools, expiresAt: Int64(Date().timeIntervalSince1970) + 3_600))
    }
    func extract(_ source: PreparedWindowsDriverArchive, context: WindowsDriverExtractionContext) async throws -> WindowsDriverArchiveExchange {
        didEnter = true
        if !released { await withCheckedContinuation { gate = $0 } }
        returned = true
        let result = WindowsDriverArchiveExtractionResult(challenge: source.challenge,
            contextSHA256: try WindowsServicingEncoding.digest(context), requestSHA256: source.requestSHA256,
            inputSHA256Before: source.request.input.sha256, inputSHA256After: source.request.input.sha256,
            extractionTools: context.extractionTools, files: fixture.result.files, inventory: fixture.result.inventory, requiresReview: true)
        let fd = fcntl(fixture.verified.exchange.directory.fileDescriptor, F_DUPFD_CLOEXEC, 0)
        guard fd >= 0 else { throw WindowsServicingError.unsafeSource }
        return .init(envelope: try signed(result), directory: FileHandle(fileDescriptor: fd, closeOnDealloc: true),
            directoryURL: fixture.verified.exchange.directoryURL)
    }
    func requestCancellation(_ challenge: WindowsServicingWorkerChallenge) async { didReceiveCancellation = true }
    func physicalCompletion(_ challenge: WindowsServicingWorkerChallenge) async throws -> WindowsServicingSignedEnvelope {
        guard returned else { throw WindowsServicingError.invalidWorkerEvidence }
        return try signed(WindowsServicingPhysicalCompletion(challenge: challenge, disposition: .cancelled,
            processExitCode: 1, activeMountCount: 0))
    }
    func release() { released = true; gate?.resume(); gate = nil }
    private func signed<T: Encodable>(_ value: T) throws -> WindowsServicingSignedEnvelope {
        let bytes = try WindowsServicingEncoding.data(value)
        return .init(payload: bytes, signature: try key.signature(for: bytes))
    }
}

private final class ArchiveFixture: @unchecked Sendable {
    let parent: URL
    let archive: URL
    // Native header/identity fixture only; this is not a valid extractable ZIP.
    let archiveBytes = Data([0x50, 0x4b, 0x03, 0x04] + Array(repeating: UInt8(0x21), count: 64))
    let contents: [String: Data]
    let request: WindowsDriverArchiveExtractionRequest
    let context: WindowsDriverExtractionContext
    let result: WindowsDriverArchiveExtractionResult
    let verified: VerifiedWindowsDriverArchiveResult
    private let directory: FileHandle
    init() throws {
        // Foundation can standardize physical /private/var temporary paths
        // back to the /var symlink. Keep the production no-follow checks and
        // use the established physical user-cache fixture root instead.
        let cache = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask,
                                                appropriateFor: nil, create: true)
        guard let physicalPath = realpath(cache.path, nil) else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        let physicalCache = URL(fileURLWithPath: String(cString: physicalPath), isDirectory: true)
        free(physicalPath)
        let parent = physicalCache.appendingPathComponent("IPXeaseSyntheticArchive-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        self.parent = parent; archive = parent.appendingPathComponent("source.zip")
        try archiveBytes.write(to: archive)
        let inf = Data("""
        [Version]
        Signature="$Windows NT$"
        Provider=Fixture
        Class=Net
        CatalogFile=driver.cat
        DriverVer=10/10/2026,1.0.0.0
        [Manufacturer]
        Fixture=Models,NTamd64
        [Models.NTamd64]
        Fixture=Install,PCI\\VEN_1234&DEV_ABCD
        [Install]
        CopyFiles=@driver.sys
        """.utf8)
        contents = ["driver.inf": inf, "driver.cat": Data("not a real signed catalog".utf8),
                    "driver.sys": Data("synthetic inert driver bytes".utf8), "empty.txt": Data()]
        let source = parent.appendingPathComponent("extracted", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        for (name, bytes) in contents {
            let path = source.appendingPathComponent(name); try bytes.write(to: path)
            guard chmod(path.path, 0o400) == 0 else { throw WindowsServicingError.unsafeSource }
        }
        let fd = open(source.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw WindowsServicingError.unsafeSource }
        directory = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        request = .init(schemaVersion: 1, jobID: UUID(), nonce: UUID(),
            input: .init(relativePath: "source.zip", byteCount: Int64(archiveBytes.count),
                sha256: WindowsServicingEncoding.sha256(archiveBytes)), format: .zip,
            maximumFiles: 2_048, maximumExpandedBytes: 4 * 1_024 * 1_024 * 1_024,
            maximumFileBytes: 512 * 1_024 * 1_024, maximumCompressionRatio: 100,
            expiresAt: Int64(Date().timeIntervalSince1970) + 3_600)
        let challenge = WindowsServicingWorkerChallenge(jobID: request.jobID, nonce: request.nonce,
            manifestSHA256: try WindowsServicingEncoding.digest(request))
        let stack = WindowsServicingWorkerStack(hostOSBuild: "synthetic", hostArchitecture: .x86_64,
            targetArchitecture: .x86_64, adkVersion: "synthetic", winPEVersion: "synthetic", dismVersion: "synthetic",
            dismExecutableSHA256: String(repeating: "1", count: 64), dismAPISHA256: String(repeating: "2", count: 64),
            signToolSHA256: String(repeating: "3", count: 64), patchEvidenceSHA256: String(repeating: "4", count: 64),
            compatibilityReviewSHA256: String(repeating: "5", count: 64))
        let tools = WindowsDriverExtractionTools(cabinetDLLSHA256: String(repeating: "6", count: 64),
            setupAPIDLLSHA256: String(repeating: "7", count: 64))
        context = .init(challenge: challenge, stack: stack, extractionTools: tools, expiresAt: request.expiresAt)
        let files = contents.map { WindowsServicingFile(relativePath: $0.key, byteCount: Int64($0.value.count),
            sha256: WindowsServicingEncoding.sha256($0.value)) }.sorted { $0.relativePath < $1.relativePath }
        func identity(_ name: String) throws -> WindowsServicingFile {
            guard let file = files.first(where: { $0.relativePath == name }) else { throw WindowsServicingError.invalidSelection }
            return file
        }
        result = .init(challenge: challenge, contextSHA256: try WindowsServicingEncoding.digest(context),
            requestSHA256: challenge.manifestSHA256, inputSHA256Before: request.input.sha256, inputSHA256After: request.input.sha256,
            extractionTools: tools, files: files, inventory: .init(packages: [
                .init(inf: try identity("driver.inf"), catalog: try identity("driver.cat"), payload: [try identity("driver.sys")],
                    architecture: .x86_64, hardwareIDs: ["PCI\\VEN_1234&DEV_ABCD"], decoratedOSConstraints: ["NTamd64"])
            ], unresolved: []), requiresReview: true)
        let key = Curve25519.Signing.PrivateKey()
        let payload = try WindowsServicingEncoding.data(result)
        let contextBytes = try WindowsServicingEncoding.data(context)
        let envelope = WindowsServicingSignedEnvelope(payload: payload, signature: try key.signature(for: payload))
        verified = .init(review: .init(id: request.jobID, request: request, result: result,
            receiptSHA256: WindowsServicingEncoding.sha256(payload), workerPublicKeySHA256: WindowsServicingEncoding.sha256(key.publicKey.rawRepresentation)),
            exchange: .init(envelope: envelope, directory: directory, directoryURL: source),
            context: .init(payload: contextBytes, signature: try key.signature(for: contextBytes)))
    }
    func store(capacity: Int64 = 100 * 1_024 * 1_024 * 1_024) throws -> WindowsDriverExtractedSourceStore {
        try .init(root: parent.appendingPathComponent("retained", isDirectory: true), availableCapacity: { _ in capacity })
    }
    func close() { try? directory.close(); try? FileManager.default.removeItem(at: parent) }
}
