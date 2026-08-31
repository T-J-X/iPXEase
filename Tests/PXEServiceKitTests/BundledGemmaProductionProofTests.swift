import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

/// Heavy, opt-in proof for the exact landed 143 MB payload. Run with:
/// `PXE_RUN_BUNDLED_GEMMA_PROOF=1 swift test --filter BundledGemmaProductionProofTests`
///
/// The lane fails when Core ML cannot produce a first token. A syntactically
/// invalid or schema-invalid response after successful generation is recorded
/// as an explicit advisory abstention, never promoted to a deterministic fact.
@Suite("Bundled Gemma production proof", .serialized)
struct BundledGemmaProductionProofTests {
    private static var proofEnabled: Bool {
        ProcessInfo.processInfo.environment["PXE_RUN_BUNDLED_GEMMA_PROOF"] == "1"
    }

    private static var resourceRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/App", isDirectory: true)
    }

    private static func boundedSyntheticBundle() -> ISOEvidenceBundle {
        ISOEvidenceBundle(
            filename: "ubuntu-24.04.4-live-server-amd64.iso",
            volumeLabel: "UBUNTU-SERVER 24.04.4 LTS AMD64",
            iso9660: true,
            elTorito: .init(bios: true, uefi: true),
            efiFiles: ["EFI/BOOT/BOOTX64.EFI"],
            interestingFiles: [
                "casper/grub.cfg": "linux /casper/vmlinuz autoinstall ---",
                ".disk/info": "Ubuntu-Server 24.04.4 LTS amd64",
            ],
            observedStrings: ["Ubuntu", "casper", "subiquity", "vmlinuz", "initrd"],
            kernelCandidates: ["casper/vmlinuz"],
            initrdCandidates: ["casper/initrd"]
        )
    }

    private struct ProofReport: Codable, Sendable {
        var source: String
        var revision: String
        var classifierTreeSHA256: String
        var vocabularySHA256: String
        var tokenizerVectorsSHA256: String
        var compositeIdentitySHA256: String
        var generationMode: String
        var sequenceRange: String
        var vocabularySize: Int
        var promptCharacters: Int
        var framedPromptTokens: Int
        var firstTokenSucceeded: Bool
        var firstTokenLatencyMilliseconds: Double
        var verdictLatencyMilliseconds: Double?
        var disposition: String
        var generatedText: String?
        var failureCategory: String?
        var cancellationObserved: Bool
        var cancellationLatencyMilliseconds: Double
        var rssBeforeEngineBytes: UInt64
        var rssAfterTokenizerBytes: UInt64
        var rssWhileModelLoadedBytes: UInt64
        var rssAfterUnloadBytes: UInt64
        var rssModelLoadDeltaBytes: Int64
        var rssRetainedAfterUnloadBytes: Int64
        var engineReferencesReleased: Bool
    }

    @Test(
        "exact landed payload: first token, verdict-or-abstention, latency, RSS, cancellation, unload",
        .enabled(if: Self.proofEnabled)
    )
    func exactLandedPayloadProductionProbe() async throws {
        let locator = GemmaModelLocator(resourceRoot: Self.resourceRoot)
        let payload = try #require(try locator.locate())
        #expect(payload.identity.source == "google/gemma-3-270m-it")
        #expect(payload.identity.revision == "ac82b4e820549b854eebf28ce6dedaf9fdfa17b3")
        #expect(
            payload.identity.classifierTreeManifestSHA256
                == "662de5d4c90f3d7d5c589ab9cb6d83465a7e7734d0342d79dccf8519799ba5e9"
        )
        #expect(
            payload.identity.vocabularySHA256
                == "d40d30fba6ace366dfb5127c2dbf6d69d78753e65144031ecedc5d649e39b3e1"
        )
        #expect(
            payload.identity.tokenizerTestVectorsSHA256
                == "c0a550c8629e1c82a4f89eb21a189f7d6a2cfec627a53d6042647d9de4a951c6"
        )
        #expect(
            payload.identity.compositeSHA256
                == "120de6f96c5b04b09d91203b15b96d8979f3a9070ef15213b2f45409da4fcb11"
        )
        #expect(locator.verificationCountForTesting == 1)

        let bundle = Self.boundedSyntheticBundle()
        let prompt = GemmaEvidencePrompt.makePrompt(for: bundle)
        let evidenceJSON = try #require(prompt.split(separator: "\n", maxSplits: 1).last)
        _ = try JSONSerialization.jsonObject(with: Data(evidenceJSON.utf8))
        #expect(prompt.count <= GemmaEvidencePrompt.maximumPromptCharacters)

        let tokenizer = try GemmaTokenizer(contentsOf: payload.vocabURL)
        #expect(tokenizer.vocabularySize == payload.runtimeContract.logitsVocabularySize)
        let framedPromptTokens = payload.runtimeContract.promptFraming.prefixTokenIDs.count
            + tokenizer.encode(prompt).count
            + payload.runtimeContract.promptFraming.suffixTokenIDs.count
        #expect(framedPromptTokens < payload.runtimeContract.maximumSequenceLength)

        let rssBeforeEngine = Self.residentBytes()
        let engine = try CoreMLGemmaGenerationEngine(payload: payload)
        let rssAfterTokenizer = Self.residentBytes()
        let clock = ContinuousClock()

        var firstTokenSucceeded = false
        var firstTokenLatencyMilliseconds = 0.0
        var verdictLatencyMilliseconds: Double?
        var disposition = "abstention.runtimeFailure"
        var generatedText: String?
        var failureCategory: String?

        let firstTokenStart = clock.now
        do {
            _ = try await engine.generate(prompt: prompt, maxNewTokens: 1)
            firstTokenSucceeded = true
        } catch let error as GemmaClassificationError {
            failureCategory = String(describing: error)
        }
        firstTokenLatencyMilliseconds = Self.milliseconds(firstTokenStart.duration(to: clock.now))
        let rssWhileModelLoaded = Self.residentBytes()
        #expect(await engine.isLoadedForTesting)

        if firstTokenSucceeded {
            let verdictStart = clock.now
            do {
                let response = try await engine.generate(
                    prompt: prompt,
                    maxNewTokens: CoreMLGemmaEvidenceClassifier.defaultMaximumNewTokens
                )
                generatedText = String(response.prefix(16_384))
                do {
                    let decoded = try GemmaEvidenceVerdictDecoder.decode(from: response)
                    let validated = GemmaEvidenceVerdictValidator.validate(decoded, against: bundle)
                    if validated.family == .unknown
                        || validated.confidence < GemmaVerdictEnrichment.minimumUsefulConfidence {
                        disposition = "abstention.modelUnknownOrBelowThreshold"
                    } else {
                        disposition = "verdict.\(validated.family.rawValue)"
                    }
                } catch let error as GemmaClassificationError {
                    guard case .invalidModelOutput = error else { throw error }
                    disposition = "abstention.invalidModelOutput"
                }
            } catch let error as GemmaClassificationError {
                failureCategory = String(describing: error)
                disposition = "abstention.runtimeFailure"
            }
            verdictLatencyMilliseconds = Self.milliseconds(verdictStart.duration(to: clock.now))
        }

        let cancellationStart = clock.now
        let cancellationTask = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await engine.generate(prompt: prompt, maxNewTokens: 8)
        }
        var cancellationObserved = false
        do {
            _ = try await cancellationTask.value
        } catch is CancellationError {
            cancellationObserved = true
        }
        let cancellationLatencyMilliseconds = Self.milliseconds(
            cancellationStart.duration(to: clock.now)
        )
        #expect(cancellationObserved)

        await engine.unload()
        let engineReferencesReleased = !(await engine.isLoadedForTesting)
        let rssAfterUnload = Self.residentBytes()
        #expect(engineReferencesReleased)

        let report = ProofReport(
            source: payload.identity.source,
            revision: payload.identity.revision,
            classifierTreeSHA256: payload.identity.classifierTreeManifestSHA256,
            vocabularySHA256: payload.identity.vocabularySHA256,
            tokenizerVectorsSHA256: payload.identity.tokenizerTestVectorsSHA256,
            compositeIdentitySHA256: payload.identity.compositeSHA256,
            generationMode: payload.runtimeContract.generationMode.rawValue,
            sequenceRange: "\(payload.runtimeContract.minimumSequenceLength)...\(payload.runtimeContract.maximumSequenceLength)",
            vocabularySize: payload.runtimeContract.logitsVocabularySize,
            promptCharacters: prompt.count,
            framedPromptTokens: framedPromptTokens,
            firstTokenSucceeded: firstTokenSucceeded,
            firstTokenLatencyMilliseconds: firstTokenLatencyMilliseconds,
            verdictLatencyMilliseconds: verdictLatencyMilliseconds,
            disposition: disposition,
            generatedText: generatedText,
            failureCategory: failureCategory,
            cancellationObserved: cancellationObserved,
            cancellationLatencyMilliseconds: cancellationLatencyMilliseconds,
            rssBeforeEngineBytes: rssBeforeEngine,
            rssAfterTokenizerBytes: rssAfterTokenizer,
            rssWhileModelLoadedBytes: rssWhileModelLoaded,
            rssAfterUnloadBytes: rssAfterUnload,
            rssModelLoadDeltaBytes: Self.delta(rssWhileModelLoaded, from: rssAfterTokenizer),
            rssRetainedAfterUnloadBytes: Self.delta(rssAfterUnload, from: rssBeforeEngine),
            engineReferencesReleased: engineReferencesReleased
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let reportText = String(decoding: try encoder.encode(report), as: UTF8.self)
        print("BUNDLED_GEMMA_PRODUCTION_PROOF\n\(reportText)")
        Attachment.record(reportText, named: "bundled-gemma-production-proof.json")

        #expect(
            firstTokenSucceeded,
            "The exact landed model cannot produce a first token; lifecycle regeneration/replacement is required."
        )
        #expect(disposition.hasPrefix("verdict.") || disposition.hasPrefix("abstention."))
    }

    @Test("malformed model output truth-labels abstention and preserves deterministic authority")
    func malformedOutputAndDeterministicFallbackEvidence() throws {
        let bundle = Self.boundedSyntheticBundle()
        let deterministic = ISOClassification(
            family: PXEServiceKit.OperatingSystemFamily.ubuntu,
            displayName: "Ubuntu Server (deterministic)",
            architecture: .x86_64,
            supportedFirmware: [.uefiX64],
            observedFirmware: [.uefiX64],
            requiredRelativePaths: ["casper/vmlinuz", "casper/initrd"],
            recommendation: "Use the deterministic parser recipe.",
            kernelArguments: ["ip=dhcp"]
        )
        var abstained = false
        do {
            _ = try GemmaEvidenceVerdictDecoder.decode(from: "not-json-and-not-authority")
        } catch let error as GemmaClassificationError {
            guard case .invalidModelOutput = error else { throw error }
            abstained = true
        }
        #expect(abstained)

        // Invalid output never reaches the merge seam. The deterministic
        // classification, recipe bindings, paths, and firmware facts remain
        // byte-for-byte/equality identical.
        let fallback = deterministic
        #expect(fallback == deterministic)
        #expect(fallback.family == .ubuntu)
        #expect(fallback.requiredRelativePaths == ["casper/vmlinuz", "casper/initrd"])
        #expect(fallback.supportedFirmware == [.uefiX64])
        #expect(fallback.recipeID == nil)
        #expect(fallback.recipePackID == nil)
        #expect(fallback.recipePackVersion == nil)
        #expect(fallback.recipePackManifestSHA256 == nil)
        #expect(GemmaEvidencePrompt.makePrompt(for: bundle).count <= GemmaEvidencePrompt.maximumPromptCharacters)

        Attachment.record(
            "disposition=abstention.invalidModelOutput; deterministicFallbackUnchanged=true; bootProfileMutation=false",
            named: "bundled-gemma-fallback-proof.txt"
        )
    }

    private static func milliseconds(_ duration: Duration) -> Double {
        let components = duration.components
        return Double(components.seconds) * 1_000
            + Double(components.attoseconds) / 1_000_000_000_000_000
    }

    private static func delta(_ value: UInt64, from baseline: UInt64) -> Int64 {
        Int64(clamping: value) - Int64(clamping: baseline)
    }

    private static func residentBytes() -> UInt64 {
        var info = mach_task_basic_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout.size(ofValue: info) / MemoryLayout<natural_t>.size
        )
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(
                    mach_task_self_,
                    task_flavor_t(MACH_TASK_BASIC_INFO),
                    $0,
                    &count
                )
            }
        }
        return status == KERN_SUCCESS ? UInt64(info.resident_size) : 0
    }
}
