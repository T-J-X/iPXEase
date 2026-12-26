import CryptoKit
import Darwin
import Foundation
import PXECore
import Synchronization
import Testing
@testable import PXEServiceKit

@Suite("Pinned, on-demand local GGUF resources")
struct LocalGGUFModelLocatorTests {
    @Test("construction and cached identity perform no verification")
    func initializationIsPassive() throws {
        let fixture = try LocalModelLocatorFixture()
        defer { fixture.remove() }
        let calls = LocalModelLocatorCallCounter()
        let locator = fixture.locator { _, _ in calls.increment() }
        #expect(locator.cachedModelIdentity == nil)
        #expect(locator.cachedModelIdentity == nil)
        #expect(calls.value == 0)
    }

    @Test("explicit verification returns only the fixed owned resources")
    func explicitAdmissionUsesPinnedPaths() async throws {
        let fixture = try LocalModelLocatorFixture()
        defer { fixture.remove() }
        let calls = LocalModelLocatorCallCounter()
        let locator = fixture.locator { application, runner in
            #expect(application == fixture.application)
            #expect(runner == fixture.runner)
            calls.increment()
        }
        let payload = try #require(try await locator.locateForInference())
        #expect(payload.runnerURL == fixture.runner)
        #expect(payload.modelURL == fixture.model)
        #expect(payload.providerIdentitySHA256 == LocalModelRunnerContract.providerIdentitySHA256)
        #expect(locator.cachedModelIdentity == payload.providerIdentitySHA256)
        #expect(calls.value == 1)
    }

    @Test("a missing optional payload remains unavailable without a code probe")
    func missingModelIsUnavailable() async throws {
        let fixture = try LocalModelLocatorFixture()
        defer { fixture.remove() }
        try FileManager.default.removeItem(at: fixture.modelDirectory)
        let calls = LocalModelLocatorCallCounter()
        let locator = fixture.locator { _, _ in calls.increment() }
        #expect(try await locator.locateForInference() == nil)
        #expect(locator.cachedModelIdentity == nil)
        #expect(calls.value == 0)
    }

    @Test("unsupported identity, source, runtime and traversal paths fail closed", arguments: [
        "identity", "source", "revision", "protocol", "prompt", "framing", "groundingVersion", "groundingHash",
        "runtime", "archive", "modelPath", "runnerPath"
    ])
    func modifiedContractIsRejected(_ field: String) async throws {
        let fixture = try LocalModelLocatorFixture()
        defer { fixture.remove() }
        var manifest = fixture.manifest
        switch field {
        case "identity": manifest.providerIdentitySHA256 = String(repeating: "a", count: 64)
        case "source": manifest.model.source = "other/model"
        case "revision": manifest.model.revision = String(repeating: "0", count: 40)
        case "protocol": manifest.protocolVersion += 1
        case "prompt": manifest.classificationInstructionSHA256 = String(repeating: "b", count: 64)
        case "framing": manifest.framingSHA256 = String(repeating: "c", count: 64)
        case "groundingVersion": manifest.groundingPolicyVersion += 1
        case "groundingHash": manifest.groundingPolicySHA256 = String(repeating: "e", count: 64)
        case "runtime": manifest.runtime.version = "unreviewed"
        case "archive": manifest.runtime.archiveSHA256 = String(repeating: "d", count: 64)
        case "modelPath": manifest.model.path = "../elsewhere.gguf"
        case "runnerPath": manifest.runtime.runnerFilename = "/tmp/unowned-runner"
        default: Issue.record("Unknown contract fixture")
        }
        try fixture.writeManifest(manifest)
        let calls = LocalModelLocatorCallCounter()
        let locator = fixture.locator { _, _ in calls.increment() }
        await #expect(throws: GemmaClassificationError.self) { try await locator.locateForInference() }
        #expect(calls.value == 0)
        #expect(locator.cachedModelIdentity == nil)
    }

    @Test("changed model bytes cannot gain authority through a rewritten manifest")
    func modelAndManifestReplacementIsRejected() async throws {
        let fixture = try LocalModelLocatorFixture()
        defer { fixture.remove() }
        let changed = Data(repeating: 0x77, count: fixture.modelData.count)
        try changed.write(to: fixture.model)
        var manifest = fixture.manifest
        manifest.model.sha256 = localModelFixtureSHA256(changed)
        try fixture.writeManifest(manifest)
        let locator = fixture.locator { _, _ in Issue.record("Tampered pins reached code admission") }
        await #expect(throws: GemmaClassificationError.self) { try await locator.locateForInference() }
        #expect(locator.cachedModelIdentity == nil)
    }

