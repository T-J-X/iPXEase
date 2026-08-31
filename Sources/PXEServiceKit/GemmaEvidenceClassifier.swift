import CoreML
import CryptoKit
import Foundation
import PXECore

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

    /// Stable identity of the model weights backing this classifier (the
    /// bundled payload's tree-manifest digest). Enrichment caches key on it
    /// so a model swap invalidates cached verdicts. Nil disables caching
    /// (absent payload or a test double).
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

        // Hand-rolled JSON: JSONEncoder key order is not stable across
        // encoder instances on this SDK, and the volume label must survive
        // the total-budget truncation, so the critical parser facts are
        // written first in a fixed order and only the sampled-excerpt tail
        // can be cut.
        var json = "{"
        json += "\"volumeLabel\":" + jsonString(bundle.volumeLabel)
        json += ",\"filename\":" + jsonString(bundle.filename)
        json += ",\"elTorito\":{\"bios\":\(bundle.elTorito.bios),\"uefi\":\(bundle.elTorito.uefi)}"
        json += ",\"efiFiles\":[" + Array(bundle.efiFiles.prefix(maximumEFIFileCount))
            .map(jsonString)
            .joined(separator: ",") + "]"
        json += ",\"kernelCandidates\":[" + bundle.kernelCandidates
            .prefix(8)
            .map(jsonString)
            .joined(separator: ",") + "]"
        json += ",\"initrdCandidates\":[" + bundle.initrdCandidates
            .prefix(8)
            .map(jsonString)
            .joined(separator: ",") + "]"
        json += ",\"iso9660\":\(bundle.iso9660)"
        json += ",\"interestingFiles\":[" + interesting
            .map { "{\"path\":" + jsonString($0.path) + ",\"prefix\":" + jsonString($0.prefix) + "}" }
            .joined(separator: ",") + "]"
        json += ",\"observedStrings\":[" + observed.map(jsonString).joined(separator: ",") + "]"
        json += "}"
        let combined = instruction + json
        return combined.count > maximumPromptCharacters
            ? String(combined.prefix(maximumPromptCharacters))
            : combined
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
        var json = "{"
        json += "\"stageReached\":" + quote(stageReached ?? "")
        json += ",\"errorDescriptions\":[" + errorDescriptions
            .prefix(8)
            .map { quote(String($0.prefix(256))) }
            .joined(separator: ",") + "]"
        json += ",\"kernelOutputExcerpt\":" + quote(String((kernelOutputExcerpt ?? "").prefix(512)))
        json += ",\"initrdOutputExcerpt\":" + quote(String((initrdOutputExcerpt ?? "").prefix(512)))
        json += ",\"profileDisplayName\":" + quote(String((profileDisplayName ?? "").prefix(120)))
        json += "}"
        let instruction = "Interpret this PXE boot failure evidence. Reply with one JSON "
            + "object only: {failureClass,probableCause,suggestion,confidence,explanation}\n"
        let combined = instruction + json
        return combined.count > maximumPromptCharacters
            ? String(combined.prefix(maximumPromptCharacters))
            : combined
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

public struct GemmaModelPayload: Sendable, Equatable {
    public var modelDirectory: URL
    public var vocabURL: URL

    public init(modelDirectory: URL, vocabURL: URL) {
        self.modelDirectory = modelDirectory
        self.vocabURL = vocabURL
    }
}

/// Resolves the bundled classifier payload inside the app's Resources
/// (`ThirdParty/gemma-classifier/`). The payload is hash-bound by the
/// conversion-script `model-manifest.json` and verified here before use;
/// anything absent or mismatched fails closed.
public struct GemmaModelLocator: Sendable {
    private let resourceRoot: @Sendable () -> URL?

    public init(bundle: Bundle = .main) {
        let resourceURL = bundle.resourceURL
        self.resourceRoot = { resourceURL }
    }

    public init(resourceRoot: URL?) {
        self.resourceRoot = { resourceRoot }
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
        struct Components: Decodable {
            let classifier: ClassifierComponent
            let vocab: VocabComponent
        }
        let schemaVersion: Int
        let components: Components
    }

