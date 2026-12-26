import CryptoKit
import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Explicit Gemma image identification")
struct GemmaImageIdentificationTests {
    @Test("useful and high-confidence suggestions stay transient; a bound cache avoids a second inference",
          arguments: [0.60, 0.99])
    func advisoryAndCacheNeverMutateCatalog(confidence: Double) async throws {
        let classifier = IdentificationClassifier {
            .invokedSuccess(.init(family: .ubuntu, architecture: .x86_64,
                                  bootModes: [.uefiX64], confidence: confidence,
                                  kernelArguments: ["ip=dhcp", "unsafe\nargument"],
                                  explanation: "The media contains Ubuntu layout evidence.",
                                  evidence: ".treeinfo and CASPER"))
        }
        let fixture = try await IdentificationFixture.make(classifier: classifier)
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let before = try await fixture.store.load()
        let first = try await fixture.library.identifyImageWithGemma(fixture.request)
        try first.validate()
        #expect(first.disposition == .assessment)
        #expect(first.modelWasInvoked && !first.usedValidatedCache)
        #expect(first.assessment?.suggestedFamily == .ubuntu)
        #expect(first.assessment?.suggestedArchitecture == .x86_64)
        #expect(first.assessment?.requiresUserReview == true)
        #expect(first.assessment?.filledFields.isEmpty == true)
        #expect(first.assessment?.suggestedKernelArguments == ["ip=dhcp"])
        #expect(try await fixture.store.load() == before)
        let second = try await fixture.library.identifyImageWithGemma(fixture.request)
        try second.validate()
        #expect(second.disposition == .assessment)
        #expect(second.usedValidatedCache && !second.modelWasInvoked)
        #expect(await classifier.invocations == 1)
        #expect(try await fixture.store.load() == before)
        let audits = try await fixture.journal.page(.init()).events.compactMap { event -> GemmaAdvisoryAuditEvent? in
            if case .gemmaAdvisoryAudit(let audit) = event.payload { return audit }
            return nil
        }
        #expect(audits.map(\.outcome) == [.classifiedEvidence, .cacheHit])
    }