    @Test("each admission hashes fresh bytes and clears stale informational identity")
    func laterModelTamperingInvalidatesCachedIdentity() async throws {
        let fixture = try LocalModelLocatorFixture()
        defer { fixture.remove() }
        let calls = LocalModelLocatorCallCounter()
        let locator = fixture.locator { _, _ in calls.increment() }
        #expect(try await locator.locateForInference() != nil)
        #expect(locator.cachedModelIdentity != nil)
        try Data(repeating: 0x44, count: fixture.modelData.count).write(to: fixture.model)
        await #expect(throws: GemmaClassificationError.self) { try await locator.locateForInference() }
        #expect(locator.cachedModelIdentity == nil)
        #expect(calls.value == 1)
    }

    @Test("symlinked model assets, runner and ancestors are rejected", arguments: [
        "application", "modelDirectory", "manifest", "model", "runner"
    ])
    func symlinkTraversalIsRejected(_ component: String) async throws {
        let fixture = try LocalModelLocatorFixture()
        defer { fixture.remove() }
        let original: URL
        switch component {
        case "application": original = fixture.application
        case "modelDirectory": original = fixture.modelDirectory
        case "manifest": original = fixture.manifestURL
        case "model": original = fixture.model
        case "runner": original = fixture.runner
        default: throw LocalModelLocatorFixtureFailure()
        }
        let retained = original.appendingPathExtension("retained")
        try FileManager.default.moveItem(at: original, to: retained)
        try FileManager.default.createSymbolicLink(at: original, withDestinationURL: retained)
        let calls = LocalModelLocatorCallCounter()
        let locator = fixture.locator { _, _ in calls.increment() }
        await #expect(throws: GemmaClassificationError.self) { try await locator.locateForInference() }
        #expect(calls.value == 0)
    }

    @Test("nonregular manifest and nonexecutable owned runner fail before code admission")
    func unsafeFileTypesAreRejected() async throws {
        let fixture = try LocalModelLocatorFixture()
        defer { fixture.remove() }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fixture.runner.path)
        let locator = fixture.locator { _, _ in Issue.record("Nonexecutable runner was admitted") }
        await #expect(throws: GemmaClassificationError.self) { try await locator.locateForInference() }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fixture.runner.path)
        try FileManager.default.removeItem(at: fixture.manifestURL)
        guard mkfifo(fixture.manifestURL.path, 0o600) == 0 else { throw LocalModelLocatorFixtureFailure() }
        await #expect(throws: GemmaClassificationError.self) { try await locator.locateForInference() }
    }

    @Test("a code identity failure rejects verified model bytes")
    func invalidOwnedCodeIsRejected() async throws {
        let fixture = try LocalModelLocatorFixture()
        defer { fixture.remove() }
        let locator = fixture.locator { _, _ in
            throw GemmaClassificationError.integrityFailed("Fixture runner identity mismatch")
        }
        await #expect(throws: GemmaClassificationError.self) { try await locator.locateForInference() }
        #expect(locator.cachedModelIdentity == nil)
    }

    @Test("cancellation before admission does no verification")
    func cancelledEntryIsPassive() async throws {
        let fixture = try LocalModelLocatorFixture()
        defer { fixture.remove() }
        let calls = LocalModelLocatorCallCounter()
        let locator = fixture.locator { _, _ in calls.increment() }
        let pending = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await locator.locateForInference()
        }
        await #expect(throws: CancellationError.self) { try await pending.value }
        #expect(calls.value == 0)
        #expect(locator.cachedModelIdentity == nil)
    }

    @Test("cancellation while streaming the model prevents code admission")
    func cancelledHashCannotAdmitPayload() async throws {
        let fixture = try LocalModelLocatorFixture(modelBytes: 5 * 1_024 * 1_024)
        defer { fixture.remove() }
        let calls = LocalModelLocatorCallCounter()
        let locator = fixture.locator(
            codeVerifier: { _, _ in calls.increment() },
            modelChunkObserver: { _ in withUnsafeCurrentTask { $0?.cancel() } }
        )
        let pending = Task { try await locator.locateForInference() }
        await #expect(throws: CancellationError.self) { try await pending.value }
        #expect(calls.value == 0)
        #expect(locator.cachedModelIdentity == nil)
    }

    @Test("replacing an ancestor while its model descriptor is held fails final binding")
    func changedDirectoryBindingIsRejected() async throws {
        let fixture = try LocalModelLocatorFixture(modelBytes: 5 * 1_024 * 1_024)
        defer { fixture.remove() }
        let calls = LocalModelLocatorCallCounter()
        let mutations = LocalModelLocatorCallCounter()
        let locator = fixture.locator(
            codeVerifier: { _, _ in calls.increment() },
            modelChunkObserver: { _ in
                guard mutations.increment() == 1 else { return }
                do {
                    let retained = fixture.modelDirectory.appendingPathExtension("retained")
                    try FileManager.default.moveItem(at: fixture.modelDirectory, to: retained)
                    try FileManager.default.createSymbolicLink(at: fixture.modelDirectory, withDestinationURL: retained)
                } catch { Issue.record("Could not apply directory replacement fixture: \(error)") }
            }
        )
        await #expect(throws: GemmaClassificationError.self) { try await locator.locateForInference() }
        #expect(mutations.value > 0)
        #expect(calls.value == 0)
        #expect(locator.cachedModelIdentity == nil)
    }
}

