import CoreML
import CryptoKit
import Foundation
import PXECore
import Synchronization

// MARK: - Errors

public enum GemmaClassificationError: Error, Equatable, Sendable {
    case integrityFailed(String)
    case invalidModelOutput(String)
    case generationFailed(String)
    case vocabularyCorrupt(String)
}

// MARK: - Facade protocol

/// The on-device evidence tier (design 13c/13d). The deterministic classifier
/// stays the authority; this protocol only refines edge cases from the
/// evidence bundle and never grants publication eligibility by itself.
public protocol GemmaEvidenceClassifying: Sendable {
    /// Returns a validated verdict, or nil when the bundled model is absent
    /// (the deterministic-only tier; callers proceed without enrichment).
    func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict?

    /// Interprets PXE boot-failure evidence into a structured verdict, or nil
    /// when the bundled model is absent (deterministic-only tier). The input
    /// is bounded by `GemmaFailureInterpreter`; the output never changes
    /// session authority — it is a presentation-only diagnosis.
    func interpretSessionFailure(
        stageReached: String?,
        errorDescriptions: [String],
        kernelOutputExcerpt: String?,
        initrdOutputExcerpt: String?,
        profileDisplayName: String?
    ) async throws -> GemmaFailureVerdict?

    /// Stable composite SHA-256 of the verified model tree, vocabulary,
    /// tokenizer vectors/framing, provenance, and scanner/prompt/policy ABI.
    /// Enrichment caches key on it so any executable payload change invalidates
    /// cached verdicts. Nil disables caching (absent payload or a test double).
    var modelIdentity: String? { get }
}

public extension GemmaEvidenceClassifying {
    var modelIdentity: String? { nil }

    func interpretSessionFailure(
        stageReached: String?,
        errorDescriptions: [String],
        kernelOutputExcerpt: String?,
        initrdOutputExcerpt: String?,
        profileDisplayName: String?
    ) async throws -> GemmaFailureVerdict? {
        nil
    }
}

// MARK: - Prompt

/// Builds the bounded, deterministic prompt handed to the model. The prompt is
/// the evidence bundle serialized as JSON with hard caps: long file prefixes
/// and token lists are truncated first, so the whole transform stays in the
/// ~50-150 token budget (design 13c).
public enum GemmaEvidencePrompt {
    public static let maximumPromptCharacters = 640
    public static let maximumFilenameCharacters = 64
    public static let maximumVolumeLabelCharacters = 48
    public static let maximumInterestingFileCharacters = 160
    public static let maximumInterestingFilesBudget = 480
    public static let maximumObservedStringCount = 32
    public static let maximumObservedStringLength = 48
    public static let maximumEFIFileCount = 8

    static let instruction = "Classify this ISO evidence. Reply with one JSON object only: "
        + "{family,lineage,vendor,edition,editionHints,architecture,deploymentStyle,"
        + "bootModes,bootFramework,bootArtifacts{kernelCandidateIndex,initrdCandidateIndices},"
        + "subtitle,profileCompatibility,recommendedProfile,transportPreference,confidence,"
        + "profileSuggestion,kernelArguments,explanation,evidence,evidenceIDs}\n"

    public static func makePrompt(for bundle: ISOEvidenceBundle) -> String {
        var interesting: [(path: String, prefix: String)] = []
        var remainingBudget = maximumInterestingFilesBudget
        for path in bundle.interestingFiles.keys.sorted() {
            guard remainingBudget > 0 else { break }
            let prefix = bundle.interestingFiles[path] ?? ""
            let capped = String(prefix.prefix(min(prefix.count, maximumInterestingFileCharacters)))
            let value = String(capped.prefix(remainingBudget))
            interesting.append((path, value))
            remainingBudget -= value.count
        }

        var observed: [String] = []
        var seen = Set<String>()
        for token in bundle.observedStrings where observed.count < maximumObservedStringCount {
            let capped = String(token.prefix(maximumObservedStringLength))
            guard seen.insert(capped).inserted else { continue }
            observed.append(capped)
        }

        // Keep the instruction and JSON object structurally complete. Evidence
        // is admitted only at field/array-element boundaries; the old raw
        // prefix cut could hand the model malformed JSON and erase the schema
        // boundary it was meant to follow.
        var filename = String(bundle.filename.prefix(maximumFilenameCharacters))
        var volumeLabel = String(bundle.volumeLabel.prefix(maximumVolumeLabelCharacters))
        func criticalFields() -> [String] {
            [
                "\"volumeLabel\":" + jsonString(volumeLabel),
                "\"filename\":" + jsonString(filename),
                "\"elTorito\":{\"bios\":\(bundle.elTorito.bios),\"uefi\":\(bundle.elTorito.uefi)}",
                "\"iso9660\":\(bundle.iso9660)",
            ]
        }
        func render(_ fields: [String]) -> String {
            instruction + "{" + fields.joined(separator: ",") + "}"
        }

        var fields = criticalFields()
        while render(fields).count > maximumPromptCharacters,
              !filename.isEmpty || !volumeLabel.isEmpty {
            if filename.count >= volumeLabel.count, !filename.isEmpty {
                filename.removeLast()
            } else if !volumeLabel.isEmpty {
                volumeLabel.removeLast()
            }
            fields = criticalFields()
        }

        func appendArrayField(name: String, encodedValues: [String]) {
            var accepted: [String] = []
            for value in encodedValues {
                let candidateValues = accepted + [value]
                let candidate = "\"\(name)\":[" + candidateValues.joined(separator: ",") + "]"
                guard render(fields + [candidate]).count <= maximumPromptCharacters else { break }
                accepted = candidateValues
            }
            guard !accepted.isEmpty else { return }
            fields.append("\"\(name)\":[" + accepted.joined(separator: ",") + "]")
        }

        appendArrayField(
            name: "efiFiles",
            encodedValues: Array(bundle.efiFiles.prefix(maximumEFIFileCount)).map {
                jsonString(String($0.prefix(96)))
            }
        )
        appendArrayField(
            name: "kernelCandidates",
            encodedValues: Array(bundle.kernelCandidates.prefix(8)).map {
                jsonString(String($0.prefix(96)))
            }
        )
        appendArrayField(
            name: "initrdCandidates",
            encodedValues: Array(bundle.initrdCandidates.prefix(8)).map {
                jsonString(String($0.prefix(96)))
            }
        )
        appendArrayField(
            name: "interestingFiles",
            encodedValues: interesting.map {
                "{\"path\":" + jsonString(String($0.path.prefix(96)))
                    + ",\"prefix\":" + jsonString($0.prefix) + "}"
            }
        )
        appendArrayField(name: "observedStrings", encodedValues: observed.map(jsonString))
        return render(fields)
    }

    /// Minimal JSON string escaping for the prompt fields. Every field is
    /// parser-produced and already bounded; this only guarantees the output
    /// remains a single-line, well-formed JSON object.
    private static func jsonString(_ text: String) -> String {
        var result = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            default:
                if scalar.value < 0x20 {
                    result += String(format: "\\u%04x", scalar.value)
                } else {
                    result.unicodeScalars.append(scalar)
                }
            }
        }
        result += "\""
        return result
    }
}

// MARK: - Decoder