    @Test("referenced ISO recognition retains bookmark authority and leaves user media and catalog unchanged",
          arguments: [false, true])
    func referencedSourceAuthority(tamper: Bool) async throws {
        let classifier = IdentificationClassifier {
            .invokedSuccess(.init(family: .ubuntu, architecture: .x86_64, confidence: 0.99))
        }
        let fixture = try await IdentificationFixture.make(classifier: classifier, reference: true)
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let before = try await fixture.store.load()
        let bytes = try Data(contentsOf: fixture.source)
        #expect(before.images.first?.storedFilename == nil)
        if tamper {
            let writer = try FileHandle(forWritingTo: fixture.source)
            try writer.write(contentsOf: Data([bytes[0] ^ 1]))
            try writer.close()
            await #expect(throws: (any Error).self) {
                _ = try await fixture.library.identifyImageWithGemma(fixture.request)
            }
            #expect(await classifier.invocations == 0)
        } else {
            let result = try await fixture.library.identifyImageWithGemma(fixture.request)
            try result.validate()
            #expect(result.disposition == .assessment)
            #expect(try Data(contentsOf: fixture.source) == bytes)
            #expect(await classifier.invocations == 1)
        }
        #expect(try await fixture.store.load() == before)
    }

    @Test("off does no model preparation or media read")
    func offIsPassiveEvenWhenSourceDisappears() async throws {
        let classifier = IdentificationClassifier { .invokedAbstained }
        let fixture = try await IdentificationFixture.make(classifier: classifier, enable: false)
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        try FileManager.default.removeItem(at: fixture.source)
        let result = try await fixture.library.identifyImageWithGemma(fixture.request)
        #expect(result.disposition == .off)
        #expect(result.policyRevision == 1)
        #expect(await classifier.invocations == 0)
        #expect(await fixture.probe.calls == 0)
    }

    @Test("missing and incompatible models report their own state before reading media",
          arguments: [GemmaModelAvailability.unavailable, .incompatible])
    func unavailableRefusesBeforeMediaRead(availability: GemmaModelAvailability) async throws {
        let classifier = IdentificationClassifier { .invokedAbstained }
        let fixture = try await IdentificationFixture.make(classifier: classifier, availability: availability)
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        try FileManager.default.removeItem(at: fixture.source)
        let result = try await fixture.library.identifyImageWithGemma(fixture.request)
        #expect(result.disposition == (availability == .incompatible ? .incompatible : .unavailable))
        #expect(!result.modelWasInvoked && result.assessment == nil)
        #expect(await classifier.invocations == 0)
        #expect(await fixture.probe.calls == 1)
    }

    @Test("low confidence abstains and capacity refusal is busy without claiming invocation",
          arguments: [false, true])
    func abstentionAndBusyAreDistinct(busy: Bool) async throws {
        let classifier = IdentificationClassifier {
            busy ? .notInvoked(.capacityUnavailable, error: nil)
                : .invokedSuccess(.init(family: .ubuntu, architecture: .x86_64, confidence: 0.10))
        }
        let fixture = try await IdentificationFixture.make(classifier: classifier)
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let before = try await fixture.store.load()
        let result = try await fixture.library.identifyImageWithGemma(fixture.request)
        try result.validate()
        #expect(result.disposition == (busy ? .busy : .abstained))
        #expect(result.modelWasInvoked == !busy)
        #expect(result.assessment == nil)
        #expect(try await fixture.store.load() == before)
    }

    @Test("different canonical bytes and symlink substitution refuse before inference",
          arguments: [false, true])
    func wrongBytesAndSymlinksRefuse(symlink: Bool) async throws {
        let classifier = IdentificationClassifier { .invokedAbstained }
        let fixture = try await IdentificationFixture.make(classifier: classifier)
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        if symlink {
            let moved = fixture.parent.appendingPathComponent("retained-source.iso")
            try FileManager.default.moveItem(at: fixture.source, to: moved)
            try FileManager.default.createSymbolicLink(at: fixture.source, withDestinationURL: moved)
        } else {
            var bytes = try Data(contentsOf: fixture.source)
            bytes[0] ^= 1
            try bytes.write(to: fixture.source)
        }
        await #expect(throws: (any Error).self) {
            _ = try await fixture.library.identifyImageWithGemma(fixture.request)
        }
        #expect(await classifier.invocations == 0)
    }

    @Test("catalog revision changes and source replacement during inference discard advice",
          arguments: [false, true])
    func changedAuthorityDiscardsAdvice(changeCatalog: Bool) async throws {
        let gate = IdentificationPause()
        let classifier = IdentificationClassifier {
            await gate.wait()
            return .invokedSuccess(.init(family: .ubuntu, architecture: .x86_64, confidence: 0.99))
        }
        let fixture = try await IdentificationFixture.make(classifier: classifier)
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let task = Task { try await fixture.library.identifyImageWithGemma(fixture.request) }
        do {
            try await gate.waitUntilEntered()
            if changeCatalog {
                var catalog = try await fixture.store.load()
                catalog.revision += 1
                try await fixture.store.save(catalog)
            } else {
                let bytes = try Data(contentsOf: fixture.source)
                try bytes.write(to: fixture.source, options: .atomic)
            }
            await gate.release()
            await #expect(throws: (any Error).self) { _ = try await task.value }
            #expect(!FileManager.default.fileExists(atPath: fixture.parent.appendingPathComponent("State/gemma-enrichment-cache.json").path))
            let audits = try await fixture.journal.page(.init()).events.compactMap { event -> GemmaAdvisoryAuditEvent? in
                if case .gemmaAdvisoryAudit(let audit) = event.payload { return audit }
                return nil
            }
            #expect(audits.count == 1)
            #expect(audits.first?.outcome == .failedClosed)
            #expect(audits.first?.executionDisposition == .modelInvoked)
        } catch {
            task.cancel()
            await gate.release()
            _ = try? await task.value
            throw error
        }
    }

    @Test("cancel and disable/re-enable during noncooperative inference never expose a suggestion",
          arguments: [false, true])
    func cancelledOrChangedPolicyDiscardsAdvice(togglePolicy: Bool) async throws {
        let gate = IdentificationPause()
        let classifier = IdentificationClassifier {
            await gate.wait()
            return .invokedSuccess(.init(family: .ubuntu, architecture: .x86_64, confidence: 0.99))
        }
        let fixture = try await IdentificationFixture.make(classifier: classifier)
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let task = Task { try await fixture.library.identifyImageWithGemma(fixture.request) }
        do {
            try await gate.waitUntilEntered()
            if togglePolicy {
                let enabled = try await fixture.controller.policyStatus()
                let off = try await fixture.controller.setPolicy(.init(policy: .disabled, expectedRevision: enabled.revision))
                _ = try await fixture.controller.restoreRequestedPolicy(.init(policy: .enabled, expectedRevision: off.revision))
            } else {
                task.cancel()
            }
            await gate.release()
            await #expect(throws: (any Error).self) { _ = try await task.value }
            #expect(!FileManager.default.fileExists(atPath: fixture.parent.appendingPathComponent("State/gemma-enrichment-cache.json").path))
            let audits = try await fixture.journal.page(.init()).events.compactMap { event -> GemmaAdvisoryAuditEvent? in
                if case .gemmaAdvisoryAudit(let audit) = event.payload { return audit }
                return nil
            }
            #expect(audits.count == 1)
            #expect(audits.first?.outcome == .failedClosed)
            #expect(audits.first?.executionDisposition == .modelInvoked)
        } catch {
            task.cancel()
            await gate.release()
            _ = try? await task.value
            throw error
        }
    }

    @Test("read authorization is refreshed before physical model entry")
    func revokedReadAuthorityDoesNotInfer() async throws {
        let classifier = IdentificationClassifier { .invokedAbstained }
        let fixture = try await IdentificationFixture.make(classifier: classifier)
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        await #expect(throws: IdentificationTestError.revoked) {
            _ = try await fixture.library.identifyImageWithGemma(fixture.request) {
                throw IdentificationTestError.revoked
            }
        }
        #expect(await classifier.invocations == 0)
    }

    @Test("post-receipt cancellation or authorization loss cannot append a second terminal event",
          arguments: [false, true])
    func acknowledgedTerminalIsNeverDuplicated(cancel: Bool) async throws {
        let classifier = IdentificationClassifier {
            .invokedSuccess(.init(family: .ubuntu, architecture: .x86_64, confidence: 0.99))
        }
        let fixture = try await IdentificationFixture.make(classifier: classifier)
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let counter = IdentificationAuthorizationCounter()
        await #expect(throws: (any Error).self) {
            _ = try await fixture.library.identifyImageWithGemma(fixture.request) {
                if await counter.next() == 3 {
                    if cancel { throw CancellationError() }
                    throw IdentificationTestError.revoked
                }
            }
        }
        let audits = try await fixture.journal.page(.init()).events.compactMap { event -> GemmaAdvisoryAuditEvent? in
            if case .gemmaAdvisoryAudit(let audit) = event.payload { return audit }
            return nil
        }
        #expect(audits.count == 1)
        #expect(audits.first?.outcome == .classifiedEvidence)
        #expect(audits.first?.executionDisposition == .modelInvoked)
        #expect(!FileManager.default.fileExists(atPath: fixture.parent.appendingPathComponent("State/gemma-enrichment-cache.json").path))
    }

    @Test("a missing durable audit sink cannot expose a positive advisory")
    func missingAuditFailsClosed() async throws {
        let classifier = IdentificationClassifier {
            .invokedSuccess(.init(family: .ubuntu, architecture: .x86_64, confidence: 0.99))
        }
        let fixture = try await IdentificationFixture.make(classifier: classifier, recordAudit: false)
        defer { try? FileManager.default.removeItem(at: fixture.parent) }
        let result = try await fixture.library.identifyImageWithGemma(fixture.request)
        #expect(result.disposition == .failed)
        #expect(result.modelWasInvoked && result.assessment == nil)
        #expect(await classifier.invocations == 1)
    }
}

