import Foundation
import Synchronization
import Testing
@testable import PXEServiceKit
import PXECore

@Suite("Gemma evidence classifier", .serialized)
struct GemmaEvidenceClassifierTests {
    // MARK: - Fixtures

    private static func makeBundle(
        filename: String = "ubuntu-24.04.4-desktop-amd64.iso",
        volumeLabel: String = "UBUNTU 24.04.4 DESKTOP",
        bios: Bool = true,
        uefi: Bool = true,
        efiFiles: [String] = ["EFI/BOOT/BOOTX64.EFI"],
        interestingFiles: [String: String] = ["grub.cfg": "set timeout=5"],
        observedStrings: [String] = ["casper", "vmlinuz", "initrd"],
        kernelCandidates: [String] = [],
        initrdCandidates: [String] = []
    ) -> ISOEvidenceBundle {
        ISOEvidenceBundle(
            filename: filename,
            volumeLabel: volumeLabel,
            iso9660: true,
            elTorito: .init(bios: bios, uefi: uefi),
            efiFiles: efiFiles,
            interestingFiles: interestingFiles,
            observedStrings: observedStrings,
            kernelCandidates: kernelCandidates,
            initrdCandidates: initrdCandidates
        )
    }

    private static let syntheticVocabulary: String = """
    {"schemaVersion":1,"unkId":3,"bosId":2,"eosId":1,"pieces":[
    {"id":0,"piece":"<pad>","score":-10.0},
    {"id":1,"piece":"<eos>","score":-10.0},
    {"id":2,"piece":"<bos>","score":-10.0},
    {"id":3,"piece":"<unk>","score":-10.0},
    {"id":4,"piece":"▁the","score":-2.3},
    {"id":5,"piece":"▁","score":-2.5},
    {"id":6,"piece":"t","score":-3.5},
    {"id":7,"piece":"he","score":-4.5},
    {"id":8,"piece":"▁cat","score":-2.1},
    {"id":9,"piece":"c","score":-3.0},
    {"id":10,"piece":"a","score":-3.2},
    {"id":11,"piece":"at","score":-3.8},
    {"id":12,"piece":"▁is","score":-2.4},
    {"id":13,"piece":"i","score":-3.4},
    {"id":14,"piece":"s","score":-3.6},
    {"id":15,"piece":"<0x41>","score":-5.0},
    {"id":16,"piece":"A","score":-3.1},
    {"id":17,"piece":"<0xC3>","score":-6.5},
    {"id":18,"piece":"<0xA9>","score":-6.5}
    ]}
    """

    private static func writeTokenizerVocabulary(at directory: URL) throws -> URL {
        let url = directory.appendingPathComponent("gemma-vocab.json")
        try Data(syntheticVocabulary.utf8).write(to: url)
        return url
    }

    private static func fakePromptFraming() -> [String: Any] {
        [
            "format": "gemma3InstructionTurn",
            "prefixTokenIDs": [2, 105, 2364, 107],
            "suffixTokenIDs": [106, 107, 105, 4368, 107],
            "stopTokenIDs": [1, 106],
        ]
    }

    private static func writeTokenizerTestVectors(at directory: URL) throws -> URL {
        let url = directory.appendingPathComponent("tokenizer-test-vectors.json")
        var chatTemplate = fakePromptFraming()
        chatTemplate["probeText"] = "{}"
        chatTemplate["probeTokenIDs"] = [2, 105, 2364, 107, 3, 3, 106, 107, 105, 4368, 107]
        let vectors: [String: Any] = [
            "schemaVersion": 1,
            "encode": [],
            "decode": [],
            "chatTemplate": chatTemplate,
        ]
        try JSONSerialization.data(withJSONObject: vectors).write(to: url)
        return url
    }