/// Strictly decodes the model's text output into the 13c verdict spec. The
/// model is not trusted: malformed JSON, an unknown family, or missing
/// required fields are errors, never a guessed verdict.
public enum GemmaEvidenceVerdictDecoder {
    public static func decode(from text: String) throws -> GemmaEvidenceVerdict {
        var candidate = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if candidate.hasPrefix("```") {
            if let firstNewline = candidate.firstIndex(of: "\n") {
                candidate = String(candidate[candidate.index(after: firstNewline)...])
            }
        }
        if candidate.hasSuffix("```") {
            candidate = String(candidate.dropLast(3))
        }
        guard let firstBrace = candidate.firstIndex(of: "{"),
              let lastBrace = candidate.lastIndex(of: "}"),
              firstBrace <= lastBrace else {
            throw GemmaClassificationError.invalidModelOutput(
                "The model response contains no JSON object."
            )
        }
        let objectText = String(candidate[firstBrace...lastBrace])
        guard let data = objectText.data(using: .utf8) else {
            throw GemmaClassificationError.invalidModelOutput(
                "The model response is not valid UTF-8."
            )
        }
        do {
            return try JSONDecoder().decode(GemmaEvidenceVerdict.self, from: data)
        } catch {
            throw GemmaClassificationError.invalidModelOutput(
                "The model response JSON does not decode: \(error.localizedDescription)"
            )
        }
    }
}

// MARK: - Validation

/// The deterministic rules the model can never bypass (design 13c): kernel
/// arguments must be safe renderable tokens, and boot modes must be supported
/// by the parser's observed firmware facts (El Torito / EFI files). Invalid
/// suggestions are dropped or clamped, never upgraded.
public enum GemmaEvidenceVerdictValidator {
    public static let maximumTextLength = 256

    public static func validate(
        _ verdict: GemmaEvidenceVerdict,
        against bundle: ISOEvidenceBundle
    ) -> GemmaEvidenceVerdict {
        var result = verdict
        let rawConfidence = result.confidence.isFinite ? result.confidence : 0.0
        result.confidence = min(max(rawConfidence, 0.0), 1.0)
        result.kernelArguments = verdict.kernelArguments.filter {
            IPXEScriptRenderer.isSafeKernelArgument($0)
        }
        var bootModes = result.bootModes
        if bootModes.contains(.legacyBIOS), !bundle.elTorito.bios {
            bootModes.remove(.legacyBIOS)
        }
        if bootModes.contains(.uefiX64), !(bundle.elTorito.uefi || !bundle.efiFiles.isEmpty) {
            bootModes.remove(.uefiX64)
        }
        result.bootModes = bootModes

        // Candidate indices must be strictly within bounds of deterministic candidate lists
        if var artifacts = result.bootArtifacts {
            if let kIndex = artifacts.kernelCandidateIndex, !bundle.kernelCandidates.indices.contains(kIndex) {
                artifacts.kernelCandidateIndex = nil
            }
            artifacts.initrdCandidateIndices = Array(Set(artifacts.initrdCandidateIndices)).filter {
                bundle.initrdCandidates.indices.contains($0)
            }.sorted()
            artifacts.evidenceIDs = artifacts.evidenceIDs.filter {
                bundle.validEvidenceIDs.contains($0)
            }
            let rawArtifactConf = artifacts.confidence.isFinite ? artifacts.confidence : 0.0
            artifacts.confidence = min(max(rawArtifactConf, 0.0), 1.0)
            result.bootArtifacts = artifacts
        }

        result.evidenceIDs = result.evidenceIDs.filter { bundle.validEvidenceIDs.contains($0) }
        result.edition = capped(verdict.edition)
        result.evidence = capped(verdict.evidence)
        result.lineage = capped(verdict.lineage)
        result.vendor = capped(verdict.vendor)
        result.subtitle = capped(verdict.subtitle)
        result.recommendedProfile = capped(verdict.recommendedProfile)
        result.explanation = capped(verdict.explanation, limit: 1_024)
        result.secureBootExplanation = capped(verdict.secureBootExplanation, limit: 512)
        result.clientCompatibilityExplanation = capped(verdict.clientCompatibilityExplanation, limit: 512)
        result.wimMetadataSummary = capped(verdict.wimMetadataSummary, limit: 256)
        result.relatedImageGroupID = capped(verdict.relatedImageGroupID, limit: 64)
        result.editionHints = Array(verdict.editionHints.prefix(8)).map {
            String($0.prefix(maximumTextLength))
        }
        result.profileDifferences = Array(verdict.profileDifferences.prefix(16)).map {
            String($0.prefix(maximumTextLength))
        }
        result.profileSuggestion = capped(verdict.profileSuggestion)?
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
        return result
    }

    private static func capped(_ text: String?, limit: Int = maximumTextLength) -> String? {
        guard let text else { return nil }
        return String(text.prefix(limit))
    }
}

/// Boot-failure evidence prompt + decoder (design 13c troubleshooting tier).
/// The input is the bounded client-session failure summary: the stage the
/// boot reached, the error messages, and the kernel/initrd output excerpts.
/// The verdict never changes boot decisions.
public enum GemmaFailureInterpreter {
    public static let maximumPromptCharacters = 1_280
    public static let maximumFailureClassLength = 160
    public static let maximumExplanationLength = 2_048

    public static func makePrompt(
        stageReached: String?,
        errorDescriptions: [String],
        kernelOutputExcerpt: String?,
        initrdOutputExcerpt: String?,
        profileDisplayName: String?
    ) -> String {
        let instruction = "Interpret this PXE boot failure evidence. Reply with one JSON "
            + "object only: {failureClass,probableCause,suggestion,confidence,explanation}\n"
        func render(_ fields: [String]) -> String {
            instruction + "{" + fields.joined(separator: ",") + "}"
        }
        var fields = [
            "\"stageReached\":" + quote(String((stageReached ?? "").prefix(80))),
            "\"profileDisplayName\":" + quote(String((profileDisplayName ?? "").prefix(120))),
        ]
        func appendIfBounded(_ field: String) {
            guard render(fields + [field]).count <= maximumPromptCharacters else { return }
            fields.append(field)
        }
        appendIfBounded(
            "\"errorDescriptions\":[" + errorDescriptions.prefix(8)
                .map { quote(String($0.prefix(256))) }
                .joined(separator: ",") + "]"
        )
        appendIfBounded(
            "\"kernelOutputExcerpt\":" + quote(String((kernelOutputExcerpt ?? "").prefix(512)))
        )
        appendIfBounded(
            "\"initrdOutputExcerpt\":" + quote(String((initrdOutputExcerpt ?? "").prefix(512)))
        )
        return render(fields)
    }

    public static func decode(from text: String) throws -> GemmaFailureVerdict {
        var candidate = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if candidate.hasPrefix("```") {
            if let firstNewline = candidate.firstIndex(of: "\n") {
                candidate = String(candidate[candidate.index(after: firstNewline)...])
            }
        }
        if candidate.hasSuffix("```") {
            candidate = String(candidate.dropLast(3))
        }
        guard let firstBrace = candidate.firstIndex(of: "{"),
              let lastBrace = candidate.lastIndex(of: "}"),
              firstBrace <= lastBrace,
              let data = String(candidate[firstBrace...lastBrace]).data(using: .utf8) else {
            throw GemmaClassificationError.invalidModelOutput(
                "The failure-interpretation response contains no JSON object."
            )
        }
        do {
            var verdict = try JSONDecoder().decode(GemmaFailureVerdict.self, from: data)
            verdict.confidence = min(max(verdict.confidence, 0), 1)
            verdict.failureClass = verdict.failureClass.map {
                String($0.prefix(maximumFailureClassLength))
            }
            verdict.probableCause = verdict.probableCause.map {
                String($0.prefix(maximumExplanationLength))
            }
            verdict.suggestion = verdict.suggestion.map {
                String($0.prefix(maximumExplanationLength))
            }
            verdict.explanation = verdict.explanation.map {
                String($0.prefix(maximumExplanationLength))
            }
            return verdict
        } catch {
            throw GemmaClassificationError.invalidModelOutput(
                "The failure-interpretation JSON does not decode."
            )
        }
    }

