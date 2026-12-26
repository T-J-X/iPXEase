import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

/// These tests use explicit fixture outputs, never the real provider. They
/// establish policy/disposition boundaries, not useful model recognition.
@Suite("Prepared Windows local recognition grounding")
struct WindowsRecognitionGroundingTests {
    @Test("WIM facts ground the unchanged model answer without README or loader hints", arguments: [true, false])
    func inspectedFactsGroundArchitecture(iso9660: Bool) async throws {
        let bundle = windowsRecognitionBundle(iso9660: iso9660)
        let engine = WindowsRecognitionFixtureEngine(.invokedSuccess(
            #"{"family":"windows","architecture":"x86_64","confidence":0.91}"#))
        let outcome = await windowsRecognitionClassifier(engine).classifyWithPhysicalExecution(bundle)
        guard case .invokedSuccess(let verdict) = outcome else {
            Issue.record("Valid WIM evidence did not ground the fixture's Windows answer.")
            return
        }
        #expect(verdict.family == .windows && verdict.architecture == .x86_64)
        #expect(verdict.confidence == 0.91)
        #expect(verdict.requiresUserReview)
        #expect(verdict.bootModes.isEmpty && verdict.kernelArguments.isEmpty)
        #expect(verdict.profileCompatibility == .none)
        let snapshot = await engine.snapshot()
        #expect(snapshot.unloads == 1 && snapshot.prompts.count == 1)
        let prompt = try #require(snapshot.prompts.first)
        let projected = try JSONDecoder().decode(ISOEvidenceBundle.self, from: Data(prompt.utf8))
        #expect(projected.windowsInspection == bundle.windowsInspection)
        #expect(projected.efiFiles.isEmpty && projected.interestingFiles.isEmpty)
        try LocalModelRunnerRequest(nonce: String(repeating: "a", count: 64), evidenceJSON: prompt).validate()
    }

    @Test("Trusted WIM facts cannot replace an uncertain or contradicted raw answer", arguments: [
        #"{"family":"unknown","architecture":"unknown","confidence":0}"#,
        #"{"family":"windows","architecture":"x86_64","confidence":0.2}"#,
        #"{"family":"windows","architecture":"arm64","confidence":0.95}"#,
        #"{"family":"ubuntu","architecture":"x86_64","confidence":0.95}"#,
    ])
    func noDeterministicReplacement(response: String) async {
        let engine = WindowsRecognitionFixtureEngine(.invokedSuccess(response))
        let outcome = await windowsRecognitionClassifier(engine).classifyWithPhysicalExecution(windowsRecognitionBundle())
        guard case .invokedAbstained = outcome else {
            Issue.record("The WIM facts must veto the raw answer, never repair it into success.")
            return
        }
        #expect(outcome.modelWasInvoked)
        #expect(await engine.snapshot().unloads == 1)
    }

    @Test("Original Linux metadata, candidates or conflicting EFI architecture still veto WIM advice",
          arguments: WindowsRecognitionConflict.allCases)
    private func conflictingOriginalEvidence(conflict: WindowsRecognitionConflict) {
        var bundle = windowsRecognitionBundle(iso9660: true)
        let expected: LocalModelVerdictAbstentionReason
        switch conflict {
        case .metadata:
            bundle.interestingFiles = [".disk/info": "Ubuntu 24.04 amd64"]
            expected = .conflictingFamilyEvidence
        case .paths:
            bundle.kernelCandidates = ["casper/vmlinuz"]
            bundle.initrdCandidates = ["casper/initrd"]
            expected = .conflictingFamilyEvidence
        case .loader:
            bundle.efiFiles = ["efi/boot/bootaa64.efi"]
            expected = .conflictingArchitectureEvidence
        }
        let verdict = GemmaEvidenceVerdict(family: .windows, architecture: .x86_64, confidence: 0.9)
        #expect(LocalModelVerdictGrounding.validate(verdict, against: bundle) == .abstained(expected))
    }

    @Test("Provider failure, physical cancellation, timeout and busy dispositions survive WIM evidence",
          arguments: WindowsRecognitionDisposition.allCases)
    private func rawDispositionIsPreserved(disposition: WindowsRecognitionDisposition) async {
        let error = GemmaClassificationError.generationFailed("raw fixture failure")
        let raw: GemmaPhysicalExecutionOutcome<String>
        switch disposition {
        case .failure: raw = .invokedFailure(error)
        case .cancelled: raw = .invokedCancelled
        case .timeout: raw = .invokedTimedOut
        case .busy: raw = .notInvoked(.capacityUnavailable, error: nil)
        }
        let engine = WindowsRecognitionFixtureEngine(raw)
        let outcome = await windowsRecognitionClassifier(engine).classifyWithPhysicalExecution(windowsRecognitionBundle())
        switch (disposition, outcome) {
        case (.failure, .invokedFailure(let retained)):
            #expect(retained as? GemmaClassificationError == error)
        case (.cancelled, .invokedCancelled), (.timeout, .invokedTimedOut),
             (.busy, .notInvoked(.capacityUnavailable, _)): break
        default: Issue.record("WIM facts changed the raw physical disposition.")
        }
        #expect(await engine.snapshot().unloads == 1)
    }

    @Test("Bounded projection retains source identities, separate versions and complete edition names")
    func boundedTypedProjection() throws {
        let editions = (0..<64).map { String(format: "%02d", $0) + "-" + String(repeating: "界", count: 84) }
        var original = windowsRecognitionBundle(editions: editions)
        original.filename = String(repeating: "😀", count: 64)
        original.observedStrings = Array(repeating: String(repeating: "😀", count: 48), count: 64)
        original.interestingFiles = Dictionary(uniqueKeysWithValues: (0..<32).map {
            ("readme-\($0).txt", String(repeating: "😀", count: 160))
        })
        let prompt = try LocalGGUFEvidencePrompt.makePrompt(for: original)
        #expect(prompt.utf8.count <= LocalModelRunnerContract.maximumEvidenceUTF8Bytes)
        let projected = try JSONDecoder().decode(ISOEvidenceBundle.self, from: Data(prompt.utf8))
        let facts = try #require(projected.windowsInspection)
        #expect(facts.sourceSHA256 == original.windowsInspection?.sourceSHA256)
        #expect(facts.inspectionSHA256 == original.windowsInspection?.inspectionSHA256)
        #expect(facts.installBuild == 26_300 && facts.setupBuild == 26_100)
        #expect(facts.editionCount == 64 && facts.editions.count == 1)
        #expect(facts.editions.allSatisfy { editions.contains($0) })
        #expect(facts.editions.reduce(0, { $0 + $1.utf8.count }) <= 384)
        try LocalModelRunnerRequest(nonce: String(repeating: "a", count: 64), evidenceJSON: prompt).validate()
    }

    @Test("Malformed typed evidence refuses before engine construction and cannot ground advice")
    func malformedTypedFactsRefuse() async {
        let malformed = ISOEvidenceBundle.WindowsInspectionEvidence(sourceSHA256: "filename-only",
            sourceByteCount: 1, inspectionSHA256: String(repeating: "b", count: 64), architecture: .x86_64,
            installBuild: 26_300, installServicingBuild: 1, bootIndex: 2,
            language: "en-US", editionCount: 1, editions: ["Windows"])
        var bundle = windowsRecognitionBundle()
        bundle.windowsInspection = malformed
        let engine = WindowsRecognitionFixtureEngine(.invokedSuccess(
            #"{"family":"windows","architecture":"x86_64","confidence":0.9}"#))
        let outcome = await windowsRecognitionClassifier(engine).classifyWithPhysicalExecution(bundle)
        guard case .notInvoked(.preflightFailed, _) = outcome else {
            Issue.record("Malformed facts reached model invocation.")
            return
        }
        #expect(await engine.snapshot().prompts.isEmpty)
        let verdict = GemmaEvidenceVerdict(family: .windows, architecture: .x86_64, confidence: 0.9)
        #expect(LocalModelVerdictGrounding.validate(verdict, against: bundle) == .abstained(.malformedMetadata))
    }

    @Test("Optional facts preserve legacy decoding and bind a distinct advisory cache key")
    func oldEvidenceAndCacheSeparation() throws {
        let original = windowsRecognitionBundle()
        var legacy = original
        legacy.windowsInspection = nil
        let data = try JSONEncoder().encode(legacy)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["windowsInspection"] == nil)
        #expect(try JSONDecoder().decode(ISOEvidenceBundle.self, from: data) == legacy)
        let newKey = GemmaEnrichmentCache.key(for: original, modelIdentity: LocalModelRunnerContract.providerIdentitySHA256)
        let oldKey = GemmaEnrichmentCache.key(for: legacy, modelIdentity: LocalModelRunnerContract.providerIdentitySHA256)
        #expect(newKey != nil && newKey != oldKey)
        let verdict = GemmaEvidenceVerdict(family: .windows, architecture: .x86_64, confidence: 0.9)
        #expect(LocalModelVerdictGrounding.validate(verdict, against: legacy) == .abstained(.notISO9660))
    }
}

private func windowsRecognitionBundle(iso9660: Bool = false,
    editions: [String] = ["Windows 11 Enterprise", "Windows 11 IoT Enterprise"]) -> ISOEvidenceBundle {
    ISOEvidenceBundle(filename: "unlisted-media.iso", volumeLabel: "", iso9660: iso9660,
        elTorito: .init(bios: false, uefi: false), efiFiles: [], interestingFiles: [:], observedStrings: [],
        windowsInspection: .init(sourceSHA256: String(repeating: "a", count: 64), sourceByteCount: 8_593_068_032,
            inspectionSHA256: String(repeating: "b", count: 64), architecture: .x86_64,
            installBuild: 26_300, installServicingBuild: 9_457, setupBuild: 26_100, setupServicingBuild: 1_234,
            bootIndex: 2, language: "en-US", editionCount: editions.count, editions: editions))
}

private func windowsRecognitionClassifier(_ engine: WindowsRecognitionFixtureEngine) -> LocalGGUFEvidenceClassifier {
    LocalGGUFEvidenceClassifier(locate: {
        LocalGGUFModelPayload(runnerURL: URL(fileURLWithPath: "/synthetic/PXELocalModelRunner"),
            modelURL: URL(fileURLWithPath: "/synthetic/model.gguf"),
            providerIdentitySHA256: LocalModelRunnerContract.providerIdentitySHA256)
    }, engineFactory: { _ in engine })
}

private actor WindowsRecognitionFixtureEngine: GemmaGenerationEngine, GemmaPhysicalExecutionGenerating {
    let outcome: GemmaPhysicalExecutionOutcome<String>
    private var prompts: [String] = []
    private var unloads = 0
    init(_ outcome: GemmaPhysicalExecutionOutcome<String>) { self.outcome = outcome }
    func generate(prompt: String, maxNewTokens: Int) async throws -> String { "unused fixture seam" }
    func generateWithPhysicalExecution(prompt: String, maxNewTokens: Int) async -> GemmaPhysicalExecutionOutcome<String> {
        prompts.append(prompt)
        return outcome
    }
    func unload() async { unloads += 1 }
    func snapshot() -> (prompts: [String], unloads: Int) { (prompts, unloads) }
}

private enum WindowsRecognitionConflict: CaseIterable, Sendable { case metadata, paths, loader }
private enum WindowsRecognitionDisposition: CaseIterable, Sendable { case failure, cancelled, timeout, busy }
