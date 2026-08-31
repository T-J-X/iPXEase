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

    private struct StubGemmaEngine: GemmaGenerationEngine {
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
            try response(prompt, maxNewTokens)
        }

        func unload() async {
            counter.recordUnload()
        }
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