    private static func quote(_ text: String) -> String {
        var result = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            default:
                if scalar.value < 0x20 {
                    result += String(format: "\\u%04x", scalar.value)
                } else {
                    result.unicodeScalars.append(scalar)
                }
            }
        }
        result += "\""
        return result
    }
}

// MARK: - Model payload and locator

public enum GemmaGenerationMode: String, Codable, Sendable, Equatable {
    /// The converter emits the complete causal prefix on every prediction
    /// (`use_cache=False`). No Core ML state is present or constructed.
    case statelessFullPrefix
}

public enum GemmaPromptFormat: String, Codable, Sendable, Equatable {
    case gemma3InstructionTurn
}

public enum GemmaTensorDataType: String, Codable, Sendable, Equatable {
    case int32
    case float16
}

public struct GemmaPromptFramingContract: Codable, Sendable, Equatable {
    public let format: GemmaPromptFormat
    public let prefixTokenIDs: [Int]
    public let suffixTokenIDs: [Int]
    public let stopTokenIDs: [Int]

    public init(
        format: GemmaPromptFormat,
        prefixTokenIDs: [Int],
        suffixTokenIDs: [Int],
        stopTokenIDs: [Int]
    ) {
        self.format = format
        self.prefixTokenIDs = prefixTokenIDs
        self.suffixTokenIDs = suffixTokenIDs
        self.stopTokenIDs = stopTokenIDs
    }
}

/// Converter-emitted ABI for the exact compiled model. Runtime behavior is
/// selected from this hash-bound contract rather than inferred from a model
/// filename or from historical stateful-LLM assumptions.
public struct GemmaRuntimeContract: Codable, Sendable, Equatable {
    public let generationMode: GemmaGenerationMode
    public let inputFeatureName: String
    public let outputFeatureName: String
    public let inputDataType: GemmaTensorDataType
    public let outputDataType: GemmaTensorDataType
    public let minimumSequenceLength: Int
    public let maximumSequenceLength: Int
    public let logitsVocabularySize: Int
    public let promptFraming: GemmaPromptFramingContract

    public init(
        generationMode: GemmaGenerationMode,
        inputFeatureName: String,
        outputFeatureName: String,
        inputDataType: GemmaTensorDataType,
        outputDataType: GemmaTensorDataType,
        minimumSequenceLength: Int,
        maximumSequenceLength: Int,
        logitsVocabularySize: Int,
        promptFraming: GemmaPromptFramingContract
    ) {
        self.generationMode = generationMode
        self.inputFeatureName = inputFeatureName
        self.outputFeatureName = outputFeatureName
        self.inputDataType = inputDataType
        self.outputDataType = outputDataType
        self.minimumSequenceLength = minimumSequenceLength
        self.maximumSequenceLength = maximumSequenceLength
        self.logitsVocabularySize = logitsVocabularySize
        self.promptFraming = promptFraming
    }
}

public struct GemmaModelIdentity: Sendable, Equatable {
    public let source: String
    public let revision: String
    public let classifierTreeManifestSHA256: String
    public let vocabularySHA256: String
    public let tokenizerTestVectorsSHA256: String
    public let compositeSHA256: String

    public init(
        source: String,
        revision: String,
        classifierTreeManifestSHA256: String,
        vocabularySHA256: String,
        tokenizerTestVectorsSHA256: String,
        compositeSHA256: String
    ) {
        self.source = source
        self.revision = revision
        self.classifierTreeManifestSHA256 = classifierTreeManifestSHA256
        self.vocabularySHA256 = vocabularySHA256
        self.tokenizerTestVectorsSHA256 = tokenizerTestVectorsSHA256
        self.compositeSHA256 = compositeSHA256
    }
}

public struct GemmaModelPayload: Sendable, Equatable {
    public let modelDirectory: URL
    public let vocabURL: URL
    public let tokenizerTestVectorsURL: URL
    public let runtimeContract: GemmaRuntimeContract
    public let identity: GemmaModelIdentity

    public init(
        modelDirectory: URL,
        vocabURL: URL,
        tokenizerTestVectorsURL: URL,
        runtimeContract: GemmaRuntimeContract,
        identity: GemmaModelIdentity
    ) {
        self.modelDirectory = modelDirectory
        self.vocabURL = vocabURL
        self.tokenizerTestVectorsURL = tokenizerTestVectorsURL
        self.runtimeContract = runtimeContract
        self.identity = identity
    }
}

/// Resolves the bundled classifier payload inside the app's Resources
/// (`ThirdParty/gemma-classifier/`). The payload is hash-bound by the
/// conversion-script `model-manifest.json` and verified here before use;
/// anything absent or mismatched fails closed.
public struct GemmaModelLocator: Sendable {
    private let resourceRoot: @Sendable () -> URL?
    private let verificationCache: VerificationCache

    /// App-bundle resources are immutable for the lifetime of a running,
    /// code-signed process. Cache the first complete verification result so
    /// status/modelIdentity/classification lookups do not repeatedly hash the
    /// 143 MB compiled tree. Tests construct a fresh locator per mutable
    /// fixture, preserving tamper coverage without a production invalidation
    /// path that could weaken the signed-resource assumption.
    private final class VerificationCache: Sendable {
        private enum Resolution: Sendable {
            case success(GemmaModelPayload?)
            case failure(GemmaClassificationError)
        }

        private struct State: Sendable {
            var resolution: Resolution?
            var completedVerificationCount = 0
        }

        private let state = Mutex(State())

        func resolve(
            _ body: () throws -> GemmaModelPayload?
        ) throws -> GemmaModelPayload? {
            try state.withLock { state in
                if let cached = state.resolution {
                    switch cached {
                    case .success(let payload): return payload
                    case .failure(let error): throw error
                    }
                }
                do {
                    let payload = try body()
                    state.completedVerificationCount += 1
                    state.resolution = .success(payload)
                    return payload
                } catch let error as GemmaClassificationError {
                    state.completedVerificationCount += 1
                    state.resolution = .failure(error)
                    throw error
                } catch {
                    state.completedVerificationCount += 1
                    let redacted = GemmaClassificationError.integrityFailed(
                        "The bundled Gemma classifier payload could not be verified."
                    )
                    state.resolution = .failure(redacted)
                    throw redacted
                }
            }
        }

        var verificationCount: Int {
            state.withLock { $0.completedVerificationCount }
        }
    }

    public init(bundle: Bundle = .main) {
        let resourceURL = bundle.resourceURL
        self.resourceRoot = { resourceURL }
        self.verificationCache = VerificationCache()
    }

    public init(resourceRoot: URL?) {
        self.resourceRoot = { resourceRoot }
        self.verificationCache = VerificationCache()
    }

    private struct Manifest: Decodable {
        struct ClassifierComponent: Decodable {
            let path: String
            let treeManifestSHA256: String
        }
        struct VocabComponent: Decodable {
            let path: String
            let sha256: String
        }
        struct TestVectorsComponent: Decodable {
            let path: String
            let sha256: String
        }
        struct Components: Decodable {
            let classifier: ClassifierComponent
            let vocab: VocabComponent
            let testVectors: TestVectorsComponent
        }
        struct Provenance: Decodable {
            let source: String
            let revision: String
        }
        let schemaVersion: Int
        let components: Components
        let runtime: GemmaRuntimeContract
        let provenance: Provenance
    }