private enum IdentificationTestError: Error, Equatable { case revoked, timeout }

private struct IdentificationFixture {
    let parent: URL
    let source: URL
    let library: ManagedLibrary
    let store: CatalogStore
    let controller: GemmaAssistanceController
    let probe: IdentificationProbe
    let journal: ServiceEventJournal
    let request: GemmaImageIdentificationRequest

    static func make(classifier: IdentificationClassifier, enable: Bool = true,
                     availability: GemmaModelAvailability = .available,
                     recordAudit: Bool = true, reference: Bool = false) async throws -> Self {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent("pxe-identify-\(UUID().uuidString)", isDirectory: true)
        let root = parent.appendingPathComponent("Library", isDirectory: true)
        let probe = IdentificationProbe(availability: availability)
        let controller = GemmaAssistanceController(classifier: classifier, modelProbe: { await probe.result() })
        if enable {
            _ = try await controller.restoreRequestedPolicy(.init(policy: .enabled, expectedRevision: 1))
        }
        let journal = ServiceEventJournal(databaseURL: parent.appendingPathComponent("State/events.sqlite3"))
        let storage = try DeterministicManagedLibraryStorage(root: root)
        let library = try ManagedLibrary(root: root, mounter: nil, gemmaClassifier: controller,
                                         gemmaAuditRecorder: recordAudit ? journal : nil,
                                         availableCapacity: DeterministicManagedLibraryStorage.availableCapacity,
                                         storageBudget: storage.budget)
        var imageID = UUID()
        let filename = "\(imageID.uuidString).iso"
        let referenceRoot = parent.appendingPathComponent("User ISOs", isDirectory: true)
        if reference { try FileManager.default.createDirectory(at: referenceRoot, withIntermediateDirectories: true) }
        let source = reference ? referenceRoot.appendingPathComponent("unknown-media.iso")
            : root.appendingPathComponent("Images/\(filename)")
        let bytes = ISO9660FixtureBuilder.makeStandardsShapedISO().image
        try bytes.write(to: source)
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let image = ManagedBootImage(id: imageID, originalFilename: "unknown-media.iso",
                                     storedFilename: filename, byteCount: Int64(bytes.count), sha256: digest,
                                     importedAt: .now,
                                     classification: .init(family: .unknown, displayName: "Unrecognised ISO"),
                                     state: .actionRequired)
        let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
        if reference {
            try await store.save(.init(revision: 1))
            let sourceRecord = LibrarySource(
                name: "User ISO source",
                bookmarkData: try identificationBookmark(referenceRoot),
                folderDisplayHint: referenceRoot.lastPathComponent, availability: .available
            )
            try await store.upsertLibrarySource(sourceRecord)
            let values = try source.resourceValues(forKeys: [.contentModificationDateKey])
            let observation = DiscoveredLibraryImage(
                id: UUID(), sourceID: sourceRecord.id, relativePath: source.lastPathComponent,
                filename: source.lastPathComponent, byteCount: Int64(bytes.count),
                modificationDate: try #require(values.contentModificationDate)
            )
            let scannedAt = Date()
            try await store.commitLibrarySourceScan(.init(
                sourceID: sourceRecord.id, expectedSourceRevision: sourceRecord.revision,
                startedAt: scannedAt, completedAt: scannedAt,
                outcome: .completed, availability: .available, images: [observation], visitedEntryCount: 1
            ))
            let persistedSource = try #require(try await store.listLibrarySources().first)
            let persistedObservation = try #require(
                try await store.listDiscoveredLibraryImages(sourceID: sourceRecord.id).first
            )
            let bookmark = try identificationBookmark(source)
            let verification = LibrarySourceObservationReconciliationRequest(
                sourceID: sourceRecord.id, observationID: observation.id,
                expectedSourceRevision: persistedSource.revision,
                bookmarkData: bookmark, intent: .verifyOnly
            )
            // Whole seconds round-trip exactly through SQLite's Unix epoch,
            // retaining the full identity comparison without Date precision noise.
            let verifiedAt = Date(timeIntervalSince1970: scannedAt.timeIntervalSince1970.rounded(.up) + 1)
            let verified = try await store.commitLibrarySourceObservationReconciliation(
                verification, commandID: UUID(),
                observationFingerprintSHA256: persistedObservation.observationFingerprintSHA256,
                contentSHA256: digest, verifiedByteCount: Int64(bytes.count), verifiedAt: verifiedAt,
                classification: image.classification
            )
            #expect(verified.result.disposition == .verifiedUnmatched)
            let verifiedSource = try #require(try await store.listLibrarySources().first)
            let verifiedObservation = try #require(
                try await store.listDiscoveredLibraryImages(sourceID: sourceRecord.id).first
            )
            let verifiedIdentity = try #require(verifiedObservation.identity)
            #expect(verifiedIdentity == verified.result.identity)
            let admission = LibrarySourceObservationReconciliationRequest(
                sourceID: sourceRecord.id, observationID: observation.id,
                expectedSourceRevision: verifiedSource.revision,
                bookmarkData: bookmark, intent: .addReference,
                admissionEvidence: .init(identity: verifiedIdentity)
            )
            // Fixture setup persists verification before admitting its exact
            // identity as a normalized reference row. Identification itself
            // must still prove this descriptor's complete canonical content.
            let receipt = try await store.commitLibrarySourceObservationReconciliation(
                admission, commandID: UUID(),
                observationFingerprintSHA256: persistedObservation.observationFingerprintSHA256,
                contentSHA256: digest, verifiedByteCount: Int64(bytes.count), verifiedAt: verifiedAt.addingTimeInterval(1),
                classification: image.classification
            )
            imageID = try #require(receipt.result.canonicalImageID)
        } else {
            try await store.save(.init(revision: 1, images: [image]))
        }
        let revision = try await store.load().revision
        return .init(parent: parent, source: source, library: library, store: store,
                     controller: controller, probe: probe, journal: journal,
                     request: .init(imageID: imageID, expectedCatalogRevision: revision,
                                    expectedSHA256: digest, expectedByteCount: Int64(bytes.count)))
    }
}