private struct LocalModelLocatorFixture: Sendable {
    let root: URL
    let application: URL
    let modelDirectory: URL
    let model: URL
    let manifestURL: URL
    let runner: URL
    let modelData: Data
    let manifest: LocalGGUFModelManifest

    init(modelBytes: Int = 1024) throws {
        // Foundation resolves /private/var back to the public /var symlink
        // spelling. Use the same physical /Users cache-root fixture pattern as
        // the no-follow migration tests, preserving production ancestor checks.
        root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches", isDirectory: true)
            .appendingPathComponent("PXEase-LocalModelLocator-\(UUID().uuidString)", isDirectory: true)
        application = root.appendingPathComponent("PXEase.app", isDirectory: true)
        modelDirectory = application.appendingPathComponent(LocalGGUFModelLocator.modelDirectoryPath, isDirectory: true)
        model = modelDirectory.appendingPathComponent(LocalModelRunnerContract.modelFilename)
        manifestURL = modelDirectory.appendingPathComponent(LocalGGUFModelLocator.manifestFilename)
        runner = application.appendingPathComponent(LocalGGUFModelLocator.runnerDirectoryPath, isDirectory: true)
            .appendingPathComponent(LocalModelRunnerContract.runnerFilename)
        modelData = Data(repeating: 0x31, count: modelBytes)
        var pinned = LocalGGUFModelManifest.current
        pinned.model.sha256 = localModelFixtureSHA256(modelData)
        pinned.model.byteCount = Int64(modelData.count)
        manifest = pinned
        do {
            try FileManager.default.createDirectory(at: modelDirectory, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: runner.deletingLastPathComponent(), withIntermediateDirectories: true)
            try modelData.write(to: model)
            try Data("owned fixture runner".utf8).write(to: runner)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: runner.path)
            try writeManifest(manifest)
        } catch {
            try? FileManager.default.removeItem(at: root)
            throw error
        }
    }

    func writeManifest(_ value: LocalGGUFModelManifest) throws {
        try JSONEncoder().encode(value).write(to: manifestURL)
    }

    func locator(codeVerifier: @escaping @Sendable (URL, URL) throws -> Void) -> LocalGGUFModelLocator {
        locator(codeVerifier: codeVerifier, modelChunkObserver: nil)
    }

    func locator(
        codeVerifier: @escaping @Sendable (URL, URL) throws -> Void,
        modelChunkObserver: ReadOnlyISODescriptorVerifier.ChunkObserver?
    ) -> LocalGGUFModelLocator {
        LocalGGUFModelLocator(
            testOnlyApplicationBundleURL: application,
            modelSHA256: manifest.model.sha256, modelByteCount: Int64(modelData.count),
            codeVerifier: codeVerifier, modelChunkObserver: modelChunkObserver
        )
    }

    func remove() { try? FileManager.default.removeItem(at: root) }
}

private final class LocalModelLocatorCallCounter: Sendable {
    private let count = Mutex(0)
    @discardableResult func increment() -> Int { count.withLock { $0 += 1; return $0 } }
    var value: Int { count.withLock { $0 } }
}

private struct LocalModelLocatorFixtureFailure: Error {}

private func localModelFixtureSHA256(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}