    private struct TokenizerTestVectors: Decodable {
        struct ChatTemplate: Decodable {
            let format: GemmaPromptFormat
            let prefixTokenIDs: [Int]
            let suffixTokenIDs: [Int]
            let stopTokenIDs: [Int]
            let probeText: String
            let probeTokenIDs: [Int]

            var framing: GemmaPromptFramingContract {
                GemmaPromptFramingContract(
                    format: format,
                    prefixTokenIDs: prefixTokenIDs,
                    suffixTokenIDs: suffixTokenIDs,
                    stopTokenIDs: stopTokenIDs
                )
            }
        }

        let schemaVersion: Int
        let chatTemplate: ChatTemplate
    }

    public func locate() throws -> GemmaModelPayload? {
        try verificationCache.resolve {
            try locateUncached()
        }
    }

    var verificationCountForTesting: Int {
        verificationCache.verificationCount
    }

    private func locateUncached() throws -> GemmaModelPayload? {
        guard let root = resourceRoot() else { return nil }
        let directory = root
            .appendingPathComponent("ThirdParty", isDirectory: true)
            .appendingPathComponent("gemma-classifier", isDirectory: true)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return nil
        }
        let manifestURL = directory.appendingPathComponent("model-manifest.json")
        guard let manifest = try? Self.readManifest(manifestURL) else {
            throw GemmaClassificationError.integrityFailed(
                "The bundled Gemma classifier payload has no readable model-manifest.json."
            )
        }
        guard manifest.schemaVersion == 2 else {
            throw GemmaClassificationError.integrityFailed(
                "The bundled Gemma classifier manifest has an unknown schema version."
            )
        }
        try Self.validateRuntimeContract(manifest.runtime)
        let modelURL = try Self.componentURL(
            manifest.components.classifier.path,
            in: directory,
            expectedDirectory: true
        )
        let vocabURL = try Self.componentURL(
            manifest.components.vocab.path,
            in: directory,
            expectedDirectory: false
        )
        let testVectorsURL = try Self.componentURL(
            manifest.components.testVectors.path,
            in: directory,
            expectedDirectory: false
        )
        let vocabDigest = try Self.sha256Hex(of: vocabURL)
        guard vocabDigest == manifest.components.vocab.sha256 else {
            throw GemmaClassificationError.integrityFailed(
                "The bundled Gemma vocabulary hash does not match its manifest."
            )
        }
        let tokenizer: GemmaTokenizer
        do {
            tokenizer = try GemmaTokenizer(contentsOf: vocabURL)
        } catch {
            throw GemmaClassificationError.integrityFailed(
                "The bundled Gemma vocabulary does not satisfy its runtime contract."
            )
        }
        guard tokenizer.vocabularySize == manifest.runtime.logitsVocabularySize else {
            throw GemmaClassificationError.integrityFailed(
                "The bundled Gemma vocabulary size does not match its logits contract."
            )
        }
        let modelDigest = try Self.treeManifestSHA256(of: modelURL)
        guard modelDigest == manifest.components.classifier.treeManifestSHA256 else {
            throw GemmaClassificationError.integrityFailed(
                "The bundled Gemma classifier model hash does not match its manifest."
            )
        }
        let testVectorsDigest = try Self.sha256Hex(of: testVectorsURL)
        guard testVectorsDigest == manifest.components.testVectors.sha256 else {
            throw GemmaClassificationError.integrityFailed(
                "The bundled Gemma tokenizer test-vector hash does not match its manifest."
            )
        }
        let vectors: TokenizerTestVectors
        do {
            vectors = try JSONDecoder().decode(
                TokenizerTestVectors.self,
                from: Data(contentsOf: testVectorsURL)
            )
        } catch {
            throw GemmaClassificationError.integrityFailed(
                "The bundled Gemma tokenizer test vectors do not decode."
            )
        }
        var expectedProbeTokenIDs = vectors.chatTemplate.prefixTokenIDs
        expectedProbeTokenIDs.append(contentsOf: tokenizer.encode(vectors.chatTemplate.probeText))
        expectedProbeTokenIDs.append(contentsOf: vectors.chatTemplate.suffixTokenIDs)
        guard vectors.schemaVersion == 1,
              vectors.chatTemplate.probeText.utf8.count <= 256,
              vectors.chatTemplate.framing == manifest.runtime.promptFraming,
              vectors.chatTemplate.probeTokenIDs == expectedProbeTokenIDs else {
            throw GemmaClassificationError.integrityFailed(
                "The bundled Gemma prompt framing is not bound to its tokenizer test vectors."
            )
        }
        guard !manifest.provenance.source.isEmpty, !manifest.provenance.revision.isEmpty else {
            throw GemmaClassificationError.integrityFailed(
                "The bundled Gemma classifier provenance is incomplete."
            )
        }
        let identity = try Self.makeCompositeIdentity(
            source: manifest.provenance.source,
            revision: manifest.provenance.revision,
            classifierTreeManifestSHA256: modelDigest,
            vocabularySHA256: vocabDigest,
            tokenizerTestVectorsSHA256: testVectorsDigest,
            runtimeContract: manifest.runtime
        )
        return GemmaModelPayload(
            modelDirectory: modelURL,
            vocabURL: vocabURL,
            tokenizerTestVectorsURL: testVectorsURL,
            runtimeContract: manifest.runtime,
            identity: identity
        )
    }

    private static func validateRuntimeContract(_ contract: GemmaRuntimeContract) throws {
        guard contract.generationMode == .statelessFullPrefix,
              contract.inputFeatureName == "inputIds",
              contract.outputFeatureName == "logits",
              contract.inputDataType == .int32,
              contract.outputDataType == .float16,
              contract.minimumSequenceLength == 1,
              contract.maximumSequenceLength == 1_024,
              contract.logitsVocabularySize > 0,
              contract.promptFraming.format == .gemma3InstructionTurn,
              !contract.promptFraming.prefixTokenIDs.isEmpty,
              !contract.promptFraming.suffixTokenIDs.isEmpty,
              !contract.promptFraming.stopTokenIDs.isEmpty,
              contract.promptFraming.prefixTokenIDs.count
                + contract.promptFraming.suffixTokenIDs.count
                < contract.maximumSequenceLength else {
            throw GemmaClassificationError.integrityFailed(
                "The bundled Gemma runtime contract is unsupported or incomplete."
            )
        }
    }

    private static func makeCompositeIdentity(
        source: String,
        revision: String,
        classifierTreeManifestSHA256: String,
        vocabularySHA256: String,
        tokenizerTestVectorsSHA256: String,
        runtimeContract: GemmaRuntimeContract
    ) throws -> GemmaModelIdentity {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let runtimeJSON = try encoder.encode(runtimeContract)
        var material = Data()
        for field in [
            "source=\(source)\n",
            "revision=\(revision)\n",
            "classifierTree=\(classifierTreeManifestSHA256)\n",
            "vocabulary=\(vocabularySHA256)\n",
            "tokenizerVectors=\(tokenizerTestVectorsSHA256)\n",
            "scannerSchema=\(GemmaEnrichmentEnvelope.currentScannerSchemaVersion)\n",
            "promptVersion=\(GemmaEnrichmentEnvelope.currentPromptVersion)\n",
            "policyVersion=\(GemmaEnrichmentEnvelope.currentPolicyVersion)\n",
            "runtime=",
        ] {
            material.append(contentsOf: field.utf8)
        }
        material.append(runtimeJSON)
        let composite = SHA256.hash(data: material)
            .map { String(format: "%02x", $0) }
            .joined()
        return GemmaModelIdentity(
            source: source,
            revision: revision,
            classifierTreeManifestSHA256: classifierTreeManifestSHA256,
            vocabularySHA256: vocabularySHA256,
            tokenizerTestVectorsSHA256: tokenizerTestVectorsSHA256,
            compositeSHA256: composite
        )
    }

    private static func readManifest(_ url: URL) throws -> Manifest {
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(Manifest.self, from: data)
    }

    private static func componentURL(
        _ path: String,
        in directory: URL,
        expectedDirectory: Bool
    ) throws -> URL {
        let components = path.split(separator: "/", omittingEmptySubsequences: true)
        guard !components.isEmpty,
              components.allSatisfy({ $0 != "." && $0 != ".." }),
              !path.hasPrefix("/") else {
            throw GemmaClassificationError.integrityFailed(
                "The bundled Gemma classifier manifest contains an unsafe component path."
            )
        }
        let url = directory.appendingPathComponent(path)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              isDirectory.boolValue == expectedDirectory else {
            throw GemmaClassificationError.integrityFailed(
                "The bundled Gemma classifier payload is incomplete."
            )
        }
        return url
    }

    // MARK: Hashing (the canonical tree-manifest contract)

    static func sha256Hex(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// The same canonical tree-manifest algorithm the conversion script uses
    /// (`DIR<TAB>rel/`, `FILE<TAB>rel<TAB>size<TAB>sha256`, rows sorted by the
    /// UTF-8 bytes of the relative path, symlinks recorded but never followed).
    static func treeManifestSHA256(of directory: URL) throws -> String {
        let topValues = try directory.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
        if topValues.isSymbolicLink == true {
            throw GemmaClassificationError.integrityFailed(
                "The bundled Gemma classifier model directory may not be a symlink."
            )
        }
        guard topValues.isDirectory == true else {
            throw GemmaClassificationError.integrityFailed(
                "The bundled Gemma classifier model directory is not a directory."
            )
        }
        var rows: [(rel: [UInt8], row: String)] = []
        try collectTreeRows(directory, relativePrefix: "", rows: &rows)
        rows.sort { $0.rel.lexicographicallyPrecedes($1.rel) }
        var hasher = SHA256()
        for row in rows {
            hasher.update(data: Data(row.row.utf8))
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func collectTreeRows(
        _ directory: URL,
        relativePrefix: String,
        rows: inout [(rel: [UInt8], row: String)]
    ) throws {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw GemmaClassificationError.integrityFailed(
                "The bundled Gemma classifier model directory is missing."
            )
        }
        let contents = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isSymbolicLinkKey, .isDirectoryKey, .fileSizeKey],
            options: []
        )
        let sortedContents = contents.sorted { left, right in
            Array(left.lastPathComponent.utf8)
                .lexicographicallyPrecedes(Array(right.lastPathComponent.utf8))
        }
        var childDirectories: [URL] = []
        for url in sortedContents {
            let name = url.lastPathComponent
            let relative = relativePrefix.isEmpty ? name : "\(relativePrefix)/\(name)"
            guard !relative.contains("\t"), !relative.contains("\r"), !relative.contains("\n") else {
                throw GemmaClassificationError.integrityFailed(
                    "The bundled Gemma classifier payload contains an unrepresentable path."
                )
            }
            let values = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey, .fileSizeKey])
            if values.isSymbolicLink == true {
                let target = try FileManager.default.destinationOfSymbolicLink(atPath: url.path)
                guard !target.contains("\t"), !target.contains("\r"), !target.contains("\n") else {
                    throw GemmaClassificationError.integrityFailed(
                        "The bundled Gemma classifier payload contains an unrepresentable symlink."
                    )
                }
                rows.append((Array(relative.utf8), "SYMLINK\t\(relative)\t\(target)\n"))
            } else if values.isDirectory == true {
                rows.append((Array(relative.utf8), "DIR\t\(relative)/\n"))
                childDirectories.append(url)
            } else if let size = values.fileSize {
                let digest = try sha256Hex(of: url)
                rows.append((Array(relative.utf8), "FILE\t\(relative)\t\(size)\t\(digest)\n"))
            } else {
                throw GemmaClassificationError.integrityFailed(
                    "The bundled Gemma classifier payload contains an unsupported entry."
                )
            }
        }
        for child in childDirectories {
            let relative = relativePrefix.isEmpty
                ? child.lastPathComponent
                : "\(relativePrefix)/\(child.lastPathComponent)"
            try collectTreeRows(child, relativePrefix: relative, rows: &rows)
        }
    }
}