private actor IdentificationProbe {
    let availability: GemmaModelAvailability
    private(set) var calls = 0
    init(availability: GemmaModelAvailability) { self.availability = availability }
    func result() -> GemmaAssistanceModelProbeResult {
        calls += 1
        return switch availability {
        case .available: .available(modelIdentity: String(repeating: "c", count: 64))
        case .unavailable: .unavailable()
        case .incompatible: .incompatible()
        case .unknown: .unknown()
        }
    }
}

private actor IdentificationClassifier: GemmaPhysicalExecutionClassifying {
    private(set) var invocations = 0
    let operation: @Sendable () async -> GemmaPhysicalExecutionOutcome<GemmaEvidenceVerdict>
    init(_ operation: @escaping @Sendable () async -> GemmaPhysicalExecutionOutcome<GemmaEvidenceVerdict>) {
        self.operation = operation
    }
    func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
        try await classifyWithPhysicalExecution(bundle).compatibilityValue()
    }
    func classifyWithPhysicalExecution(_ bundle: ISOEvidenceBundle) async -> GemmaPhysicalExecutionOutcome<GemmaEvidenceVerdict> {
        invocations += 1
        return await operation()
    }
    func interpretSessionFailureWithPhysicalExecution(stageReached: String?, errorDescriptions: [String],
        kernelOutputExcerpt: String?, initrdOutputExcerpt: String?, profileDisplayName: String?) async
        -> GemmaPhysicalExecutionOutcome<GemmaFailureVerdict> {
        .notInvoked(.preflightFailed, error: nil)
    }
}

private actor IdentificationPause {
    private var entered = false
    private var released = false
    private var continuation: CheckedContinuation<Void, Never>?
    func wait() async {
        entered = true
        if !released { await withCheckedContinuation { continuation = $0 } }
    }
    func waitUntilEntered() async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !entered {
            guard ContinuousClock.now < deadline else { throw IdentificationTestError.timeout }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
    func release() {
        released = true
        continuation?.resume()
        continuation = nil
    }
}

private func identificationBookmark(_ url: URL) throws -> Data {
    try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                         includingResourceValuesForKeys: nil, relativeTo: nil)
}

private actor IdentificationAuthorizationCounter {
    private var calls = 0
    func next() -> Int { calls += 1; return calls }
}
