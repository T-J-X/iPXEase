import Foundation
import PXECore

/// Bounded evidence data only; trusted instructions and token framing belong
/// to the sealed child contract. JSON is never truncated through an escape or
/// UTF-8 sequence, and no invented evidence replaces a dropped field.
public enum LocalGGUFEvidencePrompt {
    public static func makePrompt(for bundle: ISOEvidenceBundle) throws -> String {
        guard bundle.windowsInspection?.isBounded != false else {
            throw GemmaClassificationError.generationFailed("The source-bound Windows recognition facts are invalid.")
        }
        let windowsInspection = bundle.windowsInspection.map { facts in
            var editions: [String] = []
            var remainingBytes = 384
            for name in facts.editions.prefix(4) where name.utf8.count <= remainingBytes {
                editions.append(name)
                remainingBytes -= name.utf8.count
            }
            return ISOEvidenceBundle.WindowsInspectionEvidence(
                sourceSHA256: facts.sourceSHA256, sourceByteCount: facts.sourceByteCount,
                inspectionSHA256: facts.inspectionSHA256, architecture: facts.architecture,
                installBuild: facts.installBuild, installServicingBuild: facts.installServicingBuild,
                setupBuild: facts.setupBuild, setupServicingBuild: facts.setupServicingBuild,
                bootIndex: facts.bootIndex, language: facts.language,
                editionCount: facts.editionCount, editions: editions
            )
        }
        var projected = ISOEvidenceBundle(
            filename: String(bundle.filename.prefix(64)),
            volumeLabel: String(bundle.volumeLabel.prefix(48)),
            iso9660: bundle.iso9660,
            elTorito: bundle.elTorito,
            efiFiles: [], interestingFiles: [:], observedStrings: [],
            windowsMedia: bundle.windowsMedia,
            windowsInspection: windowsInspection
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        func fits(_ value: ISOEvidenceBundle) throws -> Bool {
            try encoder.encode(value).count <= LocalModelRunnerContract.maximumEvidenceUTF8Bytes
        }
        // File prefixes and observed strings carry content evidence; candidate
        // paths come afterwards. Every retained value remains actual input.
        var prefixBudget = 480
        for path in bundle.interestingFiles.keys.sorted().prefix(32) {
            guard prefixBudget > 0 else { break }
            guard path.count <= 96 else { continue }
            let prefix = String((bundle.interestingFiles[path] ?? "").prefix(min(160, prefixBudget)))
            var candidate = projected
            candidate.interestingFiles[path] = prefix
            if try fits(candidate) {
                projected = candidate
                prefixBudget -= prefix.count
            }
        }
        for value in bundle.observedStrings.prefix(32) {
            var candidate = projected
            candidate.observedStrings.append(String(value.prefix(48)))
            if try fits(candidate) { projected = candidate }
        }
        for value in bundle.efiFiles.prefix(8) {
            guard value.count <= 96 else { continue }
            var candidate = projected
            candidate.efiFiles.append(value)
            if try fits(candidate) { projected = candidate }
        }
        for value in bundle.kernelCandidates.prefix(8) {
            guard value.count <= 96 else { continue }
            var candidate = projected
            candidate.kernelCandidates.append(value)
            if try fits(candidate) { projected = candidate }
        }
        for value in bundle.initrdCandidates.prefix(8) {
            guard value.count <= 96 else { continue }
            var candidate = projected
            candidate.initrdCandidates.append(value)
            if try fits(candidate) { projected = candidate }
        }
        let data = try encoder.encode(projected)
        guard data.count <= LocalModelRunnerContract.maximumEvidenceUTF8Bytes,
              let result = String(data: data, encoding: .utf8) else {
            throw GemmaClassificationError.generationFailed("The media evidence could not be bounded for the local model.")
        }
        return result
    }
}

/// Optional identification only. The legacy facade retains current policy,
/// cache and revision fences; this backend supplies no publication authority.
public actor LocalGGUFEvidenceClassifier: GemmaEvidenceClassifying, GemmaPhysicalExecutionClassifying {
    private let locate: @Sendable () async throws -> LocalGGUFModelPayload?
    private nonisolated let identity: @Sendable () -> String?
    private let engineFactory: @Sendable (LocalGGUFModelPayload) throws -> any GemmaGenerationEngine
    private let maximumNewTokens: Int

    public init(
        locator: LocalGGUFModelLocator = LocalGGUFModelLocator(),
        maximumNewTokens: Int = LocalModelRunnerContract.maximumNewTokens
    ) {
        locate = { try await locator.locateForInference() }
        identity = { locator.cachedModelIdentity }
        engineFactory = { LocalGGUFInferenceClient(payload: $0) }
        self.maximumNewTokens = maximumNewTokens
    }

    init(
        locate: @escaping @Sendable () async throws -> LocalGGUFModelPayload?,
        identity: @escaping @Sendable () -> String? = { nil },
        engineFactory: @escaping @Sendable (LocalGGUFModelPayload) throws -> any GemmaGenerationEngine,
        maximumNewTokens: Int = LocalModelRunnerContract.maximumNewTokens
    ) {
        self.locate = locate
        self.identity = identity
        self.engineFactory = engineFactory
        self.maximumNewTokens = maximumNewTokens
    }

    public nonisolated var modelIdentity: String? { identity() }

    public func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
        try await classifyWithPhysicalExecution(bundle).compatibilityValue()
    }