// MARK: - Generation engine seam

/// The model execution seam. The production implementation drives the
/// manifest-selected Core ML generation loop; tests substitute a stub so the
/// advisory pipeline is exercised without a model file.
public protocol GemmaGenerationEngine: Sendable {
    func generate(prompt: String, maxNewTokens: Int) async throws -> String
    func unload() async
}

// MARK: - Tokenizer

/// First-party SentencePiece unigram tokenizer for the Gemma vocabulary
/// exported by the conversion script (`gemma-vocab.json`). Encoding is a
/// byte-level Viterbi path over piece scores with `<0xXX>` byte-fallback
/// pieces; decoding maps pieces back to text. The prompt content is
/// parser-produced and ASCII-dominant, so the compatibility surface is
/// bounded; the conversion script emits test vectors for conformance when
/// the model lands.
public struct GemmaTokenizer: Sendable {
    private struct VocabularyFile: Decodable {
        struct Piece: Decodable {
            let id: Int
            let piece: String
            let score: Double
        }
        let schemaVersion: Int
        let unkId: Int
        let bosId: Int
        let eosId: Int
        let pieces: [Piece]
    }

    /// Exact piece text -> id (merge lookups; first entry wins).
    private let pieceIDByText: [String: Int]
    /// Piece id -> text (decode lookups).
    private let pieceTextByID: [Int: String]
    /// Piece id -> score (merge priority; higher merges first).
    private let pieceScoreByID: [Int: Double]
    /// Byte value -> `<0xXX>` piece id (last-resort fallback for characters
    /// no vocabulary piece covers).
    private let bytePieceIDs: [UInt8: Int]
    public let unkID: Int
    public let bosID: Int
    public let eosID: Int
    public let vocabularySize: Int

    func exactPieceText(for id: Int) -> String? {
        pieceTextByID[id]
    }

    public init(contentsOf vocabURL: URL) throws {
        let data: Data
        do {
            data = try Data(contentsOf: vocabURL)
        } catch {
            throw GemmaClassificationError.vocabularyCorrupt(
                "The Gemma vocabulary could not be read: \(error.localizedDescription)"
            )
        }
        let file: VocabularyFile
        do {
            file = try JSONDecoder().decode(VocabularyFile.self, from: data)
        } catch {
            throw GemmaClassificationError.vocabularyCorrupt(
                "The Gemma vocabulary JSON does not decode: \(error.localizedDescription)"
            )
        }
        guard file.schemaVersion == 1 else {
            throw GemmaClassificationError.vocabularyCorrupt(
                "The Gemma vocabulary has an unknown schema version."
            )
        }
        guard !file.pieces.isEmpty else {
            throw GemmaClassificationError.vocabularyCorrupt("The Gemma vocabulary is empty.")
        }
        var pieceIDByText: [String: Int] = [:]
        var pieceTextByID: [Int: String] = [:]
        var pieceScoreByID: [Int: Double] = [:]
        var bytePieceIDs: [UInt8: Int] = [:]
        for entry in file.pieces {
            guard pieceScoreByID[entry.id] == nil else {
                throw GemmaClassificationError.vocabularyCorrupt(
                    "The Gemma vocabulary contains a duplicate piece id."
                )
            }
            pieceIDByText[entry.piece] = entry.id
            pieceTextByID[entry.id] = entry.piece
            pieceScoreByID[entry.id] = entry.score
            if let byte = Self.byteFallbackValue(entry.piece) {
                bytePieceIDs[byte] = entry.id
            }
        }
        self.pieceIDByText = pieceIDByText
        self.pieceTextByID = pieceTextByID
        self.pieceScoreByID = pieceScoreByID
        self.bytePieceIDs = bytePieceIDs
        self.unkID = file.unkId
        self.bosID = file.bosId
        self.eosID = file.eosId
        self.vocabularySize = file.pieces.count
    }