    /// Builds a hash-bound fake classifier payload (model directory + vocab +
    /// manifest) in a temporary directory, mirroring the conversion script's
    /// on-disk layout. Returns the resource root containing it. When
    /// `corruptVocab` is set, the vocabulary is tampered with AFTER the
    /// manifest hashes were recorded, so runtime verification must fail.
    private static func makeClassifierPayload(corruptVocab: Bool = false) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("gemma-payload-\(UUID().uuidString)", isDirectory: true)
        let classifierDirectory = root
            .appendingPathComponent("ThirdParty", isDirectory: true)
            .appendingPathComponent("gemma-classifier", isDirectory: true)
        let modelDirectory = classifierDirectory.appendingPathComponent(
            "GemmaClassifier.mlmodelc",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: modelDirectory,
            withIntermediateDirectories: true
        )
        try Data("fake-model-weights".utf8).write(
            to: modelDirectory.appendingPathComponent("weights.bin")
        )
        let vocabURL = try writeTokenizerVocabulary(at: classifierDirectory)
        let vectorsURL = try writeTokenizerTestVectors(at: classifierDirectory)
        let modelDigest = try GemmaModelLocator.treeManifestSHA256(of: modelDirectory)
        let vocabDigest = try GemmaModelLocator.sha256Hex(of: vocabURL)
        let vectorsDigest = try GemmaModelLocator.sha256Hex(of: vectorsURL)
        let manifest: [String: Any] = [
            "schemaVersion": 2,
            "components": [
                "classifier": [
                    "path": "GemmaClassifier.mlmodelc",
                    "treeManifestSHA256": modelDigest,
                ],
                "vocab": [
                    "path": "gemma-vocab.json",
                    "sha256": vocabDigest,
                ],
                "testVectors": [
                    "path": "tokenizer-test-vectors.json",
                    "sha256": vectorsDigest,
                ],
            ],
            "runtime": [
                "generationMode": "statelessFullPrefix",
                "inputFeatureName": "inputIds",
                "outputFeatureName": "logits",
                "inputDataType": "int32",
                "outputDataType": "float16",
                "minimumSequenceLength": 1,
                "maximumSequenceLength": 1024,
                "logitsVocabularySize": 19,
                "promptFraming": fakePromptFraming(),
            ],
            "provenance": [
                "source": "test/gemma",
                "revision": "fixture-revision",
            ],
        ]
        let manifestData = try JSONSerialization.data(withJSONObject: manifest)
        try manifestData.write(to: classifierDirectory.appendingPathComponent("model-manifest.json"))
        if corruptVocab {
            try Data("tampered".utf8).write(to: vocabURL)
        }
        return root
    }

    /// Asserts that `body` throws the expected GemmaClassificationError case;
    /// the associated message is intentionally not compared.
    private static func expectGemmaError(
        _ expectedCase: String,
        _ matches: @escaping (GemmaClassificationError) -> Bool,
        _ body: () throws -> Void
    ) {
        do {
            try body()
            Issue.record("Expected a \(expectedCase) error, but none was thrown")
        } catch let error as GemmaClassificationError {
            #expect(matches(error), "Expected a \(expectedCase) error, got \(error)")
        } catch {
            Issue.record("Expected a \(expectedCase) error, got \(error)")
        }
    }

    private static func expectNotInvoked<Output: Sendable>(
        _ outcome: GemmaPhysicalExecutionOutcome<Output>,
        reason expectedReason: GemmaPhysicalNonInvocationReason
    ) {
        #expect(!outcome.modelWasInvoked)
        guard case .notInvoked(let reason, _) = outcome else {
            Issue.record("Expected a not-invoked physical execution outcome")
            return
        }
        #expect(reason == expectedReason)
    }

    // MARK: - Prompt

    @Test func promptIsDeterministicAndBounded() throws {
        let oversizedPrefix = String(repeating: "A", count: 10_000)
        let bundle = Self.makeBundle(
            interestingFiles: [".treeinfo": oversizedPrefix, "grub.cfg": oversizedPrefix],
            observedStrings: (0..<500).map { "token-\($0)" }
        )
        let first = GemmaEvidencePrompt.makePrompt(for: bundle)
        let second = GemmaEvidencePrompt.makePrompt(for: bundle)
        #expect(first == second)
        #expect(first.count <= GemmaEvidencePrompt.maximumPromptCharacters)
        #expect(first.contains("Classify this ISO evidence"))
        #expect(first.contains("UBUNTU 24.04.4 DESKTOP"))
        #expect(first.contains("\"bios\":true"))
        #expect(first.contains("\"uefi\":true"))
        #expect(first.contains("EFI/BOOT/BOOTX64.EFI"))
        // The oversized prefixes must be truncated, never carried verbatim.
        #expect(!first.contains(oversizedPrefix))
        let evidenceJSON = try #require(first.split(separator: "\n", maxSplits: 1).last)
        #expect(JSONSerialization.isValidJSONObject(
            try JSONSerialization.jsonObject(with: Data(evidenceJSON.utf8))
        ))
    }

    // MARK: - Decoder

    @Test func decoderAcceptsPlainAndFencedJSON() throws {
        let json = """
        {"family":"ubuntu","edition":"Server","architecture":"x86_64",
        "deploymentStyle":"installer","bootModes":["uefiX64"],
        "confidence":0.9,"profileSuggestion":"Use the ubuntu recipe",
        "kernelArguments":["autoinstall"],"evidence":"treeinfo"}
        """
        let verdict = try GemmaEvidenceVerdictDecoder.decode(from: json)
        #expect(verdict.family == .ubuntu)
        #expect(verdict.edition == "Server")
        #expect(verdict.architecture == .x86_64)
        #expect(verdict.deploymentStyle == .installer)
        #expect(verdict.bootModes == [.uefiX64])
        #expect(abs(verdict.confidence - 0.9) < 0.0001)
        #expect(verdict.kernelArguments == ["autoinstall"])

        let fenced = """
        Sure, here is the classification:
        ```json
        {"family":"fedora","architecture":"x86_64","deploymentStyle":"live",
        "bootModes":[],"confidence":0.7,"kernelArguments":[]}
        ```
        """
        let fencedVerdict = try GemmaEvidenceVerdictDecoder.decode(from: fenced)
        #expect(fencedVerdict.family == .fedora)
        #expect(fencedVerdict.confidence == 0.7)
    }

    @Test func decoderRejectsGarbageAndUnknownFamilies() {
        Self.expectGemmaError("invalidModelOutput", {
            if case .invalidModelOutput = $0 { return true }
            return false
        }) {
            _ = try GemmaEvidenceVerdictDecoder.decode(from: "no json here at all")
        }
        Self.expectGemmaError("invalidModelOutput", {
            if case .invalidModelOutput = $0 { return true }
            return false
        }) {
            _ = try GemmaEvidenceVerdictDecoder.decode(
                from: #"{"family":"notAFamily","architecture":"x86_64","confidence":0.5}"#
            )
        }
        Self.expectGemmaError("invalidModelOutput", {
            if case .invalidModelOutput = $0 { return true }
            return false
        }) {
            _ = try GemmaEvidenceVerdictDecoder.decode(
                from: #"{"family":"ubuntu","confidence":0.5}"#
            )
        }
    }

    @Test func decoderToleratesMinimalAndFullSpecJSON() throws {
        let minimal = try GemmaEvidenceVerdictDecoder.decode(
            from: #"{"family":"custom","architecture":"x86_64","bootModes":[],"confidence":0.4}"#
        )
        #expect(minimal.lineage == nil)
        #expect(minimal.editionHints.isEmpty)
        #expect(minimal.bootFramework == .unknown)
        #expect(minimal.transportPreference == .unknown)
        #expect(minimal.iconSuggestion == .unknown)
        #expect(minimal.profileCompatibility == .none)
        #expect(minimal.profileDifferences.isEmpty)
        #expect(minimal.kernelArguments.isEmpty)

        let full = try GemmaEvidenceVerdictDecoder.decode(from: """
        {"family":"custom","lineage":"Arch Linux","vendor":null,"edition":"KDE",
        "editionHints":["CachyOS","archiso"],"architecture":"x86_64",
        "deploymentStyle":"live","bootModes":["uefiX64"],
        "bootFramework":"archISO",
        "bootArtifacts":{"kernelCandidateIndex":0,"initrdCandidateIndices":[0],"confidence":0.99,"evidenceIDs":["ev_volume_label"]},
        "transportPreference":"httpRecommended","iconSuggestion":"arch",
        "subtitle":"Arch-based Linux · x86-64","profileCompatibility":"high",
        "recommendedProfile":"arch-live","profileDifferences":[],
        "confidence":0.99,"profileSuggestion":"Use the arch-live profile",
        "kernelArguments":["ip=dhcp"],"explanation":"CachyOS is an Arch derivative.",
        "evidence":"volume label"}
        """)
        #expect(full.lineage == "Arch Linux")
        #expect(full.edition == "KDE")
        #expect(full.editionHints == ["CachyOS", "archiso"])
        #expect(full.bootFramework == .archISO)
        #expect(full.bootArtifacts?.kernelCandidateIndex == 0)
        #expect(full.bootArtifacts?.initrdCandidateIndices == [0])
        #expect(full.transportPreference == .httpRecommended)
        #expect(full.iconSuggestion == .arch)
        #expect(full.subtitle == "Arch-based Linux · x86-64")
        #expect(full.profileCompatibility == .high)
        #expect(full.recommendedProfile == "arch-live")
        #expect(full.kernelArguments == ["ip=dhcp"])
        #expect(full.explanation == "CachyOS is an Arch derivative.")
    }

    @Test func validatorRequiresCandidateExistenceInTheBundle() {
        let bundle = Self.makeBundle(
            kernelCandidates: ["casper/vmlinuz"],
            initrdCandidates: ["casper/initrd"]
        )
        let raw = GemmaEvidenceVerdict(
            family: .unknown,
            architecture: .unknown,
            bootArtifacts: GemmaBootArtifacts(
                kernelCandidateIndex: 0,
                initrdCandidateIndices: [99], // Out of bounds
                confidence: 0.8,
                evidenceIDs: ["ev_volume_label"]
            ),
            confidence: 0.8
        )
        let validated = GemmaEvidenceVerdictValidator.validate(raw, against: bundle)
        // The kernel candidate index 0 is valid and resolves;
        // the out-of-bounds initrd index 99 is dropped.
        #expect(validated.resolvedKernelCandidate(from: bundle) == "casper/vmlinuz")
        #expect(validated.resolvedInitrdCandidates(from: bundle).isEmpty)
    }

    @Test func failureInterpreterBoundsPromptsAndCapsVerdicts() throws {
        let prompt = GemmaFailureInterpreter.makePrompt(
            stageReached: "kernelHandoff",
            errorDescriptions: [String(repeating: "e", count: 4_000)],
            kernelOutputExcerpt: String(repeating: "k", count: 4_000),
            initrdOutputExcerpt: nil,
            profileDisplayName: "Ubuntu Server 24.04"
        )
        #expect(prompt.count <= GemmaFailureInterpreter.maximumPromptCharacters)
        #expect(prompt.contains("kernelHandoff"))
        #expect(!prompt.contains(String(repeating: "e", count: 4_000)))
        let evidenceJSON = try #require(prompt.split(separator: "\n", maxSplits: 1).last)
        _ = try JSONSerialization.jsonObject(with: Data(evidenceJSON.utf8))

        let verdict = try GemmaFailureInterpreter.decode(from: """
        {"failureClass":"rootfs-not-found",
        "probableCause":"missing live image URL",
        "suggestion":"check rd.live.image / inst.stage2 URL",
        "confidence":0.86,
        "explanation":"The kernel and initrd loaded, but the installer could not locate its root filesystem."}
        """)
        #expect(verdict.failureClass == "rootfs-not-found")
        #expect(verdict.confidence == 0.86)
        #expect(verdict.probableCause?.contains("live image URL") == true)
    }

    // MARK: - Validation

    @Test func validatorClampsConfidenceAndDropsUnsafeKernelArguments() {
        let bundle = Self.makeBundle()
        let raw = GemmaEvidenceVerdict(
            family: .ubuntu,
            architecture: .x86_64,
            deploymentStyle: .installer,
            bootModes: [.legacyBIOS, .uefiX64],
            confidence: 1.7,
            kernelArguments: ["quiet", ";", "&&", "#comment", "ok", String(repeating: "x", count: 2_000)]
        )
        let validated = GemmaEvidenceVerdictValidator.validate(raw, against: bundle)
        #expect(validated.confidence == 1.0)
        #expect(validated.kernelArguments == ["quiet", "ok"])
    }

    @Test func validatorPrunesBootModesAgainstParserFacts() {
        // No BIOS evidence: the legacyBIOS claim must be dropped.
        let bioslessBundle = Self.makeBundle(bios: false, uefi: true)
        let biosClaim = GemmaEvidenceVerdict(
            family: .unknown,
            architecture: .unknown,
            bootModes: [.legacyBIOS],
            confidence: 0.8
        )
        #expect(
            GemmaEvidenceVerdictValidator.validate(biosClaim, against: bioslessBundle).bootModes == []
        )
        // EFI files are parser facts even without an El Torito EFI entry.
        let efiOnlyBundle = Self.makeBundle(bios: true, uefi: false, efiFiles: ["EFI/BOOT/BOOTX64.EFI"])
        let uefiClaim = GemmaEvidenceVerdict(
            family: .unknown,
            architecture: .unknown,
            bootModes: [.uefiX64],
            confidence: 0.8
        )
        #expect(
            GemmaEvidenceVerdictValidator.validate(uefiClaim, against: efiOnlyBundle).bootModes == [.uefiX64]
        )
        // Without either fact, the claim is dropped.
        let noEvidenceBundle = Self.makeBundle(bios: false, uefi: false, efiFiles: [])
        #expect(
            GemmaEvidenceVerdictValidator.validate(uefiClaim, against: noEvidenceBundle).bootModes == []
        )
    }

    @Test func validatorCapsTextFieldsAndSanitizesSuggestion() {
        let bundle = Self.makeBundle()
        let raw = GemmaEvidenceVerdict(
            family: .ubuntu,
            architecture: .x86_64,
            confidence: 0.5,
            profileSuggestion: "line one\nline two\r" + String(repeating: "z", count: 500),
            evidence: String(repeating: "e", count: 500)
        )
        let validated = GemmaEvidenceVerdictValidator.validate(raw, against: bundle)
        #expect(validated.evidence?.count == GemmaEvidenceVerdictValidator.maximumTextLength)
        #expect(validated.profileSuggestion?.contains("\n") == false)
        #expect(validated.profileSuggestion?.contains("\r") == false)
        #expect(validated.profileSuggestion?.count == GemmaEvidenceVerdictValidator.maximumTextLength)
    }

    // MARK: - Tokenizer

    @Test func tokenizerEncodesAndDecodesKnownVocabulary() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("gemma-vocab-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let vocabURL = try Self.writeTokenizerVocabulary(at: directory)
        let tokenizer = try GemmaTokenizer(contentsOf: vocabURL)

        // "the cat is A": no dummy prefix; characters and BPE merges (he, at)
        // produce the piece ids; "A" is a single-char piece preferred over
        // the <0x41> byte fallback.
        let ids = tokenizer.encode("the cat is A")
        #expect(ids == [6, 7, 5, 9, 11, 5, 13, 14, 5, 16])
        #expect(tokenizer.decode(ids) == "the cat is A")

        // Non-ASCII input without a piece falls back to UTF-8 byte pieces.
        let accentIDs = tokenizer.encode("é")
        #expect(accentIDs == [17, 18])
        #expect(tokenizer.decode(accentIDs) == "é")

        // Empty input encodes to nothing.
        #expect(tokenizer.encode("") == [])
        #expect(tokenizer.decode([]) == "")
    }

    @Test func tokenizerRejectsMalformedVocabulary() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("gemma-vocab-bad-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let malformed = directory.appendingPathComponent("gemma-vocab.json")
        try Data("not json".utf8).write(to: malformed)
        Self.expectGemmaError("vocabularyCorrupt", {
            if case .vocabularyCorrupt = $0 { return true }
            return false
        }) {
            _ = try GemmaTokenizer(contentsOf: malformed)
        }

        let empty = directory.appendingPathComponent("gemma-vocab-empty.json")
        try Data(#"{"schemaVersion":1,"unkId":3,"bosId":2,"eosId":1,"pieces":[]}"#.utf8)
            .write(to: empty)
        Self.expectGemmaError("vocabularyCorrupt", {
            if case .vocabularyCorrupt = $0 { return true }
            return false
        }) {
            _ = try GemmaTokenizer(contentsOf: empty)
        }

        let duplicated = directory.appendingPathComponent("gemma-vocab-dup.json")
        try Data("""
        {"schemaVersion":1,"unkId":3,"bosId":2,"eosId":1,"pieces":[
        {"id":0,"piece":"<pad>","score":-10.0},{"id":0,"piece":"x","score":-1.0}]}
        """.utf8).write(to: duplicated)
        Self.expectGemmaError("vocabularyCorrupt", {
            if case .vocabularyCorrupt = $0 { return true }
            return false
        }) {
            _ = try GemmaTokenizer(contentsOf: duplicated)
        }
    }

    // MARK: - Bounded physical inference

    private final class ManualDeadlineCancellation:
        GemmaExecutionDeadlineCancellation,
        Sendable
    {
        private struct State: Sendable {
            var action: (@Sendable () -> Void)?
        }

        private let state: Mutex<State>

        init(action: @escaping @Sendable () -> Void) {
            state = Mutex(State(action: action))
        }

        func cancel() {
            state.withLock { $0.action = nil }
        }

        func fire() {
            let action = state.withLock { state -> (@Sendable () -> Void)? in
                defer { state.action = nil }
                return state.action
            }
            action?()
        }

        var isArmed: Bool {
            state.withLock { $0.action != nil }
        }
    }

    private final class ManualDeadlineClock: GemmaExecutionDeadlineClock, Sendable {
        private struct State: Sendable {
            var deadlines: [ManualDeadlineCancellation] = []
        }

        private let state = Mutex(State())

        func schedule(
            after delay: Duration,
            _ action: @escaping @Sendable () -> Void
        ) -> any GemmaExecutionDeadlineCancellation {
            #expect(delay > .zero)
            let deadline = ManualDeadlineCancellation(action: action)
            state.withLock { $0.deadlines.append(deadline) }
            return deadline
        }

        func fireAll() {
            let deadlines = state.withLock { state -> [ManualDeadlineCancellation] in
                defer { state.deadlines.removeAll() }
                return state.deadlines
            }
            for deadline in deadlines { deadline.fire() }
        }

        var armedCount: Int {
            state.withLock { $0.deadlines.count(where: \.isArmed) }
        }
    }

    private final class BlockingPredictionProbe: @unchecked Sendable {
        private let lock = NSLock()
        private let releaseSemaphore = DispatchSemaphore(value: 0)
        private var releaseWasSignalled = false
        private var physicalStartCount = 0
        private var lateDiscardCount = 0
        private var startWaiters: [CheckedContinuation<Void, Never>] = []
        private var discardWaiters: [CheckedContinuation<Void, Never>] = []

        func runBlockedPrediction() -> String {
            recordPhysicalStart()
            releaseSemaphore.wait()
            return "late-result"
        }

        func recordPhysicalStart() {
            let waiters = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
                physicalStartCount += 1
                defer { startWaiters.removeAll() }
                return startWaiters
            }
            for waiter in waiters { waiter.resume() }
        }

        func recordLateDiscard() {
            let waiters = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
                lateDiscardCount += 1
                defer { discardWaiters.removeAll() }
                return discardWaiters
            }
            for waiter in waiters { waiter.resume() }
        }

        func waitUntilStarted() async {
            await withCheckedContinuation { continuation in
                let alreadyStarted = lock.withLock { () -> Bool in
                    guard physicalStartCount == 0 else { return true }
                    startWaiters.append(continuation)
                    return false
                }
                if alreadyStarted { continuation.resume() }
            }
        }

        func waitUntilLateResultWasDiscarded() async {
            await withCheckedContinuation { continuation in
                let alreadyDiscarded = lock.withLock { () -> Bool in
                    guard lateDiscardCount == 0 else { return true }
                    discardWaiters.append(continuation)
                    return false
                }
                if alreadyDiscarded { continuation.resume() }
            }
        }

        func releaseBlockedPrediction() {
            let shouldSignal = lock.withLock { () -> Bool in
                guard !releaseWasSignalled else { return false }
                releaseWasSignalled = true
                return true
            }
            if shouldSignal { releaseSemaphore.signal() }
        }

        var starts: Int {
            lock.withLock { physicalStartCount }
        }

        var discardedLateResults: Int {
            lock.withLock { lateDiscardCount }
        }
    }

    private final class CompletionHandoffProbe: Sendable {
        private let occupiedState = Mutex<Bool?>(nil)

        func record(physicalSlotWasOccupied: Bool) {
            occupiedState.withLock { $0 = physicalSlotWasOccupied }
        }

        var recordedOccupiedState: Bool? {
            occupiedState.withLock { $0 }
        }
    }

    private final class SuspendedTaskGate: @unchecked Sendable {
        private let lock = NSLock()
        private var isReleased = false
        private var waiter: CheckedContinuation<Void, Never>?

        func wait() async {
            await withCheckedContinuation { continuation in
                let shouldResume = lock.withLock { () -> Bool in
                    guard !isReleased else { return true }
                    precondition(waiter == nil)
                    waiter = continuation
                    return false
                }
                if shouldResume { continuation.resume() }
            }
        }

        func release() {
            let waiter = lock.withLock { () -> CheckedContinuation<Void, Never>? in
                isReleased = true
                defer { self.waiter = nil }
                return self.waiter
            }
            waiter?.resume()
        }
    }

    private final class PhysicalOperationCounter: Sendable {
        private let countState = Mutex(0)

        func recordStart() {
            countState.withLock { $0 += 1 }
        }

        var count: Int {
            countState.withLock { $0 }
        }
    }

    private final class SynchronousAdmissionGate: @unchecked Sendable {
        private let lock = NSLock()
        private let releaseSemaphore = DispatchSemaphore(value: 0)
        private var releaseWasSignalled = false
        private var didEnter = false
        private var entryWaiters: [CheckedContinuation<Void, Never>] = []

        func pause() {
            let waiters = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
                didEnter = true
                defer { entryWaiters.removeAll() }
                return entryWaiters
            }
            for waiter in waiters { waiter.resume() }
            releaseSemaphore.wait()
        }

        func waitUntilEntered() async {
            await withCheckedContinuation { continuation in
                let alreadyEntered = lock.withLock { () -> Bool in
                    guard !didEnter else { return true }
                    entryWaiters.append(continuation)
                    return false
                }
                if alreadyEntered { continuation.resume() }
            }
        }

        func release() {
            let shouldSignal = lock.withLock { () -> Bool in
                guard !releaseWasSignalled else { return false }
                releaseWasSignalled = true
                return true
            }
            if shouldSignal { releaseSemaphore.signal() }
        }
    }

    @Test func blockingPredictionReturnsAtDeadlineAndKeepsPhysicalSlotQuarantined() async throws {
        let clock = ManualDeadlineClock()
        let lane = GemmaQuarantinedExecutionLane(
            label: "test.gemma.blocking-prediction",
            deadlineClock: clock
        )
        let probe = BlockingPredictionProbe()
        defer { probe.releaseBlockedPrediction() }

        let firstPrediction = Task {
            try await lane.perform(
                timeout: .milliseconds(25),
                onLateCompletion: { probe.recordLateDiscard() }
            ) { _ in
                probe.runBlockedPrediction()
            }
        }
        await probe.waitUntilStarted()

        // The injected clock expires while the synchronous prediction remains
        // blocked. The caller returns without waiting for physical completion.
        clock.fireAll()
        await #expect(
            throws: GemmaClassificationError.generationFailed(
                "The Gemma generation exceeded its bounded execution deadline."
            )
        ) {
            _ = try await firstPrediction.value
        }

        // Deadline return does not free physical capacity. This closure must
        // never start while the first framework call remains blocked.
        await #expect(throws: GemmaClassificationError.inferenceCapacityUnavailable) {
            _ = try await lane.perform(timeout: .milliseconds(25)) { _ in
                probe.recordPhysicalStart()
                return "must-not-run"
            }
        }
        #expect(probe.starts == 1)

        probe.releaseBlockedPrediction()
        await probe.waitUntilLateResultWasDiscarded()
        #expect(probe.discardedLateResults == 1)

        // Capacity becomes reusable only after the blocked closure actually
        // exits, and its late value cannot replace this fresh result.
        let freshResult = try await lane.perform(timeout: .milliseconds(25)) { authority in
            try authority.check()
            probe.recordPhysicalStart()
            return "fresh-result"
        }
        #expect(freshResult == "fresh-result")
        #expect(probe.starts == 2)
        #expect(clock.armedCount == 0)
    }

    @Test func completedPredictionReleasesSlotBeforeCallerHandoff() async throws {
        let clock = ManualDeadlineClock()
        let lane = GemmaQuarantinedExecutionLane(
            label: "test.gemma.completion-handoff",
            deadlineClock: clock
        )
        let handoff = CompletionHandoffProbe()

        let firstResult = try await lane.perform(
            timeout: .milliseconds(25),
            onBeforeResultDelivery: {
                handoff.record(
                    physicalSlotWasOccupied: lane.isOccupiedForTesting
                )
                // The physical result already won atomically. Even an injected
                // deadline at the final pre-delivery boundary cannot overtake it.
                clock.fireAll()
            }
        ) { authority in
            try authority.check()
            return "first-result"
        }
        #expect(firstResult == "first-result")
        #expect(handoff.recordedOccupiedState == false)

        // The awakened caller can reuse the lane immediately; there is no
        // post-completion capacityUnavailable window.
        let followUpResult = try await lane.perform(
            timeout: .milliseconds(25)
        ) { authority in
            try authority.check()
            return "follow-up-result"
        }
        #expect(followUpResult == "follow-up-result")
        #expect(clock.armedCount == 0)
    }

    @Test func alreadyCancelledRequestsNeverValidateTimeoutOrPerturbCapacity() async throws {
        let clock = ManualDeadlineClock()
        let lane = GemmaQuarantinedExecutionLane(
            label: "test.gemma.already-cancelled",
            deadlineClock: clock
        )
        let operationCounter = PhysicalOperationCounter()

        let freeGate = SuspendedTaskGate()
        let cancelledWhileFree = Task {
            await freeGate.wait()
            return try await lane.perform(timeout: .zero) { _ in
                operationCounter.recordStart()
                return "must-not-run"
            }
        }
        cancelledWhileFree.cancel()
        freeGate.release()
        await #expect(throws: CancellationError.self) {
            _ = try await cancelledWhileFree.value
        }
        #expect(operationCounter.count == 0)
        #expect(lane.isOccupiedForTesting == false)
        #expect(clock.armedCount == 0)

        let freeReuse = try await lane.perform(timeout: .milliseconds(25)) { authority in
            try authority.check()
            operationCounter.recordStart()
            return "free-reuse"
        }
        #expect(freeReuse == "free-reuse")
        #expect(operationCounter.count == 1)

        let blockingProbe = BlockingPredictionProbe()
        defer { blockingProbe.releaseBlockedPrediction() }
        let occupyingPrediction = Task {
            try await lane.perform(timeout: .milliseconds(25)) { _ in
                blockingProbe.runBlockedPrediction()
            }
        }
        await blockingProbe.waitUntilStarted()
        #expect(lane.isOccupiedForTesting)

        let occupiedGate = SuspendedTaskGate()
        let cancelledWhileOccupied = Task {
            await occupiedGate.wait()
            return try await lane.perform(timeout: .zero) { _ in
                operationCounter.recordStart()
                return "must-not-run"
            }
        }
        cancelledWhileOccupied.cancel()
        occupiedGate.release()
        await #expect(throws: CancellationError.self) {
            _ = try await cancelledWhileOccupied.value
        }
        #expect(operationCounter.count == 1)
        #expect(lane.isOccupiedForTesting)
        #expect(clock.armedCount == 1)

        await #expect(throws: GemmaClassificationError.inferenceCapacityUnavailable) {
            _ = try await lane.perform(timeout: .milliseconds(25)) { _ in
                operationCounter.recordStart()
                return "must-not-run"
            }
        }
        #expect(operationCounter.count == 1)

        blockingProbe.releaseBlockedPrediction()
        #expect(try await occupyingPrediction.value == "late-result")
        #expect(lane.isOccupiedForTesting == false)

        let occupiedReuse = try await lane.perform(timeout: .milliseconds(25)) { authority in
            try authority.check()
            operationCounter.recordStart()
            return "occupied-reuse"
        }
        #expect(occupiedReuse == "occupied-reuse")
        #expect(operationCounter.count == 2)
        #expect(clock.armedCount == 0)
    }

    @Test func cancellationDuringAdmissionWinsAndReleasesAnyReservation() async throws {
        let clock = ManualDeadlineClock()
        let lane = GemmaQuarantinedExecutionLane(
            label: "test.gemma.admission-cancellation-race",
            deadlineClock: clock
        )
        let operationCounter = PhysicalOperationCounter()

        let invalidTimeoutGate = SynchronousAdmissionGate()
        defer { invalidTimeoutGate.release() }
        let cancelledBeforeInvalidTimeout = Task {
            try await lane.perform(
                timeout: .zero,
                onAfterEntryCancellationCheck: { invalidTimeoutGate.pause() }
            ) { _ in
                operationCounter.recordStart()
                return "must-not-run"
            }
        }
        await invalidTimeoutGate.waitUntilEntered()
        cancelledBeforeInvalidTimeout.cancel()
        invalidTimeoutGate.release()
        await #expect(throws: CancellationError.self) {
            _ = try await cancelledBeforeInvalidTimeout.value
        }
        #expect(operationCounter.count == 0)
        #expect(lane.isOccupiedForTesting == false)

        let blockingProbe = BlockingPredictionProbe()
        defer { blockingProbe.releaseBlockedPrediction() }
        let occupyingPrediction = Task {
            try await lane.perform(timeout: .milliseconds(25)) { _ in
                blockingProbe.runBlockedPrediction()
            }
        }
        await blockingProbe.waitUntilStarted()

        let occupiedGate = SynchronousAdmissionGate()
        defer { occupiedGate.release() }
        let cancelledBeforeCapacityFailure = Task {
            try await lane.perform(
                timeout: .milliseconds(25),
                onAfterEntryCancellationCheck: { occupiedGate.pause() }
            ) { _ in
                operationCounter.recordStart()
                return "must-not-run"
            }
        }
        await occupiedGate.waitUntilEntered()
        cancelledBeforeCapacityFailure.cancel()
        occupiedGate.release()
        await #expect(throws: CancellationError.self) {
            _ = try await cancelledBeforeCapacityFailure.value
        }
        #expect(operationCounter.count == 0)
        #expect(lane.isOccupiedForTesting)

        blockingProbe.releaseBlockedPrediction()
        #expect(try await occupyingPrediction.value == "late-result")
        #expect(lane.isOccupiedForTesting == false)

        let reservationGate = SynchronousAdmissionGate()
        defer { reservationGate.release() }
        let cancelledAfterReservation = Task {
            try await lane.perform(
                timeout: .milliseconds(25),
                onAfterReservation: { reservationGate.pause() }
            ) { _ in
                operationCounter.recordStart()
                return "must-not-run"
            }
        }
        await reservationGate.waitUntilEntered()
        #expect(lane.isOccupiedForTesting)
        cancelledAfterReservation.cancel()
        reservationGate.release()
        await #expect(throws: CancellationError.self) {
            _ = try await cancelledAfterReservation.value
        }
        #expect(operationCounter.count == 0)
        #expect(lane.isOccupiedForTesting == false)
        #expect(clock.armedCount == 0)

        let installGate = SynchronousAdmissionGate()
        defer { installGate.release() }
        let cancellationHandoff = CompletionHandoffProbe()
        let cancelledBeforeContinuationInstall = Task {
            try await lane.perform(
                timeout: .milliseconds(25),
                onBeforeResultDelivery: {
                    cancellationHandoff.record(
                        physicalSlotWasOccupied: lane.isOccupiedForTesting
                    )
                },
                onBeforeContinuationInstall: { installGate.pause() }
            ) { _ in
                operationCounter.recordStart()
                return "must-not-run"
            }
        }
        await installGate.waitUntilEntered()
        #expect(lane.isOccupiedForTesting)
        cancelledBeforeContinuationInstall.cancel()
        installGate.release()
        await #expect(throws: CancellationError.self) {
            _ = try await cancelledBeforeContinuationInstall.value
        }
        #expect(operationCounter.count == 0)
        #expect(cancellationHandoff.recordedOccupiedState == false)
        #expect(lane.isOccupiedForTesting == false)
        #expect(clock.armedCount == 0)

        let reusableResult = try await lane.perform(timeout: .milliseconds(25)) { authority in
            try authority.check()
            operationCounter.recordStart()
            return "reusable"
        }
        #expect(reusableResult == "reusable")
        #expect(operationCounter.count == 1)
        #expect(clock.armedCount == 0)
    }

    @Test func quarantinedPredictionCancellationReturnsWithoutReleasingPhysicalSlot() async {
        let clock = ManualDeadlineClock()
        let lane = GemmaQuarantinedExecutionLane(
            label: "test.gemma.cancelled-prediction",
            deadlineClock: clock
        )
        let probe = BlockingPredictionProbe()
        defer { probe.releaseBlockedPrediction() }

        let prediction = Task {
            try await lane.perform(
                timeout: .milliseconds(25),
                onLateCompletion: { probe.recordLateDiscard() }
            ) { _ in
                probe.runBlockedPrediction()
            }
        }
        await probe.waitUntilStarted()
        prediction.cancel()
        await #expect(throws: CancellationError.self) {
            _ = try await prediction.value
        }
        await #expect(throws: GemmaClassificationError.inferenceCapacityUnavailable) {
            _ = try await lane.perform(timeout: .milliseconds(25)) { _ in
                probe.recordPhysicalStart()
                return "must-not-run"
            }
        }
        #expect(probe.starts == 1)
        #expect(clock.armedCount == 0)

        probe.releaseBlockedPrediction()
        await probe.waitUntilLateResultWasDiscarded()
        #expect(probe.discardedLateResults == 1)
    }

    @Test func quarantinedPredictionLanePreservesSuccessAndFailureResults() async throws {
        let clock = ManualDeadlineClock()
        let lane = GemmaQuarantinedExecutionLane(
            label: "test.gemma.result-regressions",
            deadlineClock: clock
        )

        let response = try await lane.perform(timeout: .milliseconds(25)) { authority in
            try authority.check()
            return "success"
        }
        #expect(response == "success")
        #expect(clock.armedCount == 0)

        await #expect(throws: GemmaClassificationError.generationFailed("prediction failed")) {
            _ = try await lane.perform(timeout: .milliseconds(25)) { authority in
                try authority.check()
                throw GemmaClassificationError.generationFailed("prediction failed")
            }
        }
        #expect(clock.armedCount == 0)
    }

    @Test func physicalExecutionOutcomeLinearizesCancellationAtInvocationBoundary() async {
        do {
            let clock = ManualDeadlineClock()
            let lane = GemmaQuarantinedExecutionLane(
                label: "test.gemma.physical-outcome.cancel-before",
                deadlineClock: clock
            )
            let probe = BlockingPredictionProbe()
            let prediction = Task {
                await lane.performWithPhysicalExecution(
                    timeout: .milliseconds(25),
                    onLateCompletion: { probe.recordLateDiscard() }
                ) { authority in
                    let response = probe.runBlockedPrediction()
                    try authority.beginPhysicalInvocation()
                    return response
                }
            }
            await probe.waitUntilStarted()
            prediction.cancel()

            let outcome = await prediction.value
            Self.expectNotInvoked(outcome, reason: .cancelledBeforeStart)
            #expect(lane.isOccupiedForTesting)

            probe.releaseBlockedPrediction()
            await probe.waitUntilLateResultWasDiscarded()
            #expect(!lane.isOccupiedForTesting)
            #expect(probe.discardedLateResults == 1)
            #expect(clock.armedCount == 0)
        }

        do {
            let clock = ManualDeadlineClock()
            let lane = GemmaQuarantinedExecutionLane(
                label: "test.gemma.physical-outcome.cancel-after",
                deadlineClock: clock
            )
            let probe = BlockingPredictionProbe()
            let prediction = Task {
                await lane.performWithPhysicalExecution(
                    timeout: .milliseconds(25),
                    onLateCompletion: { probe.recordLateDiscard() }
                ) { authority in
                    try authority.beginPhysicalInvocation()
                    return probe.runBlockedPrediction()
                }
            }
            await probe.waitUntilStarted()
            prediction.cancel()

            let outcome = await prediction.value
            #expect(outcome.modelWasInvoked)
            guard case .invokedCancelled = outcome else {
                Issue.record("Expected cancellation after physical invocation")
                probe.releaseBlockedPrediction()
                return
            }
            #expect(lane.isOccupiedForTesting)

            probe.releaseBlockedPrediction()
            await probe.waitUntilLateResultWasDiscarded()
            #expect(!lane.isOccupiedForTesting)
            #expect(probe.discardedLateResults == 1)
            #expect(clock.armedCount == 0)
        }
    }

    @Test func physicalExecutionOutcomeDistinguishesFailuresAcrossInvocationBoundary() async {
        let clock = ManualDeadlineClock()
        let lane = GemmaQuarantinedExecutionLane(
            label: "test.gemma.physical-outcome.failures",
            deadlineClock: clock
        )

        let beforeInvocation: GemmaPhysicalExecutionOutcome<String> =
            await lane.performWithPhysicalExecution(timeout: .milliseconds(25)) { _ in
                throw GemmaClassificationError.generationFailed("preflight failed")
            }
        Self.expectNotInvoked(beforeInvocation, reason: .preflightFailed)

        let afterInvocation: GemmaPhysicalExecutionOutcome<String> =
            await lane.performWithPhysicalExecution(timeout: .milliseconds(25)) { authority in
                try authority.beginPhysicalInvocation()
                throw GemmaClassificationError.generationFailed("prediction failed")
            }
        #expect(afterInvocation.modelWasInvoked)
        guard case .invokedFailure(let error) = afterInvocation else {
            Issue.record("Expected failure after physical invocation")
            return
        }
        #expect(
            (error as? GemmaClassificationError)
                == .generationFailed("prediction failed")
        )
        #expect(clock.armedCount == 0)
    }

    @Test func physicalExecutionOutcomeReportsTimeoutTruthOnBothSidesOfInvocation() async {
        do {
            let clock = ManualDeadlineClock()
            let lane = GemmaQuarantinedExecutionLane(
                label: "test.gemma.physical-outcome.timeout-before",
                deadlineClock: clock
            )
            let probe = BlockingPredictionProbe()
            let prediction = Task {
                await lane.performWithPhysicalExecution(
                    timeout: .milliseconds(25),
                    onLateCompletion: { probe.recordLateDiscard() }
                ) { authority in
                    let response = probe.runBlockedPrediction()
                    try authority.beginPhysicalInvocation()
                    return response
                }
            }
            await probe.waitUntilStarted()
            clock.fireAll()

            let outcome = await prediction.value
            Self.expectNotInvoked(outcome, reason: .timedOutBeforeStart)
            #expect(lane.isOccupiedForTesting)

            probe.releaseBlockedPrediction()
            await probe.waitUntilLateResultWasDiscarded()
            #expect(!lane.isOccupiedForTesting)
        }

        do {
            let clock = ManualDeadlineClock()
            let lane = GemmaQuarantinedExecutionLane(
                label: "test.gemma.physical-outcome.timeout-after",
                deadlineClock: clock
            )
            let probe = BlockingPredictionProbe()
            let prediction = Task {
                await lane.performWithPhysicalExecution(
                    timeout: .milliseconds(25),
                    onLateCompletion: { probe.recordLateDiscard() }
                ) { authority in
                    try authority.beginPhysicalInvocation()
                    return probe.runBlockedPrediction()
                }
            }
            await probe.waitUntilStarted()
            clock.fireAll()

            let outcome = await prediction.value
            #expect(outcome.modelWasInvoked)
            guard case .invokedTimedOut = outcome else {
                Issue.record("Expected timeout after physical invocation")
                probe.releaseBlockedPrediction()
                return
            }
            #expect(lane.isOccupiedForTesting)

            probe.releaseBlockedPrediction()
            await probe.waitUntilLateResultWasDiscarded()
            #expect(!lane.isOccupiedForTesting)
        }
    }

    @Test func physicalExecutionOutcomeReportsInvalidDeadlineAndCapacityWithoutInvocation() async {
        let clock = ManualDeadlineClock()
        let lane = GemmaQuarantinedExecutionLane(
            label: "test.gemma.physical-outcome.admission",
            deadlineClock: clock
        )
        let operationCounter = PhysicalOperationCounter()

        let invalidDeadline = await lane.performWithPhysicalExecution(
            timeout: .zero
        ) { authority in
            operationCounter.recordStart()
            try authority.beginPhysicalInvocation()
            return "must-not-run"
        }
        Self.expectNotInvoked(invalidDeadline, reason: .invalidDeadline)
        #expect(operationCounter.count == 0)

        let probe = BlockingPredictionProbe()
        let occupyingPrediction = Task {
            await lane.performWithPhysicalExecution(timeout: .milliseconds(25)) { authority in
                try authority.beginPhysicalInvocation()
                return probe.runBlockedPrediction()
            }
        }
        await probe.waitUntilStarted()

        let denied = await lane.performWithPhysicalExecution(
            timeout: .milliseconds(25)
        ) { authority in
            operationCounter.recordStart()
            try authority.beginPhysicalInvocation()
            return "must-not-run"
        }
        Self.expectNotInvoked(denied, reason: .capacityUnavailable)
        #expect(operationCounter.count == 0)
        #expect(lane.isOccupiedForTesting)

        probe.releaseBlockedPrediction()
        let occupyingOutcome = await occupyingPrediction.value
        #expect(occupyingOutcome.modelWasInvoked)
        guard case .invokedSuccess(let response) = occupyingOutcome else {
            Issue.record("Expected the occupying physical operation to succeed")
            return
        }
        #expect(response == "late-result")
        #expect(!lane.isOccupiedForTesting)
        #expect(clock.armedCount == 0)
    }

    // MARK: - Core ML compatibility

    @Test func landedStatelessModelUsesManifestBoundFullPrefixOrFailsWithRedactedCoreMLCategory() async throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let resourceRoot = repositoryRoot
            .appendingPathComponent("Resources", isDirectory: true)
            .appendingPathComponent("App", isDirectory: true)
        guard let payload = try GemmaModelLocator(resourceRoot: resourceRoot).locate() else {
            Issue.record("The landed Gemma classifier payload is missing")
            return
        }
        let engine = try CoreMLGemmaGenerationEngine(payload: payload)
        do {
            _ = try await engine.generate(prompt: "{}", maxNewTokens: 1)
        } catch let error as GemmaClassificationError {
            guard case .generationFailed(let detail) = error else {
                await engine.unload()
                throw error
            }
            #expect(detail == "The Gemma classifier prediction failed (Core ML prediction failure).")
            #expect(!detail.contains(repositoryRoot.path))
        } catch {
            await engine.unload()
            throw error
        }
        #expect(await engine.isLoadedForTesting)
        await engine.unload()
        #expect(await !engine.isLoadedForTesting)
    }

    // MARK: - Locator

    @Test func locatorVerifiesHashBoundPayload() throws {
        let root = try Self.makeClassifierPayload()
        defer { try? FileManager.default.removeItem(at: root) }
        let payload = try GemmaModelLocator(resourceRoot: root).locate()
        #expect(payload != nil)
        #expect(payload?.modelDirectory.lastPathComponent == "GemmaClassifier.mlmodelc")
        #expect(payload?.vocabURL.lastPathComponent == "gemma-vocab.json")
        #expect(payload?.runtimeContract.generationMode == .statelessFullPrefix)
        #expect(payload?.runtimeContract.maximumSequenceLength == 1024)
        #expect(payload?.identity.source == "test/gemma")
        #expect(payload?.identity.compositeSHA256.count == 64)
    }

    @Test func locatorCachesOneCompleteVerificationForImmutableBundleResources() throws {
        let root = try Self.makeClassifierPayload()
        defer { try? FileManager.default.removeItem(at: root) }
        let locator = GemmaModelLocator(resourceRoot: root)
        let first = try #require(try locator.locate())
        let second = try #require(try locator.locate())
        #expect(first == second)
        #expect(locator.verificationCountForTesting == 1)
        #expect(first.identity.compositeSHA256.count == 64)
        #expect(first.identity.compositeSHA256 == second.identity.compositeSHA256)
    }

    @Test func locatorRejectsTheHistorical2048SequenceLimitAndVocabularyDrift() throws {
        for mutation in ["sequence", "vocabulary"] {
            let root = try Self.makeClassifierPayload()
            defer { try? FileManager.default.removeItem(at: root) }
            let manifestURL = root
                .appendingPathComponent("ThirdParty/gemma-classifier/model-manifest.json")
            var manifest = try #require(
                try JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL))
                    as? [String: Any]
            )
            var runtime = try #require(manifest["runtime"] as? [String: Any])
            if mutation == "sequence" {
                runtime["maximumSequenceLength"] = 2_048
            } else {
                runtime["logitsVocabularySize"] = 18
            }
            manifest["runtime"] = runtime
            try JSONSerialization.data(withJSONObject: manifest).write(to: manifestURL)

            Self.expectGemmaError("integrityFailed", {
                if case .integrityFailed = $0 { return true }
                return false
            }) {
                _ = try GemmaModelLocator(resourceRoot: root).locate()
            }
        }
    }

    @Test func locatorFailsClosedOnTamperAndMissingManifest() throws {
        let corruptRoot = try Self.makeClassifierPayload(corruptVocab: true)
        defer { try? FileManager.default.removeItem(at: corruptRoot) }
        Self.expectGemmaError("integrityFailed", {
            if case .integrityFailed = $0 { return true }
            return false
        }) {
            _ = try GemmaModelLocator(resourceRoot: corruptRoot).locate()
        }

        let missingManifestRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("gemma-payload-\(UUID().uuidString)", isDirectory: true)
        let classifierDirectory = missingManifestRoot
            .appendingPathComponent("ThirdParty", isDirectory: true)
            .appendingPathComponent("gemma-classifier", isDirectory: true)
        try FileManager.default.createDirectory(
            at: classifierDirectory.appendingPathComponent("GemmaClassifier.mlmodelc"),
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: missingManifestRoot) }
        Self.expectGemmaError("integrityFailed", {
            if case .integrityFailed = $0 { return true }
            return false
        }) {
            _ = try GemmaModelLocator(resourceRoot: missingManifestRoot).locate()
        }
    }

    @Test func locatorRejectsUnsafeManifestComponentPaths() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("gemma-payload-\(UUID().uuidString)", isDirectory: true)
        let classifierDirectory = root
            .appendingPathComponent("ThirdParty", isDirectory: true)
            .appendingPathComponent("gemma-classifier", isDirectory: true)
        try FileManager.default.createDirectory(
            at: classifierDirectory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try Self.writeTokenizerVocabulary(at: classifierDirectory)
        let vectorsURL = try Self.writeTokenizerTestVectors(at: classifierDirectory)
        let manifest: [String: Any] = [
            "schemaVersion": 2,
            "components": [
                "classifier": [
                    "path": "../GemmaClassifier.mlmodelc",
                    "treeManifestSHA256": "00",
                ],
                "vocab": [
                    "path": "gemma-vocab.json",
                    "sha256": "00",
                ],
                "testVectors": [
                    "path": vectorsURL.lastPathComponent,
                    "sha256": try GemmaModelLocator.sha256Hex(of: vectorsURL),
                ],
            ],
            "runtime": [
                "generationMode": "statelessFullPrefix",
                "inputFeatureName": "inputIds",
                "outputFeatureName": "logits",
                "inputDataType": "int32",
                "outputDataType": "float16",
                "minimumSequenceLength": 1,
                "maximumSequenceLength": 1024,
                "logitsVocabularySize": 19,
                "promptFraming": Self.fakePromptFraming(),
            ],
            "provenance": ["source": "test/gemma", "revision": "fixture"],
        ]
        let manifestData = try JSONSerialization.data(withJSONObject: manifest)
        try manifestData.write(to: classifierDirectory.appendingPathComponent("model-manifest.json"))
        Self.expectGemmaError("integrityFailed", {
            if case .integrityFailed = $0 { return true }
            return false
        }) {
            _ = try GemmaModelLocator(resourceRoot: root).locate()
        }
    }

    @Test func locatorReturnsNilWhenPayloadIsAbsent() throws {
        let emptyRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("gemma-payload-absent-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: emptyRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: emptyRoot) }
        #expect(try GemmaModelLocator(resourceRoot: emptyRoot).locate() == nil)
    }

    // MARK: - Pipeline

    private final class StubEngineCounter: Sendable {
        private struct State: Sendable {
            var loadCount = 0
            var unloadCount = 0
        }

        private let state = Mutex(State())

        func recordLoad() {
            state.withLock { $0.loadCount += 1 }
        }

        func recordUnload() {
            state.withLock { $0.unloadCount += 1 }
        }

        var loads: Int {
            state.withLock { $0.loadCount }
        }

        var unloads: Int {
            state.withLock { $0.unloadCount }
        }
    }

    private struct StubGemmaEngine: GemmaPhysicalExecutionGenerating {
        let response: @Sendable (String, Int) throws -> String
        let counter: StubEngineCounter

        init(
            response: @escaping @Sendable (String, Int) throws -> String,
            counter: StubEngineCounter
        ) {
            self.response = response
            self.counter = counter
            counter.recordLoad()
        }

        func generate(prompt: String, maxNewTokens: Int) async throws -> String {
            let outcome = await generateWithPhysicalExecution(
                prompt: prompt,
                maxNewTokens: maxNewTokens
            )
            guard let response = try outcome.compatibilityValue() else {
                throw GemmaClassificationError.generationFailed(
                    "The stub Gemma generation abstained."
                )
            }
            return response
        }

        func generateWithPhysicalExecution(
            prompt: String,
            maxNewTokens: Int
        ) async -> GemmaPhysicalExecutionOutcome<String> {
            if Task.isCancelled {
                return .notInvoked(.cancelledBeforeStart, error: CancellationError())
            }
            do {
                return .invokedSuccess(try response(prompt, maxNewTokens))
            } catch is CancellationError {
                return .invokedCancelled
            } catch let error as GemmaClassificationError
                where error == .inferenceCapacityUnavailable {
                return .notInvoked(.capacityUnavailable, error: error)
            } catch {
                return .invokedFailure(error)
            }
        }

        func unload() async {
            counter.recordUnload()
        }
    }

    private struct FixedPhysicalOutcomeGemmaEngine: GemmaPhysicalExecutionGenerating {
        let outcome: GemmaPhysicalExecutionOutcome<String>
        let counter: StubEngineCounter

        init(
            outcome: GemmaPhysicalExecutionOutcome<String>,
            counter: StubEngineCounter
        ) {
            self.outcome = outcome
            self.counter = counter
            counter.recordLoad()
        }

        func generate(prompt: String, maxNewTokens: Int) async throws -> String {
            guard let response = try outcome.compatibilityValue() else {
                throw GemmaClassificationError.generationFailed(
                    "The fixed Gemma generation abstained."
                )
            }
            return response
        }

        func generateWithPhysicalExecution(
            prompt: String,
            maxNewTokens: Int
        ) async -> GemmaPhysicalExecutionOutcome<String> {
            outcome
        }

        func unload() async {
            counter.recordUnload()
        }
    }

    @Test func typedClassifierReportsMissingPreflightDeadlineAndCapacityWithoutInvocation() async throws {
        let emptyRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("gemma-payload-none-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: emptyRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: emptyRoot) }
        let missingCounter = StubEngineCounter()
        let missingClassifier = CoreMLGemmaEvidenceClassifier(
            locator: GemmaModelLocator(resourceRoot: emptyRoot),
            engineFactory: { _ in
                StubGemmaEngine(response: { _, _ in "{}" }, counter: missingCounter)
            }
        )
        let missing = await missingClassifier.classifyWithPhysicalExecution(Self.makeBundle())
        Self.expectNotInvoked(missing, reason: .payloadUnavailable)
        #expect(missingCounter.loads == 0)
        #expect(missingCounter.unloads == 0)

        let root = try Self.makeClassifierPayload()
        defer { try? FileManager.default.removeItem(at: root) }
        let locator = GemmaModelLocator(resourceRoot: root)
        let preflightClassifier = CoreMLGemmaEvidenceClassifier(
            locator: locator,
            engineFactory: { _ in
                throw GemmaClassificationError.generationFailed("factory preflight failed")
            }
        )
        let preflight = await preflightClassifier.classifyWithPhysicalExecution(
            Self.makeBundle()
        )
        Self.expectNotInvoked(preflight, reason: .preflightFailed)

        let invalidDeadlineClassifier = CoreMLGemmaEvidenceClassifier(
            locator: locator,
            engineFactory: { payload in
                try CoreMLGemmaGenerationEngine(
                    payload: payload,
                    maximumGenerationDuration: .zero
                )
            }
        )
        let invalidDeadline = await invalidDeadlineClassifier.classifyWithPhysicalExecution(
            Self.makeBundle()
        )
        Self.expectNotInvoked(invalidDeadline, reason: .invalidDeadline)

        let capacityCounter = StubEngineCounter()
        let capacityClassifier = CoreMLGemmaEvidenceClassifier(
            locator: locator,
            engineFactory: { _ in
                StubGemmaEngine(
                    response: { _, _ in
                        throw GemmaClassificationError.inferenceCapacityUnavailable
                    },
                    counter: capacityCounter
                )
            }
        )
        let capacity = await capacityClassifier.classifyWithPhysicalExecution(Self.makeBundle())
        Self.expectNotInvoked(capacity, reason: .capacityUnavailable)
        #expect(capacityCounter.loads == 1)
        #expect(capacityCounter.unloads == 1)
    }

    @Test func typedClassifierPreservesInvokedSuccessAbstentionAndDecodeFailure() async throws {
        let root = try Self.makeClassifierPayload()
        defer { try? FileManager.default.removeItem(at: root) }
        let locator = GemmaModelLocator(resourceRoot: root)

        let successCounter = StubEngineCounter()
        let successClassifier = CoreMLGemmaEvidenceClassifier(
            locator: locator,
            engineFactory: { _ in
                StubGemmaEngine(
                    response: { _, _ in
                        #"{"family":"ubuntu","architecture":"x86_64","bootModes":["uefiX64"],"confidence":0.91}"#
                    },
                    counter: successCounter
                )
            }
        )
        let success = await successClassifier.classifyWithPhysicalExecution(Self.makeBundle())
        #expect(success.modelWasInvoked)
        guard case .invokedSuccess(let verdict) = success else {
            Issue.record("Expected a physically invoked classification success")
            return
        }
        #expect(verdict.family == .ubuntu)
        #expect(verdict.confidence == 0.91)
        #expect(successCounter.unloads == 1)

        let abstentionCounter = StubEngineCounter()
        let abstainingClassifier = CoreMLGemmaEvidenceClassifier(
            locator: locator,
            engineFactory: { _ in
                FixedPhysicalOutcomeGemmaEngine(
                    outcome: .invokedAbstained,
                    counter: abstentionCounter
                )
            }
        )
        let abstention = await abstainingClassifier.classifyWithPhysicalExecution(
            Self.makeBundle()
        )
        #expect(abstention.modelWasInvoked)
        guard case .invokedAbstained = abstention else {
            Issue.record("Expected a physically invoked abstention")
            return
        }
        #expect(abstentionCounter.unloads == 1)

        let failureCounter = StubEngineCounter()
        let failingClassifier = CoreMLGemmaEvidenceClassifier(
            locator: locator,
            engineFactory: { _ in
                StubGemmaEngine(
                    response: { _, _ in "not a verdict" },
                    counter: failureCounter
                )
            }
        )
        let failure = await failingClassifier.classifyWithPhysicalExecution(Self.makeBundle())
        #expect(failure.modelWasInvoked)
        guard case .invokedFailure(let error) = failure else {
            Issue.record("Expected a post-invocation decoder failure")
            return
        }
        #expect(error is GemmaClassificationError)
        #expect(failureCounter.unloads == 1)
    }

    @Test func classifierRunsPipelineAndUnloadsAfterwards() async throws {
        let root = try Self.makeClassifierPayload()
        defer { try? FileManager.default.removeItem(at: root) }
        let counter = StubEngineCounter()
        let classifier = CoreMLGemmaEvidenceClassifier(
            locator: GemmaModelLocator(resourceRoot: root),
            engineFactory: { payload in
                StubGemmaEngine(
                    response: { prompt, maxNewTokens in
                        #expect(prompt.contains("Classify this ISO evidence"))
                        #expect(maxNewTokens > 0)
                        return #"{"family":"ubuntu","architecture":"x86_64","deploymentStyle":"installer","bootModes":["uefiX64"],"confidence":0.95,"kernelArguments":["autoinstall",";"]}"#
                    },
                    counter: counter
                )
            }
        )
        let verdict = try await classifier.classify(Self.makeBundle())
        #expect(verdict?.family == .ubuntu)
        #expect(verdict?.confidence == 0.95)
        // The unsafe ";" suggestion was dropped by validation.
        #expect(verdict?.kernelArguments == ["autoinstall"])
        #expect(counter.loads == 1)
        #expect(counter.unloads == 1)
    }

    @Test func failureInterpreterRunsPipelineAndDecodes() async throws {
        let root = try Self.makeClassifierPayload()
        defer { try? FileManager.default.removeItem(at: root) }
        let counter = StubEngineCounter()
        let classifier = CoreMLGemmaEvidenceClassifier(
            locator: GemmaModelLocator(resourceRoot: root),
            engineFactory: { payload in
                StubGemmaEngine(
                    response: { prompt, maxNewTokens in
                        #expect(prompt.contains("Interpret this PXE boot failure evidence"))
                        #expect(prompt.contains("initramfs"))
                        #expect(maxNewTokens > 0)
                        return #"{"stage":"initramfs","failureClass":"rootfs-not-found","probableCause":"installer cannot locate live filesystem","suggestion":"verify the live rootfs source","remediations":[{"action":"verifyHTTPRootfsURL","confidence":0.93}],"confidence":0.93,"explanation":"The kernel and initrd were delivered; the live filesystem was not found."}"#
                    },
                    counter: counter
                )
            }
        )
        let verdict = try await classifier.interpretSessionFailure(
            stageReached: "initramfs",
            errorDescriptions: ["could not find rootfs"],
            kernelOutputExcerpt: nil,
            initrdOutputExcerpt: nil,
            profileDisplayName: "Bazzite"
        )
        #expect(verdict?.stage == .initramfs)
        #expect(verdict?.failureClass == "rootfs-not-found")
        #expect(verdict?.probableCause == "installer cannot locate live filesystem")
        #expect(verdict?.remediations.first?.action == .verifyHTTPRootfsURL)
        #expect(verdict?.remediations.first?.confidence == 0.93)
        #expect(verdict?.confidence == 0.93)
        #expect(counter.loads == 1)
        #expect(counter.unloads == 1)
    }

    @Test func failureInterpreterReturnsNilWithoutPayloadAndNeverTouchesTheEngine() async throws {
        let emptyRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("gemma-payload-none-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: emptyRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: emptyRoot) }
        let counter = StubEngineCounter()
        let classifier = CoreMLGemmaEvidenceClassifier(
            locator: GemmaModelLocator(resourceRoot: emptyRoot),
            engineFactory: { _ in
                StubGemmaEngine(response: { _, _ in "{}" }, counter: counter)
            }
        )
        let verdict = try await classifier.interpretSessionFailure(
            stageReached: "dhcp",
            errorDescriptions: ["no offer"],
            kernelOutputExcerpt: nil,
            initrdOutputExcerpt: nil,
            profileDisplayName: nil
        )
        #expect(verdict == nil)
        #expect(counter.loads == 0)
        #expect(counter.unloads == 0)
    }

    @Test func failureInterpreterPropagatesEngineFailures() async throws {
        let root = try Self.makeClassifierPayload()
        defer { try? FileManager.default.removeItem(at: root) }
        let counter = StubEngineCounter()
        let failingClassifier = CoreMLGemmaEvidenceClassifier(
            locator: GemmaModelLocator(resourceRoot: root),
            engineFactory: { _ in
                StubGemmaEngine(
                    response: { _, _ in throw GemmaClassificationError.generationFailed("boom") },
                    counter: counter
                )
            }
        )
        await #expect(throws: GemmaClassificationError.generationFailed("boom")) {
            _ = try await failingClassifier.interpretSessionFailure(
                stageReached: "http",
                errorDescriptions: ["connection reset"],
                kernelOutputExcerpt: nil,
                initrdOutputExcerpt: nil,
                profileDisplayName: nil
            )
        }
    }

    @Test func classifierReturnsNilWithoutPayloadAndNeverTouchesTheEngine() async throws {
        let emptyRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("gemma-payload-none-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: emptyRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: emptyRoot) }
        let counter = StubEngineCounter()
        let classifier = CoreMLGemmaEvidenceClassifier(
            locator: GemmaModelLocator(resourceRoot: emptyRoot),
            engineFactory: { _ in
                StubGemmaEngine(response: { _, _ in "{}" }, counter: counter)
            }
        )
        let verdict = try await classifier.classify(Self.makeBundle())
        #expect(verdict == nil)
        #expect(counter.loads == 0)
        #expect(counter.unloads == 0)
    }

    @Test func classifierPropagatesEngineFailures() async throws {
        let root = try Self.makeClassifierPayload()
        defer { try? FileManager.default.removeItem(at: root) }
        let counter = StubEngineCounter()
        let failingClassifier = CoreMLGemmaEvidenceClassifier(
            locator: GemmaModelLocator(resourceRoot: root),
            engineFactory: { _ in
                StubGemmaEngine(
                    response: { _, _ in throw GemmaClassificationError.generationFailed("boom") },
                    counter: counter
                )
            }
        )
        let failingBundle = Self.makeBundle()
        await #expect(throws: GemmaClassificationError.generationFailed("boom")) {
            _ = try await failingClassifier.classify(failingBundle)
        }
        // The engine is still unloaded on the failure path.
        #expect(counter.unloads == 1)

        let garbageClassifier = CoreMLGemmaEvidenceClassifier(
            locator: GemmaModelLocator(resourceRoot: root),
            engineFactory: { _ in
                StubGemmaEngine(response: { _, _ in "complete nonsense" }, counter: counter)
            }
        )
        await #expect(throws: GemmaClassificationError.self) {
            _ = try await garbageClassifier.classify(failingBundle)
        }
    }

    // MARK: - Adversarial & Trust Boundary Tests

    @Test func adversarialCandidateIndicesAndFakeEvidenceAreRejected() {
        let bundle = Self.makeBundle(
            kernelCandidates: ["/casper/vmlinuz"],
            initrdCandidates: ["/casper/initrd"]
        )

        let maliciousVerdict = GemmaEvidenceVerdict(
            family: .ubuntu,
            architecture: .x86_64,
            bootArtifacts: GemmaBootArtifacts(
                kernelCandidateIndex: 999, // Out of bounds
                initrdCandidateIndices: [-1, 0, 42], // -1 and 42 out of bounds
                confidence: 5.0, // Out of bounds
                evidenceIDs: ["ev_volume_label", "ev_fake_injected_marker"]
            ),
            confidence: -2.0, // Malformed negative confidence
            evidenceIDs: ["ev_filename", "ev_hacked_root"]
        )

        let validated = GemmaEvidenceVerdictValidator.validate(maliciousVerdict, against: bundle)

        // Confidence clamped to finite [0, 1]
        #expect(validated.confidence == 0.0)
        #expect(validated.bootArtifacts?.confidence == 1.0)

        // Out-of-bounds kernel index dropped to nil
        #expect(validated.bootArtifacts?.kernelCandidateIndex == nil)

        // Out-of-bounds initrd indices filtered out, valid index 0 retained
        #expect(validated.bootArtifacts?.initrdCandidateIndices == [0])

        // Fake evidence IDs stripped
        #expect(validated.bootArtifacts?.evidenceIDs == ["ev_volume_label"])
        #expect(validated.evidenceIDs == ["ev_filename"])

        // Host-computed review requirement
        #expect(validated.requiresUserReview == true)
    }

    @Test func capabilitySpecificConfidenceTiersAndRemediationDescriptions() {
        // Subtitle/Icon threshold is 0.75
        #expect(GemmaConfidenceTier.tier(for: 0.78, target: .subtitleAndIcon) == .highConfidence)
        #expect(GemmaConfidenceTier.tier(for: 0.78, target: .recommendedProfile) == .probable)

        // Boot profile threshold is 0.90
        #expect(GemmaConfidenceTier.tier(for: 0.92, target: .recommendedProfile) == .highConfidence)
        #expect(GemmaConfidenceTier.tier(for: 0.88, target: .recommendedProfile) == .probable)
        #expect(GemmaConfidenceTier.tier(for: 0.65, target: .recommendedProfile) == .ambiguous)
        #expect(GemmaConfidenceTier.tier(for: 0.30, target: .recommendedProfile) == .belowThreshold)

        // Non-finite confidence handling
        #expect(GemmaConfidenceTier.tier(for: Double.nan) == .belowThreshold)
        #expect(GemmaConfidenceTier.tier(for: Double.infinity) == .belowThreshold)

        // Remediation descriptions derived from typed enum
        let remediation = GemmaRankedRemediation(action: .verifyHTTPRootfsURL, confidence: 0.95)
        #expect(remediation.description == "Verify that the HTTP root filesystem URL is reachable by the client.")
        #expect(GemmaRemediationAction.reviewSecureBootCompatibility.userFacingDescription.contains("Secure Boot"))
    }
}