    public func locate() throws -> GemmaModelPayload? {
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
        guard manifest.schemaVersion == 1 else {
            throw GemmaClassificationError.integrityFailed(
                "The bundled Gemma classifier manifest has an unknown schema version."
            )
        }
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
        let vocabDigest = try Self.sha256Hex(of: vocabURL)
        guard vocabDigest == manifest.components.vocab.sha256 else {
            throw GemmaClassificationError.integrityFailed(
                "The bundled Gemma vocabulary hash does not match its manifest."
            )
        }
        let modelDigest = try Self.treeManifestSHA256(of: modelURL)
        guard modelDigest == manifest.components.classifier.treeManifestSHA256 else {
            throw GemmaClassificationError.integrityFailed(
                "The bundled Gemma classifier model hash does not match its manifest."
            )
        }
        return GemmaModelPayload(modelDirectory: modelURL, vocabURL: vocabURL)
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

/// The model execution seam. The production implementation drives the Core ML
/// stateful generation loop; tests substitute a stub so the pipeline is
/// exercised without a model file.
public protocol GemmaGenerationEngine: Sendable {
    func generate(prompt: String, maxNewTokens: Int) async throws -> String
    func unload()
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

/// Core ML's state-construction API raises an Objective-C exception, rather
/// than a Swift error, when it is called for a stateless model. Inspect the
/// public model contract before crossing that boundary so an incompatible
/// optional payload degrades to the deterministic classifier instead of
/// terminating PXEase.
enum CoreMLGemmaStatePolicy {
    static func validate(stateFeatureNames: [String]) throws {
        guard !stateFeatureNames.isEmpty else {
            throw GemmaClassificationError.generationFailed(
                "The bundled Gemma classifier is stateless and cannot be used by the stateful generation engine."
            )
        }
    }
}

/// Production generation engine: loads the bundled `.mlmodelc` on demand,
/// runs the stateful token-generation loop with greedy sampling, and unmaps
/// the model when `unload()` is called. The I/O contract (features `inputIds`
/// / optional `causalMask`, output `logits`) is the coremltools stateful-LLM
/// convention pinned by the conversion script.
public final class CoreMLGemmaGenerationEngine: GemmaGenerationEngine, @unchecked Sendable {
    public static let maximumSequenceLength = 2_048

    private let modelDirectory: URL
    private let tokenizer: GemmaTokenizer
    private let configuration: MLModelConfiguration
    private var model: MLModel?
    private var state: MLState?

    public init(
        modelDirectory: URL,
        vocabURL: URL,
        configuration: MLModelConfiguration = MLModelConfiguration()
    ) throws {
        self.modelDirectory = modelDirectory
        self.tokenizer = try GemmaTokenizer(contentsOf: vocabURL)
        self.configuration = configuration
    }

    public func generate(prompt: String, maxNewTokens: Int) async throws -> String {
        try await loadIfNeeded()
        let promptIDs = tokenizer.encode(prompt)
        guard !promptIDs.isEmpty else {
            throw GemmaClassificationError.generationFailed(
                "The evidence prompt produced no tokens."
            )
        }
        var generated: [Int] = []
        var sequenceLength = promptIDs.count
        let budget = max(1, maxNewTokens)
        for _ in 0..<budget {
            if Task.isCancelled {
                throw CancellationError()
            }
            let stepInput = generated.isEmpty ? promptIDs : [generated[generated.count - 1]]
            let nextID = try await predictNext(inputIDs: stepInput)
            if nextID == tokenizer.eosID { break }
            generated.append(nextID)
            sequenceLength += 1
            if sequenceLength >= Self.maximumSequenceLength { break }
        }
        return tokenizer.decode(generated)
    }

    public func unload() {
        model = nil
        state = nil
    }

    private func loadIfNeeded() async throws {
        guard model == nil else { return }
        do {
            let loaded = try await MLModel.load(
                contentsOf: modelDirectory,
                configuration: configuration
            )
            try CoreMLGemmaStatePolicy.validate(
                stateFeatureNames: Array(
                    loaded.modelDescription.stateDescriptionsByName.keys
                )
            )
            let loadedState = loaded.makeState()
            state = loadedState
            model = loaded
        } catch let error as GemmaClassificationError {
            throw error
        } catch {
            throw GemmaClassificationError.generationFailed(
                "The Gemma classifier model could not be loaded: \(error.localizedDescription)"
            )
        }
    }

    private func predictNext(inputIDs: [Int]) async throws -> Int {
        guard let model, let state else {
            throw GemmaClassificationError.generationFailed(
                "The Gemma classifier model is not loaded."
            )
        }
        let inputArray = try MLMultiArray(
            shape: [1, NSNumber(value: inputIDs.count)],
            dataType: .int32
        )
        for (index, id) in inputIDs.enumerated() {
            inputArray[[0, NSNumber(value: index)]] = NSNumber(value: Int32(id))
        }
        var featureDictionary: [String: MLFeatureValue] = [
            "inputIds": MLFeatureValue(multiArray: inputArray),
        ]
        if model.modelDescription.inputDescriptionsByName["causalMask"] != nil {
            let mask = try MLMultiArray(
                shape: [1, 1, NSNumber(value: inputIDs.count)],
                dataType: .float32
            )
            for index in 0..<inputIDs.count {
                mask[[0, 0, NSNumber(value: index)]] = NSNumber(value: 1.0)
            }
            featureDictionary["causalMask"] = MLFeatureValue(multiArray: mask)
        }
        let provider = try MLDictionaryFeatureProvider(dictionary: featureDictionary)
        let options = MLPredictionOptions()
        let output = try await model.prediction(from: provider, using: state, options: options)
        guard let logits = output.featureValue(for: "logits")?.multiArrayValue else {
            throw GemmaClassificationError.generationFailed(
                "The Gemma classifier model did not produce logits."
            )
        }
        return try argmax(logits)
    }

    private func argmax(_ logits: MLMultiArray) throws -> Int {
        let shape = logits.shape.map { $0.intValue }
        guard let vocabSize = shape.last, vocabSize > 0 else {
            throw GemmaClassificationError.generationFailed(
                "The Gemma classifier logits have an unsupported shape."
            )
        }
        let lastStride = logits.strides[shape.count - 1].intValue
        // Stateful conversions emit [1, 1, vocab]; accept [1, seq, vocab]
        // by reading the final sequence position.
        let positionOffset = shape.count >= 2 && shape[1] > 1
            ? (shape[1] - 1) * logits.strides[1].intValue
            : 0
        var bestIndex = 0
        var bestValue = -Double.greatestFiniteMagnitude
        switch logits.dataType {
        case .float16:
            let pointer = logits.dataPointer.assumingMemoryBound(to: UInt16.self)
            for index in 0..<vocabSize {
                let value = halfPrecisionBitsToDouble(
                    pointer[positionOffset + index * lastStride]
                )
                if value > bestValue {
                    bestValue = value
                    bestIndex = index
                }
            }
        case .float32:
            let pointer = logits.dataPointer.assumingMemoryBound(to: Float.self)
            for index in 0..<vocabSize {
                let value = Double(pointer[positionOffset + index * lastStride])
                if value > bestValue {
                    bestValue = value
                    bestIndex = index
                }
            }
        case .double:
            let pointer = logits.dataPointer.assumingMemoryBound(to: Double.self)
            for index in 0..<vocabSize {
                let value = pointer[positionOffset + index * lastStride]
                if value > bestValue {
                    bestValue = value
                    bestIndex = index
                }
            }
        default:
            throw GemmaClassificationError.generationFailed(
                "The Gemma classifier logits use an unsupported data type."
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
            try CoreMLGemmaGenerationEngine(
                modelDirectory: payload.modelDirectory,
                vocabURL: payload.vocabURL
            )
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
        defer { engine.unload() }
        let prompt = GemmaEvidencePrompt.makePrompt(for: bundle)
        let response = try await engine.generate(prompt: prompt, maxNewTokens: maximumNewTokens)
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
        defer { engine.unload() }
        let prompt = GemmaFailureInterpreter.makePrompt(
            stageReached: stageReached,
            errorDescriptions: errorDescriptions,
            kernelOutputExcerpt: kernelOutputExcerpt,
            initrdOutputExcerpt: initrdOutputExcerpt,
            profileDisplayName: profileDisplayName
        )
        let response = try await engine.generate(prompt: prompt, maxNewTokens: maximumNewTokens)
        return try GemmaFailureInterpreter.decode(from: response)
    }

    public nonisolated var modelIdentity: String? {
        guard let payload = try? locator.locate(),
              let digest = try? GemmaModelLocator.treeManifestSHA256(of: payload.modelDirectory) else {
            return nil
        }
        return digest
    }
}