    private static func byteFallbackValue(_ piece: String) -> UInt8? {
        guard piece.count == 6,
              piece.hasPrefix("<0x"),
              piece.hasSuffix(">") else { return nil }
        let start = piece.index(piece.startIndex, offsetBy: 3)
        let end = piece.index(piece.startIndex, offsetBy: 5)
        return UInt8(piece[start..<end], radix: 16)
    }

    private static func isASCIIDigit(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first,
              character.unicodeScalars.count == 1 else { return false }
        return scalar.value >= 0x30 && scalar.value <= 0x39
    }

    /// Encodes text exactly like the bundled sentencepiece BPE model
    /// (bpe_model.cc SampleEncode with alpha 0): spaces become the `▁`
    /// marker without collapsing or a dummy prefix, digits are frozen
    /// (split_digits), and adjacent pieces merge by descending piece score.
    /// Characters no vocabulary piece covers fall back to `<0xXX>` byte
    /// pieces. The conversion script's test vectors validate this contract.
    public func encode(_ text: String) -> [Int] {
        let normalized = text.replacingOccurrences(of: " ", with: "▁")
        guard !normalized.isEmpty else { return [] }
        return bpeEncode(Array(normalized))
    }

    private func bpeEncode(_ characters: [Character]) -> [Int] {
        // Initial symbols: one per Unicode character, digits frozen so they
        // never participate in merges.
        var symbolBytes: [[UInt8]] = []
        var frozen: [Bool] = []
        symbolBytes.reserveCapacity(characters.count)
        for character in characters {
            symbolBytes.append(Array(character.utf8))
            frozen.append(Self.isASCIIDigit(character))
        }
        let count = symbolBytes.count
        var prev: [Int] = []
        var next: [Int] = []
        prev.reserveCapacity(count)
        next.reserveCapacity(count)
        for index in 0..<count {
            prev.append(index - 1)
            next.append(index + 1 < count ? index + 1 : -1)
        }

        var heap = PairHeap()
        func maybeAdd(left: Int, right: Int) {
            guard left >= 0, right >= 0, left < count, right < count else { return }
            guard !frozen[left], !frozen[right] else { return }
            var joined = symbolBytes[left]
            joined.append(contentsOf: symbolBytes[right])
            guard let id = pieceIDByText[String(decoding: joined, as: UTF8.self)],
                  id != unkID else { return }
            heap.push(negScore: -(pieceScoreByID[id] ?? 0), left: left, right: right, size: joined.count)
        }

        for left in 0..<(count - 1) {
            maybeAdd(left: left, right: left + 1)
        }

        while let pair = heap.pop() {
            guard !symbolBytes[pair.left].isEmpty, !symbolBytes[pair.right].isEmpty else { continue }
            guard symbolBytes[pair.left].count + symbolBytes[pair.right].count == pair.size else { continue }
            symbolBytes[pair.left].append(contentsOf: symbolBytes[pair.right])
            next[pair.left] = next[pair.right]
            if next[pair.right] >= 0 {
                prev[next[pair.right]] = pair.left
            }
            symbolBytes[pair.right] = []
            maybeAdd(left: prev[pair.left], right: pair.left)
            maybeAdd(left: pair.left, right: next[pair.left])
        }

        var ids: [Int] = []
        var index = 0
        while index != -1 {
            let symbol = symbolBytes[index]
            if !symbol.isEmpty {
                if let id = pieceIDByText[String(decoding: symbol, as: UTF8.self)] {
                    ids.append(id)
                } else {
                    for byte in symbol {
                        ids.append(bytePieceIDs[byte] ?? unkID)
                    }
                }
            }
            index = next[index]
        }
        return ids
    }

    /// Min-heap over `(negScore, left)` matching sentencepiece's
    /// SymbolPairComparator: highest piece score first, ties by smaller
    /// left index.
    private struct PairHeap {
        private struct Entry {
            var negScore: Double
            var left: Int
            var right: Int
            var size: Int
        }

        private var storage: [Entry] = []

        var isEmpty: Bool { storage.isEmpty }

        mutating func push(negScore: Double, left: Int, right: Int, size: Int) {
            var index = storage.count
            storage.append(Entry(negScore: negScore, left: left, right: right, size: size))
            while index > 0 {
                let parent = (index - 1) / 2
                if Self.isHigher(storage[index], than: storage[parent]) {
                    storage.swapAt(index, parent)
                    index = parent
                } else {
                    break
                }
            }
        }

        mutating func pop() -> (negScore: Double, left: Int, right: Int, size: Int)? {
            guard !storage.isEmpty else { return nil }
            let top = storage[0]
            let last = storage.removeLast()
            if !storage.isEmpty {
                storage[0] = last
                var index = 0
                while true {
                    let leftChild = index * 2 + 1
                    guard leftChild < storage.count else { break }
                    let rightChild = leftChild + 1
                    var best = index
                    if Self.isHigher(storage[leftChild], than: storage[best]) {
                        best = leftChild
                    }
                    if rightChild < storage.count, Self.isHigher(storage[rightChild], than: storage[best]) {
                        best = rightChild
                    }
                    if best == index { break }
                    storage.swapAt(index, best)
                    index = best
                }
            }
            return (top.negScore, top.left, top.right, top.size)
        }

        private static func isHigher(_ a: Entry, than b: Entry) -> Bool {
            a.negScore < b.negScore || (a.negScore == b.negScore && a.left < b.left)
        }
    }

    public func decode(_ ids: [Int]) -> String {
        var bytes: [UInt8] = []
        for id in ids {
            guard let piece = pieceTextByID[id] else { continue }
            if let byte = Self.byteFallbackValue(piece) {
                bytes.append(byte)
                continue
            }
            let utf8 = Array(piece.utf8)
            var index = 0
            while index < utf8.count {
                // The SentencePiece space marker ▁ (E2 96 81) maps to a space
                // wherever it appears inside a piece.
                if index + 2 < utf8.count,
                   utf8[index] == 0xE2, utf8[index + 1] == 0x96, utf8[index + 2] == 0x81 {
                    bytes.append(0x20)
                    index += 3
                } else {
                    bytes.append(utf8[index])
                    index += 1
                }
            }
        }
        var result = String(decoding: bytes, as: UTF8.self)
        if result.hasPrefix(" ") {
            result.removeFirst()
        }
        return result
    }
}

// MARK: - Core ML engine