    func classifyWithPhysicalExecution(
        _ bundle: ISOEvidenceBundle
    ) async -> GemmaPhysicalExecutionOutcome<GemmaEvidenceVerdict> {
        var engineToUnload: (any GemmaGenerationEngine)?
        do {
            try Task.checkCancellation()
            guard (1...LocalModelRunnerContract.maximumNewTokens).contains(maximumNewTokens) else {
                throw GemmaClassificationError.generationFailed("The local model token budget is invalid.")
            }
            guard let payload = try await locate() else {
                try Task.checkCancellation()
                return .notInvoked(.payloadUnavailable, error: nil)
            }
            try Task.checkCancellation()
            guard payload.providerIdentitySHA256 == LocalModelRunnerContract.providerIdentitySHA256 else {
                throw GemmaClassificationError.integrityFailed("The local model provider identity does not match this runtime.")
            }
            let prompt = try LocalGGUFEvidencePrompt.makePrompt(for: bundle)
            let engine = try engineFactory(payload)
            engineToUnload = engine
            try Task.checkCancellation()
            guard let physicalEngine = engine as? any GemmaPhysicalExecutionGenerating else {
                throw GemmaClassificationError.generationFailed("The local model engine cannot report physical execution.")
            }
            let generation = await physicalEngine.generateWithPhysicalExecution(
                prompt: prompt, maxNewTokens: maximumNewTokens
            )
            await engine.unload()
            engineToUnload = nil
            let validated = generation.mapInvokedSuccess { response in
                try Task.checkCancellation()
                let data = Data(response.utf8)
                guard data.count <= LocalModelRunnerContract.maximumResponseUTF8Bytes,
                      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      Set(object.keys) == ["family", "architecture", "confidence"] else {
                    throw GemmaClassificationError.invalidModelOutput("The local model response does not match the identification schema.")
                }
                // Foundation keeps the last duplicate JSON key. The sealed
                // grammar has three literal keys, so count their source tokens
                // before trusting that normalized dictionary.
                let keyPattern = try NSRegularExpression(pattern: #""((?:[^"\\]|\\.)*)"\s*:"#)
                let source = response as NSString
                let keys = keyPattern.matches(in: response, range: NSRange(location: 0, length: source.length)).map {
                    source.substring(with: $0.range(at: 1))
                }
                guard keys.count == 3, Set(keys) == ["family", "architecture", "confidence"] else {
                    throw GemmaClassificationError.invalidModelOutput("The local model response contains duplicate or nonliteral keys.")
                }
                let verdict = try GemmaEvidenceVerdictDecoder.decode(from: response)
                guard verdict.confidence.isFinite, (0...1).contains(verdict.confidence) else {
                    throw GemmaClassificationError.invalidModelOutput("The local model returned an invalid confidence value.")
                }
                return GemmaEvidenceVerdictValidator.validate(verdict, against: bundle)
            }
            guard case .invokedSuccess(let verdict) = validated else { return validated }
            let grounding = LocalModelVerdictGrounding.validate(verdict, against: bundle)
            if Task.isCancelled { return .invokedCancelled }
            switch grounding {
            case .accepted(let unchangedVerdict): return .invokedSuccess(unchangedVerdict)
            case .abstained: return .invokedAbstained
            }
        } catch {
            if let engineToUnload { await engineToUnload.unload() }
            if error is CancellationError {
                return .notInvoked(.cancelledBeforeStart, error: CancellationError())
            }
            return .notInvoked(.preflightFailed, error: error)
        }
    }

    // This single-purpose runner cannot interpret client sessions. Keeping this
    // seam explicit prevents a future caller from reusing ISO authority for it.
    func interpretSessionFailureWithPhysicalExecution(
        stageReached: String?, errorDescriptions: [String],
        kernelOutputExcerpt: String?, initrdOutputExcerpt: String?,
        profileDisplayName: String?
    ) async -> GemmaPhysicalExecutionOutcome<GemmaFailureVerdict> {
        .notInvoked(.preflightFailed, error: nil)
    }
}