/// Production generation engine: loads the bundled `.mlmodelc` on demand,
/// verifies its description against the hash-bound converter ABI, runs
/// stateless full-prefix greedy generation, and releases all engine-held Core
/// ML references when `unload()` is called. Actor isolation serializes model
/// load/generation/unload without an unchecked Sendable escape hatch.
public actor CoreMLGemmaGenerationEngine: GemmaGenerationEngine {
    private let modelDirectory: URL
    private let tokenizer: GemmaTokenizer
    private let runtimeContract: GemmaRuntimeContract
    private let configuration: MLModelConfiguration
    private var model: MLModel?

    public init(
        payload: GemmaModelPayload,
        configuration: MLModelConfiguration = MLModelConfiguration()
    ) throws {
        self.modelDirectory = payload.modelDirectory
        self.tokenizer = try GemmaTokenizer(contentsOf: payload.vocabURL)
        self.runtimeContract = payload.runtimeContract
        self.configuration = configuration
        guard tokenizer.vocabularySize == payload.runtimeContract.logitsVocabularySize else {
            throw GemmaClassificationError.integrityFailed(
                "The Gemma vocabulary size does not match the manifest-declared logits contract."
            )
        }
        try Self.validatePromptFraming(
            payload.runtimeContract.promptFraming,
            tokenizer: tokenizer
        )
    }

    public func generate(prompt: String, maxNewTokens: Int) async throws -> String {
        try Task.checkCancellation()
        let contentIDs = tokenizer.encode(prompt)
        guard !contentIDs.isEmpty else {
            throw GemmaClassificationError.generationFailed(
                "The evidence prompt produced no tokens."
            )
        }
        guard maxNewTokens > 0 else {
            throw GemmaClassificationError.generationFailed(
                "The Gemma generation budget must be positive."
            )
        }
        var contextIDs = runtimeContract.promptFraming.prefixTokenIDs
        contextIDs.append(contentsOf: contentIDs)
        contextIDs.append(contentsOf: runtimeContract.promptFraming.suffixTokenIDs)
        guard contextIDs.count >= runtimeContract.minimumSequenceLength,
              contextIDs.count < runtimeContract.maximumSequenceLength else {
            throw GemmaClassificationError.generationFailed(
                "The framed Gemma prompt exceeds the verified model sequence range."
            )
        }
        try Task.checkCancellation()
        try loadIfNeeded()
        try Task.checkCancellation()

        var generated: [Int] = []
        let availableTokenCount = runtimeContract.maximumSequenceLength - contextIDs.count
        let budget = min(maxNewTokens, availableTokenCount)
        for _ in 0..<budget {
            try Task.checkCancellation()
            let nextID = try predictNext(inputIDs: contextIDs)
            try Task.checkCancellation()
            if runtimeContract.promptFraming.stopTokenIDs.contains(nextID) { break }
            generated.append(nextID)
            contextIDs.append(nextID)
        }
        return tokenizer.decode(generated)
    }

    public func unload() async {
        model = nil
    }

    var isLoadedForTesting: Bool { model != nil }

    private func loadIfNeeded() throws {
        guard model == nil else { return }
        try Task.checkCancellation()
        do {
            let loaded = try MLModel(
                contentsOf: modelDirectory,
                configuration: configuration
            )
            try Task.checkCancellation()
            try validateModelContract(loaded)
            model = loaded
        } catch let error as GemmaClassificationError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw GemmaClassificationError.generationFailed(
                "The Gemma classifier model could not be loaded (Core ML load failure)."
            )
        }
    }

    private func predictNext(inputIDs: [Int]) throws -> Int {
        do {
            return try predictNextVerified(inputIDs: inputIDs)
        } catch let error as GemmaClassificationError {
            throw error
        } catch {
            throw GemmaClassificationError.generationFailed(
                "The Gemma classifier prediction failed (Core ML prediction failure)."
            )
        }
    }

    private func predictNextVerified(inputIDs: [Int]) throws -> Int {
        guard let model else {
            throw GemmaClassificationError.generationFailed(
                "The Gemma classifier model is not loaded."
            )
        }
        guard inputIDs.count >= runtimeContract.minimumSequenceLength,
              inputIDs.count <= runtimeContract.maximumSequenceLength else {
            throw GemmaClassificationError.generationFailed(
                "The Gemma input crossed the verified model sequence range."
            )
        }
        let inputArray = try MLMultiArray(
            shape: [1, NSNumber(value: inputIDs.count)],
            dataType: .int32
        )
        try inputArray.withUnsafeMutableBytes { rawBuffer, strides in
            guard strides.count == 2, strides[1] > 0 else {
                throw GemmaClassificationError.generationFailed(
                    "The Gemma input array has unsupported strides."
                )
            }
            let values = rawBuffer.bindMemory(to: Int32.self)
            for (index, id) in inputIDs.enumerated() {
                guard let tokenID = Int32(exactly: id),
                      id >= 0,
                      id < runtimeContract.logitsVocabularySize else {
                    throw GemmaClassificationError.generationFailed(
                        "The Gemma tokenizer emitted an out-of-range token id."
                    )
                }
                let offset = index * strides[1]
                guard values.indices.contains(offset) else {
                    throw GemmaClassificationError.generationFailed(
                        "The Gemma input array storage is smaller than its declared shape."
                    )
                }
                values[offset] = tokenID
            }
        }
        let inputValue = MLFeatureValue(multiArray: inputArray)
        guard let inputDescription = model.modelDescription.inputDescriptionsByName[
            runtimeContract.inputFeatureName
        ], inputDescription.isAllowedValue(inputValue) else {
            throw GemmaClassificationError.generationFailed(
                "The Gemma input does not satisfy the verified Core ML feature constraint."
            )
        }
        let provider = try MLDictionaryFeatureProvider(dictionary: [
            runtimeContract.inputFeatureName: inputValue,
        ])
        let options = MLPredictionOptions()
        let output = try model.prediction(from: provider, options: options)
        try Task.checkCancellation()
        guard let logits = output.featureValue(
            for: runtimeContract.outputFeatureName
        )?.multiArrayValue else {
            throw GemmaClassificationError.generationFailed(
                "The Gemma classifier model did not produce logits."
            )
        }
        return try argmax(logits, expectedSequenceLength: inputIDs.count)
    }

    private func validateModelContract(_ loaded: MLModel) throws {
        let description = loaded.modelDescription
        guard description.stateDescriptionsByName.isEmpty,
              Set(description.inputDescriptionsByName.keys) == [runtimeContract.inputFeatureName],
              Set(description.outputDescriptionsByName.keys) == [runtimeContract.outputFeatureName],
              let input = description.inputDescriptionsByName[runtimeContract.inputFeatureName],
              input.type == .multiArray,
              let inputConstraint = input.multiArrayConstraint,
              inputConstraint.dataType == .int32,
              let output = description.outputDescriptionsByName[runtimeContract.outputFeatureName],
              output.type == .multiArray,
              output.multiArrayConstraint?.dataType == .float16 else {
            throw GemmaClassificationError.generationFailed(
                "The compiled Gemma model does not match the manifest-declared stateless I/O contract."
            )
        }
        let shapeConstraint = inputConstraint.shapeConstraint
        guard shapeConstraint.type == .range,
              shapeConstraint.sizeRangeForDimension.count == 2 else {
            throw GemmaClassificationError.generationFailed(
                "The compiled Gemma model has an unsupported input shape contract."
            )
        }
        let batchRange = shapeConstraint.sizeRangeForDimension[0].rangeValue
        let sequenceRange = shapeConstraint.sizeRangeForDimension[1].rangeValue
        guard batchRange.location == 1, batchRange.length == 1,
              sequenceRange.length > 0,
              sequenceRange.location == runtimeContract.minimumSequenceLength,
              sequenceRange.location + sequenceRange.length - 1
                == runtimeContract.maximumSequenceLength else {
            throw GemmaClassificationError.generationFailed(
                "The compiled Gemma sequence range does not match its manifest."
            )
        }
    }

    private static func validatePromptFraming(
        _ framing: GemmaPromptFramingContract,
        tokenizer: GemmaTokenizer
    ) throws {
        let expectedPrefixPieces = ["<bos>", "<start_of_turn>", "user", "\n"]
        let expectedSuffixPieces = ["<end_of_turn>", "\n", "<start_of_turn>", "model", "\n"]
        let prefixPieces = framing.prefixTokenIDs.map(tokenizer.exactPieceText(for:))
        let suffixPieces = framing.suffixTokenIDs.map(tokenizer.exactPieceText(for:))
        let stopPieces = framing.stopTokenIDs.compactMap(tokenizer.exactPieceText(for:))
        guard framing.format == .gemma3InstructionTurn,
              prefixPieces == expectedPrefixPieces.map(Optional.some),
              suffixPieces == expectedSuffixPieces.map(Optional.some),
              framing.prefixTokenIDs.first == tokenizer.bosID,
              framing.stopTokenIDs.contains(tokenizer.eosID),
              stopPieces.count == framing.stopTokenIDs.count,
              Set(stopPieces) == ["<eos>", "<end_of_turn>"] else {
            throw GemmaClassificationError.integrityFailed(
                "The Gemma prompt framing does not match the bundled Gemma 3 IT tokenizer."
            )
        }
    }

    private func argmax(_ logits: MLMultiArray, expectedSequenceLength: Int) throws -> Int {
        let shape = logits.shape.map { $0.intValue }
        guard shape.count == 3,
              shape[0] == 1,
              shape[1] == expectedSequenceLength,
              shape[2] == runtimeContract.logitsVocabularySize else {
            throw GemmaClassificationError.generationFailed(
                "The Gemma classifier logits have an unsupported shape."
            )
        }
        let vocabSize = shape[2]
        let lastStride = logits.strides[shape.count - 1].intValue
        let sequenceStride = logits.strides[1].intValue
        guard lastStride > 0, sequenceStride > 0 else {
            throw GemmaClassificationError.generationFailed(
                "The Gemma classifier logits have unsupported strides."
            )
        }
        let positionOffset = (shape[1] - 1) * sequenceStride
        var bestIndex = 0
        var bestValue = -Double.greatestFiniteMagnitude
        var foundFiniteValue = false
        switch logits.dataType {
        case .float16:
            try logits.withUnsafeBytes { rawBuffer in
                let values = rawBuffer.bindMemory(to: UInt16.self)
                for index in 0..<vocabSize {
                    let offset = positionOffset + index * lastStride
                    guard values.indices.contains(offset) else {
                        throw GemmaClassificationError.generationFailed(
                            "The Gemma logits storage is smaller than its declared shape."
                        )
                    }
                    let value = halfPrecisionBitsToDouble(values[offset])
                    if value.isFinite, !foundFiniteValue || value > bestValue {
                        foundFiniteValue = true
                        bestValue = value
                        bestIndex = index
                    }
                }
            }
        case .float32:
            try logits.withUnsafeBytes { rawBuffer in
                let values = rawBuffer.bindMemory(to: Float.self)
                for index in 0..<vocabSize {
                    let offset = positionOffset + index * lastStride
                    guard values.indices.contains(offset) else {
                        throw GemmaClassificationError.generationFailed(
                            "The Gemma logits storage is smaller than its declared shape."
                        )
                    }
                    let value = Double(values[offset])
                    if value.isFinite, !foundFiniteValue || value > bestValue {
                        foundFiniteValue = true
                        bestValue = value
                        bestIndex = index
                    }
                }
            }
        case .float64:
            try logits.withUnsafeBytes { rawBuffer in
                let values = rawBuffer.bindMemory(to: Double.self)
                for index in 0..<vocabSize {
                    let offset = positionOffset + index * lastStride
                    guard values.indices.contains(offset) else {
                        throw GemmaClassificationError.generationFailed(
                            "The Gemma logits storage is smaller than its declared shape."
                        )
                    }
                    let value = values[offset]
                    if value.isFinite, !foundFiniteValue || value > bestValue {
                        foundFiniteValue = true
                        bestValue = value
                        bestIndex = index
                    }
                }
            }
        default:
            throw GemmaClassificationError.generationFailed(
                "The Gemma classifier logits use an unsupported data type."
            )
        }
        guard foundFiniteValue else {
            throw GemmaClassificationError.generationFailed(
                "The Gemma classifier logits contain no finite values."
            )
        }
        return bestIndex
    }

    /// Interprets IEEE 754 half-precision bits as a Double without going
    /// through `Float16` — the stdlib's Float16 conversion initializers are
    /// unavailable on the x86_64 slice of this toolchain, which silently
    /// broke universal builds of the classifier.
    private func halfPrecisionBitsToDouble(_ bits: UInt16) -> Double {
        let sign = bits & 0x8000 == 0 ? 1.0 : -1.0
        let exponent = Int((bits >> 10) & 0x1F)
        let mantissa = Int(bits & 0x03FF)
        switch exponent {
        case 0:
            return sign * Double(mantissa) * scalbn(1.0, -24)
        case 31:
            return mantissa == 0 ? sign * .infinity : .nan
        default:
            return sign * Double(1024 + mantissa) * scalbn(1.0, Int32(exponent - 25))
        }
    }
}

// MARK: - Classifier

/// The on-device evidence classifier (design 13d). The model maps in for one
/// classify call and unmaps afterwards (~180-300MB resident only while
/// active). Absent payload -> nil (deterministic-only tier).
public actor CoreMLGemmaEvidenceClassifier: GemmaEvidenceClassifying {
    public static let defaultMaximumNewTokens = 96

    private let locator: GemmaModelLocator
    private let engineFactory: @Sendable (GemmaModelPayload) throws -> any GemmaGenerationEngine
    private let maximumNewTokens: Int

    public init(
        locator: GemmaModelLocator = GemmaModelLocator(),
        engineFactory: @escaping @Sendable (GemmaModelPayload) throws -> any GemmaGenerationEngine = {
            payload in
            try CoreMLGemmaGenerationEngine(payload: payload)
        },
        maximumNewTokens: Int = CoreMLGemmaEvidenceClassifier.defaultMaximumNewTokens
    ) {
        self.locator = locator
        self.engineFactory = engineFactory
        self.maximumNewTokens = maximumNewTokens
    }

    public func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
        guard let payload = try locator.locate() else { return nil }
        let engine = try engineFactory(payload)
        let prompt = GemmaEvidencePrompt.makePrompt(for: bundle)
        let response = try await generateAndUnload(engine, prompt: prompt)
        let verdict = try GemmaEvidenceVerdictDecoder.decode(from: response)
        return GemmaEvidenceVerdictValidator.validate(verdict, against: bundle)
    }

    public func interpretSessionFailure(
        stageReached: String?,
        errorDescriptions: [String],
        kernelOutputExcerpt: String?,
        initrdOutputExcerpt: String?,
        profileDisplayName: String?
    ) async throws -> GemmaFailureVerdict? {
        guard let payload = try locator.locate() else { return nil }
        let engine = try engineFactory(payload)
        let prompt = GemmaFailureInterpreter.makePrompt(
            stageReached: stageReached,
            errorDescriptions: errorDescriptions,
            kernelOutputExcerpt: kernelOutputExcerpt,
            initrdOutputExcerpt: initrdOutputExcerpt,
            profileDisplayName: profileDisplayName
        )
        let response = try await generateAndUnload(engine, prompt: prompt)
        return try GemmaFailureInterpreter.decode(from: response)
    }

    private func generateAndUnload(
        _ engine: any GemmaGenerationEngine,
        prompt: String
    ) async throws -> String {
        do {
            let response = try await engine.generate(
                prompt: prompt,
                maxNewTokens: maximumNewTokens
            )
            await engine.unload()
            return response
        } catch {
            await engine.unload()
            throw error
        }
    }

    public nonisolated var modelIdentity: String? {
        try? locator.locate()?.identity.compositeSHA256
    }
}
