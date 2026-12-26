import Foundation
import Testing
import PXECore
@testable import PXEServiceKit

/// Test doubles opt into the same typed boundary explicitly; an arbitrary
/// GemmaEvidenceClassifying value cannot authorize ManagedLibrary exposure.
private protocol TestGemmaAdvisoryControlling:
    GemmaAdvisoryExecutionControlling,
    GemmaPhysicalExecutionClassifying
{}

private extension TestGemmaAdvisoryControlling {
    var advisoryExecutionBinding: GemmaAdvisoryExecutionBinding {
        GemmaAdvisoryExecutionBinding(
            permitsModelInvocation: true,
            assistanceStatusRevision: 1,
            modelIdentitySHA256: modelIdentity
        )
    }

    func classify(
        _ bundle: ISOEvidenceBundle,
        boundTo executionBinding: GemmaAdvisoryExecutionBinding
    ) async -> GemmaAdvisoryControllerExecution<GemmaEvidenceVerdict> {
        guard !Task.isCancelled else { return .notInvoked }
        guard executionBinding.permitsModelInvocation,
              advisoryExecutionBinding == executionBinding else {
            return .notAdmitted
        }
        do {
            let verdict = try await classify(bundle)
            guard advisoryExecutionBinding == executionBinding else {
                return .invokedResultInvalidated
            }
            guard let verdict else { return .invokedAbstained }
            return .invokedSuccess(verdict)
        } catch let error as GemmaClassificationError
            where error == .inferenceCapacityUnavailable {
            return .capacityBeforeInvocation
        } catch {
            guard advisoryExecutionBinding == executionBinding else {
                return .invokedResultInvalidated
            }
            return .invokedFailure
        }
    }

    func classifyWithPhysicalExecution(
        _ bundle: ISOEvidenceBundle
    ) async -> GemmaPhysicalExecutionOutcome<GemmaEvidenceVerdict> {
        guard !Task.isCancelled else {
            return .notInvoked(.cancelledBeforeStart, error: CancellationError())
        }
        do {
            let verdict = try await classify(bundle)
            if Task.isCancelled { return .invokedCancelled }
            guard let verdict else { return .invokedAbstained }
            return .invokedSuccess(verdict)
        } catch is CancellationError {
            return .invokedCancelled
        } catch let error as GemmaClassificationError
            where error == .inferenceCapacityUnavailable {
            return .notInvoked(.capacityUnavailable, error: error)
        } catch {
            return .invokedFailure(error)
        }
    }

    func interpretSessionFailureWithPhysicalExecution(
        stageReached: String?,
        errorDescriptions: [String],
        kernelOutputExcerpt: String?,
        initrdOutputExcerpt: String?,
        profileDisplayName: String?
    ) async -> GemmaPhysicalExecutionOutcome<GemmaFailureVerdict> {
        guard !Task.isCancelled else {
            return .notInvoked(.cancelledBeforeStart, error: CancellationError())
        }
        do {
            let verdict = try await interpretSessionFailure(
                stageReached: stageReached,
                errorDescriptions: errorDescriptions,
                kernelOutputExcerpt: kernelOutputExcerpt,
                initrdOutputExcerpt: initrdOutputExcerpt,
                profileDisplayName: profileDisplayName
            )
            if Task.isCancelled { return .invokedCancelled }
            guard let verdict else { return .invokedAbstained }
            return .invokedSuccess(verdict)
        } catch is CancellationError {
            return .invokedCancelled
        } catch let error as GemmaClassificationError
            where error == .inferenceCapacityUnavailable {
            return .notInvoked(.capacityUnavailable, error: error)
        } catch {
            return .invokedFailure(error)
        }
    }

}

@Suite("Gemma verdict enrichment seam", .serialized)
struct GemmaVerdictEnrichmentTests {
    // MARK: - Helpers

    private static let modelIdentity = String(repeating: "a", count: 64)
    private static let swappedModelIdentity = String(repeating: "b", count: 64)

    private func bundle(
        bios: Bool = true,
        uefi: Bool = true,
        efiFiles: [String] = ["EFI/BOOT/BOOTX64.EFI"],
        volumeLabel: String = "UBUNTU 24.04.4 DESKTOP"
    ) -> ISOEvidenceBundle {
        ISOEvidenceBundle(
            filename: "ubuntu-24.04.4-desktop-amd64.iso",
            volumeLabel: volumeLabel,
            iso9660: true,
            elTorito: .init(bios: bios, uefi: uefi),
            efiFiles: efiFiles,
            interestingFiles: [".treeinfo": "family = Ubuntu"],
            observedStrings: ["Ubuntu", "treeinfo"]
        )
    }

    private func verdict(
        family: PXECore.OperatingSystemFamily = .ubuntu,
        architecture: MachineArchitecture = .x86_64,
        bootModes: Set<FirmwareMode> = [.uefiX64],
        kernelArguments: [String] = ["autoinstall", "quiet"],
        confidence: Double = 0.95,
        profileCompatibility: GemmaProfileCompatibility = .none,
        profileSuggestion: String? = "ubuntu-casper",
        evidence: String? = "volume label and treeinfo identify Ubuntu Server"
    ) -> GemmaEvidenceVerdict {
        GemmaEvidenceVerdict(
            family: family,
            edition: "Server",
            architecture: architecture,
            deploymentStyle: .serverInstaller,
            bootModes: bootModes,
            bootFramework: .casper,
            profileCompatibility: profileCompatibility,
            confidence: confidence,
            profileSuggestion: profileSuggestion,
            kernelArguments: kernelArguments,
            evidence: evidence,
            evidenceIDs: ["ev_volume_label"]
        )
    }

    private func classification(
        family: PXEServiceKit.OperatingSystemFamily = .unknown,
        architecture: ImageArchitecture = .unknown,
        kernelArguments: [String]? = nil,
        recommendation: String? = nil,
        observedFirmware: Set<FirmwareKind>? = nil
    ) -> ISOClassification {
        ISOClassification(
            family: family,
            displayName: "Deterministic display name",
            architecture: architecture,
            supportedFirmware: [.uefiX64],
            observedFirmware: observedFirmware,
            requiredRelativePaths: ["casper/vmlinuz"],
            recommendation: recommendation,
            kernelArguments: kernelArguments
        )
    }

    // MARK: - Advisory projection

    @Test("a verdict produces only a review-required advisory assessment")
    func verdictProducesOnlyAdvisoryAssessment() {
        let original = classification()
        let enriched = GemmaVerdictEnrichment.apply(
            verdict: verdict(),
            to: original,
            bundle: bundle(),
            modelIdentity: Self.modelIdentity
        )
        var canonicalProjection = enriched
        canonicalProjection.gemmaAssessment = nil
        #expect(canonicalProjection == original)

        let assessment = enriched.gemmaAssessment
        #expect(assessment != nil)
        #expect(assessment?.confidence == 0.95)
        #expect(assessment?.suggestedFamily == .ubuntu)
        #expect(assessment?.suggestedArchitecture == .x86_64)
        #expect(assessment?.suggestedFirmwareModes == [.uefiX64])
        #expect(assessment?.suggestedKernelArguments == ["autoinstall", "quiet"])
        #expect(assessment?.suggestedEdition == "Server")
        #expect(assessment?.evidence == "volume label and treeinfo identify Ubuntu Server")
        #expect(assessment?.explanation == nil)
        #expect(assessment?.bootFramework == .casper)
        #expect(assessment?.deploymentStyle == .serverInstaller)
        #expect(assessment?.requiresUserReview == true)
        #expect(assessment?.filledFields.isEmpty == true)
        #expect(assessment?.modelIdentity == Self.modelIdentity)
    }

    @Test("a compatible high-confidence Gemma verdict recommends but never binds a signed recipe")
    func gemmaRecipeRecommendationRemainsAdvisory() {
        let enriched = GemmaVerdictEnrichment.apply(
            verdict: verdict(profileCompatibility: .high),
            to: classification(family: .ubuntu),
            bundle: bundle(),
            modelIdentity: Self.modelIdentity
        )

        #expect(enriched.recipeID == nil)
        #expect(enriched.recipePackID == nil)
        #expect(enriched.recipePackVersion == nil)
        #expect(enriched.recipePackManifestSHA256 == nil)
        #expect(enriched.gemmaAssessment?.suggestedProfile == "ubuntu-casper")
        #expect(enriched.gemmaAssessment?.suggestedRecipeID == "org.pxestudio.ubuntu.lts")
        #expect(enriched.gemmaAssessment?.modelIdentity == Self.modelIdentity)
        #expect(enriched.gemmaAssessment?.requiresUserReview == true)
        #expect(enriched.gemmaAssessment?.filledFields.isEmpty == true)
    }

    @Test("recipe suggestions abstain below confidence or against deterministic family authority")
    func gemmaRecipeRecommendationAbstainsSafely() {
        let probable = GemmaVerdictEnrichment.apply(
            verdict: verdict(confidence: 0.89, profileCompatibility: .high),
            to: classification(family: .ubuntu),
            bundle: bundle(),
            modelIdentity: Self.modelIdentity
        )
        #expect(probable.gemmaAssessment?.suggestedRecipeID == nil)

        let conflicting = GemmaVerdictEnrichment.apply(
            verdict: verdict(profileCompatibility: .high),
            to: classification(family: .fedora),
            bundle: bundle(),
            modelIdentity: Self.modelIdentity
        )
        #expect(conflicting.family == .fedora)
        #expect(conflicting.gemmaAssessment?.suggestedRecipeID == nil)
    }

    @Test("the deterministic family is never overridden by the model")
    func deterministicFamilyIsAuthoritative() {
        let enriched = GemmaVerdictEnrichment.apply(
            verdict: verdict(family: .fedora),
            to: classification(family: .ubuntu),
            bundle: bundle(),
            modelIdentity: Self.modelIdentity
        )
        #expect(enriched.family == .ubuntu)
    }

    @Test("the deterministic architecture is never overridden by the model")
    func deterministicArchitectureIsAuthoritative() {
        let enriched = GemmaVerdictEnrichment.apply(
            verdict: verdict(architecture: .arm64),
            to: classification(architecture: .x86_64),
            bundle: bundle(),
            modelIdentity: Self.modelIdentity
        )
        #expect(enriched.architecture == .x86_64)
    }

    @Test("existing deterministic kernel arguments are never replaced")
    func deterministicKernelArgumentsAreAuthoritative() {
        let enriched = GemmaVerdictEnrichment.apply(
            verdict: verdict(kernelArguments: ["nomodeset"]),
            to: classification(kernelArguments: ["autoinstall"]),
            bundle: bundle(),
            modelIdentity: Self.modelIdentity
        )
        #expect(enriched.kernelArguments == ["autoinstall"])
    }

    @Test("below-threshold verdicts contribute nothing")
    func belowThresholdVerdictIsIgnored() {
        let original = classification()
        let enriched = GemmaVerdictEnrichment.apply(
            verdict: verdict(confidence: 0.4),
            to: original,
            bundle: bundle(),
            modelIdentity: Self.modelIdentity
        )
        #expect(enriched == original)
        #expect(enriched.gemmaAssessment == nil)
    }

    @Test("an unprovenanced reevaluation discards a stale assessment")
    func unprovenancedReevaluationDiscardsStaleAssessment() throws {
        let original = classification()
        let first = GemmaVerdictEnrichment.apply(
            verdict: verdict(),
            to: original,
            bundle: bundle(),
            modelIdentity: Self.modelIdentity
        )
        _ = try #require(first.gemmaAssessment)

        let reevaluated = GemmaVerdictEnrichment.apply(
            verdict: verdict(family: .fedora),
            to: first,
            bundle: bundle(),
            modelIdentity: nil
        )
        #expect(reevaluated.gemmaAssessment == nil)
        #expect(reevaluated == original)
    }

    @Test("the advisory summary omits fields already resolved deterministically")
    func assessmentNeverClaimsCanonicalFields() {
        let original = classification(
            family: .ubuntu,
            architecture: .x86_64,
            kernelArguments: ["autoinstall"],
            recommendation: "Deterministic recommendation",
            observedFirmware: [.uefiX64]
        )
        let enriched = GemmaVerdictEnrichment.apply(
            verdict: verdict(bootModes: []),
            to: original,
            bundle: bundle(),
            modelIdentity: Self.modelIdentity
        )
        var canonicalProjection = enriched
        canonicalProjection.gemmaAssessment = nil
        #expect(canonicalProjection == original)
        let assessment = enriched.gemmaAssessment
        #expect(assessment != nil)
        #expect(assessment?.filledFields.isEmpty == true)
        #expect(assessment?.suggestedFamily == nil)
        #expect(assessment?.suggestedArchitecture == nil)
        #expect(assessment?.suggestedFirmwareModes == nil)
        #expect(assessment?.suggestedKernelArguments == nil)
        #expect(assessment?.suggestedEdition == "Server")
        #expect(assessment?.modelIdentity == Self.modelIdentity)
        #expect(assessment?.confidence == 0.95)
        #expect(assessment?.requiresUserReview == true)
    }

    @Test("missing or non-composite model identity discards the assessment")
    func unprovenancedAssessmentIsDiscarded() {
        let original = classification()
        let invalidIdentities: [String?] = [
            nil,
            "short",
            String(repeating: "A", count: 64),
        ]
        for identity in invalidIdentities {
            let enriched = GemmaVerdictEnrichment.apply(
                verdict: verdict(),
                to: original,
                bundle: bundle(),
                modelIdentity: identity
            )
            #expect(enriched == original)
            #expect(enriched.gemmaAssessment == nil)
        }
    }

    @Test("a high-confidence malicious verdict cannot mutate canonical authority")
    func maliciousVerdictCannotMutateCanonicalAuthority() {
        let original = classification()
        let enriched = GemmaVerdictEnrichment.apply(
            verdict: verdict(
                family: .fedora,
                architecture: .arm64,
                bootModes: [.legacyBIOS, .uefiX64],
                kernelArguments: ["init=/bin/sh", "evil;rm -rf /"],
                confidence: 1,
                profileCompatibility: .high,
                profileSuggestion: "enable-everything"
            ),
            to: original,
            bundle: bundle(),
            modelIdentity: Self.modelIdentity
        )

        var canonicalProjection = enriched
        canonicalProjection.gemmaAssessment = nil
        #expect(canonicalProjection == original)
        #expect(enriched.recipeID == nil)
        #expect(enriched.recipePackID == nil)
        #expect(enriched.supportedFirmware == original.supportedFirmware)
        #expect(enriched.gemmaAssessment?.suggestedFamily == .fedora)
        #expect(enriched.gemmaAssessment?.suggestedArchitecture == .arm64)
        #expect(enriched.gemmaAssessment?.suggestedKernelArguments == ["init=/bin/sh"])
        #expect(enriched.gemmaAssessment?.suggestedRecipeID == nil)
        #expect(enriched.gemmaAssessment?.requiresUserReview == true)
    }

    @Test("legacy assessment rows decode without the draft-suggestion fields")
    func legacyAssessmentRowsDecodeTolerantly() throws {
        let legacyJSON = """
        {
          "suggestedFamily": "ubuntu",
          "bootFramework": "casper",
          "deploymentStyle": "serverInstaller",
          "confidence": 0.95,
          "requiresUserReview": true,
          "filledFields": ["family"],
          "modelIdentity": null
        }
        """
        let decoded = try JSONDecoder().decode(
            GemmaAssessmentSummary.self,
            from: Data(legacyJSON.utf8)
        )
        #expect(decoded.suggestedFamily == .ubuntu)
        #expect(decoded.suggestedFirmwareModes == nil)
        #expect(decoded.suggestedKernelArguments == nil)
        #expect(decoded.suggestedEdition == nil)
        #expect(decoded.explanation == nil)
        #expect(decoded.evidence == nil)
        #expect(decoded.suggestedProfile == nil)
        #expect(decoded.suggestedRecipeID == nil)
        #expect(GemmaVerdictEnrichment.persistedAssessmentData(for: decoded) == nil)
    }

    @Test("the persistence codec round-trips only bounded review-required provenance")
    func advisoryPersistenceCodecRoundTrips() throws {
        let enriched = GemmaVerdictEnrichment.apply(
            verdict: verdict(),
            to: classification(),
            bundle: bundle(),
            modelIdentity: Self.modelIdentity
        )
        let assessment = try #require(enriched.gemmaAssessment)
        let data = try #require(
            GemmaVerdictEnrichment.persistedAssessmentData(for: assessment)
        )
        #expect(data.count <= GemmaVerdictEnrichment.maximumPersistedAssessmentBytes)
        #expect(GemmaVerdictEnrichment.assessment(fromPersistedData: data) == assessment)

        var unreviewed = assessment
        unreviewed.requiresUserReview = false
        #expect(GemmaVerdictEnrichment.persistedAssessmentData(for: unreviewed) == nil)

        var unprovenanced = assessment
        unprovenanced.modelIdentity = nil
        #expect(GemmaVerdictEnrichment.persistedAssessmentData(for: unprovenanced) == nil)

        var authorityBearing = assessment
        authorityBearing.filledFields = ["family"]
        #expect(GemmaVerdictEnrichment.persistedAssessmentData(for: authorityBearing) == nil)

        var oversized = assessment
        oversized.explanation = String(repeating: "x", count: 1_025)
        #expect(GemmaVerdictEnrichment.persistedAssessmentData(for: oversized) == nil)
    }

    @Test("the persistence decoder independently discards malformed or unprovenanced data")
    func advisoryPersistenceDecoderFailsClosed() {
        let unreviewed = """
        {
          "schemaVersion": 1,
          "assessment": {
            "bootFramework": "casper",
            "deploymentStyle": "serverInstaller",
            "confidence": 0.95,
            "requiresUserReview": false,
            "filledFields": [],
            "modelIdentity": "\(Self.modelIdentity)"
          }
        }
        """
        let unprovenanced = """
        {
          "schemaVersion": 1,
          "assessment": {
            "bootFramework": "casper",
            "deploymentStyle": "serverInstaller",
            "confidence": 0.95,
            "requiresUserReview": true,
            "filledFields": [],
            "modelIdentity": null
          }
        }
        """
        let authorityBearing = """
        {
          "schemaVersion": 1,
          "assessment": {
            "bootFramework": "casper",
            "deploymentStyle": "serverInstaller",
            "confidence": 0.95,
            "requiresUserReview": true,
            "filledFields": ["family"],
            "modelIdentity": "\(Self.modelIdentity)"
          }
        }
        """
        let unknownAuthorityField = """
        {
          "schemaVersion": 1,
          "assessment": {
            "bootFramework": "casper",
            "deploymentStyle": "serverInstaller",
            "confidence": 0.95,
            "requiresUserReview": true,
            "filledFields": [],
            "modelIdentity": "\(Self.modelIdentity)",
            "canonicalFamily": "ubuntu"
          }
        }
        """
        let unknownVersion = """
        {
          "schemaVersion": 2,
          "assessment": {
            "bootFramework": "casper",
            "deploymentStyle": "serverInstaller",
            "confidence": 0.95,
            "requiresUserReview": true,
            "filledFields": [],
            "modelIdentity": "\(Self.modelIdentity)"
          }
        }
        """
        for payload in [
            "{",
            unreviewed,
            unprovenanced,
            authorityBearing,
            unknownAuthorityField,
            unknownVersion,
        ] {
            #expect(
                GemmaVerdictEnrichment.assessment(
                    fromPersistedData: Data(payload.utf8)
                ) == nil
            )
        }
        #expect(
            GemmaVerdictEnrichment.assessment(
                fromPersistedData: Data(
                    repeating: 0,
                    count: GemmaVerdictEnrichment.maximumPersistedAssessmentBytes + 1
                )
            ) == nil
        )
    }

    @Test("client sessions round-trip with and without a failure insight")
    func clientSessionRoundTripsFailureInsight() throws {
        let decoder = JSONDecoder()
        let encoder = JSONEncoder()
        let bare = try decoder.decode(
            ClientSession.self,
            from: Data(#"{"id":"9A2E1A16-3F7A-4B8A-9F2B-000000000001","client":{"macAddress":"00:11:22:33:44:55","architecture":"unknown"},"startedAt":0,"stage":"discovered","bytesTransferred":0,"events":[]}"#.utf8)
        )
        #expect(bare.failureInsight == nil)

        let insight = GemmaFailureVerdict(
            stage: .initramfs,
            failureClass: "rootfs-not-found",
            probableCause: "cannot locate live filesystem",
            remediations: [GemmaRankedRemediation(action: .verifyHTTPRootfsURL, confidence: 0.93)],
            confidence: 0.91,
            explanation: "The kernel and initrd were delivered; the rootfs was not found."
        )
        var withInsight = bare
        withInsight.failureInsight = insight
        let decoded = try decoder.decode(ClientSession.self, from: encoder.encode(withInsight))
        #expect(decoded.failureInsight?.stage == .initramfs)
        #expect(decoded.failureInsight?.failureClass == "rootfs-not-found")
        #expect(decoded.failureInsight?.remediations.first?.action == .verifyHTTPRootfsURL)
    }

    @Test("boot modes unsupported by parser facts are dropped from the advisory assessment")
    func parserContradictedBootModesAreDropped() {
        // The bundle has no BIOS El Torito entry: the validator must strip
        // legacyBIOS before the advisory projection.
        let enriched = GemmaVerdictEnrichment.apply(
            verdict: verdict(bootModes: [.legacyBIOS, .uefiX64]),
            to: classification(),
            bundle: bundle(bios: false),
            modelIdentity: Self.modelIdentity
        )
        #expect(enriched.observedFirmware == nil)
        #expect(enriched.gemmaAssessment?.suggestedFirmwareModes == [.uefiX64])
    }

    @Test("unsafe kernel arguments are filtered before advisory persistence")
    func unsafeKernelArgumentsAreFiltered() {
        let enriched = GemmaVerdictEnrichment.apply(
            verdict: verdict(kernelArguments: ["autoinstall", "evil;rm -rf /"]),
            to: classification(),
            bundle: bundle(),
            modelIdentity: Self.modelIdentity
        )
        #expect(enriched.kernelArguments == nil)
        #expect(enriched.gemmaAssessment?.suggestedKernelArguments == ["autoinstall"])
    }

    // MARK: - ManagedLibrary seam

    private final class UnknownFamilyClassifier: ISOClassifying, @unchecked Sendable {
        func classify(
            sourceFilename: String,
            mountedAt root: URL?
        ) async throws -> ISOClassification {
            guard root != nil else {
                return ISOClassification(family: .unknown, displayName: "")
            }
            return ISOClassification(
                family: .unknown,
                displayName: "Unresolved by deterministic rules",
                architecture: .unknown,
                supportedFirmware: [],
                requiredRelativePaths: [],
                kernelArguments: nil
            )
        }
    }

    private struct StubGemmaClassifier: TestGemmaAdvisoryControlling {
        let verdict: GemmaEvidenceVerdict?
        var modelIdentity: String? { GemmaVerdictEnrichmentTests.modelIdentity }

        func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
            verdict
        }
    }

    private struct ContendedModelInvocationCounts: Equatable, Sendable {
        var classifications: Int
        var failureInterpretations: Int
    }

    private actor SuspendedFailureInterpreter: GemmaPhysicalExecutionClassifying {
        private let classificationVerdict: GemmaEvidenceVerdict
        private var counts = ContendedModelInvocationCounts(
            classifications: 0,
            failureInterpretations: 0
        )
        private var invocationWaiters: [CheckedContinuation<Void, Never>] = []
        private var releaseContinuation: CheckedContinuation<Void, Never>?
        private var released = false

        init(classificationVerdict: GemmaEvidenceVerdict) {
            self.classificationVerdict = classificationVerdict
        }

        func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
            counts.classifications += 1
            return classificationVerdict
        }

        func classifyWithPhysicalExecution(
            _ bundle: ISOEvidenceBundle
        ) async -> GemmaPhysicalExecutionOutcome<GemmaEvidenceVerdict> {
            guard !Task.isCancelled else {
                return .notInvoked(.cancelledBeforeStart, error: CancellationError())
            }
            counts.classifications += 1
            return .invokedSuccess(classificationVerdict)
        }

        func interpretSessionFailure(
            stageReached: String?,
            errorDescriptions: [String],
            kernelOutputExcerpt: String?,
            initrdOutputExcerpt: String?,
            profileDisplayName: String?
        ) async throws -> GemmaFailureVerdict? {
            counts.failureInterpretations += 1
            let waiters = invocationWaiters
            invocationWaiters.removeAll(keepingCapacity: true)
            waiters.forEach { $0.resume() }
            if !released {
                await withCheckedContinuation { continuation in
                    releaseContinuation = continuation
                }
            }
            return nil
        }

        func interpretSessionFailureWithPhysicalExecution(
            stageReached: String?,
            errorDescriptions: [String],
            kernelOutputExcerpt: String?,
            initrdOutputExcerpt: String?,
            profileDisplayName: String?
        ) async -> GemmaPhysicalExecutionOutcome<GemmaFailureVerdict> {
            guard !Task.isCancelled else {
                return .notInvoked(.cancelledBeforeStart, error: CancellationError())
            }
            counts.failureInterpretations += 1
            return .invokedAbstained
        }

        func waitUntilFailureInterpretationStarts() async {
            guard counts.failureInterpretations == 0 else { return }
            await withCheckedContinuation { continuation in
                invocationWaiters.append(continuation)
            }
        }

        func release() {
            guard !released else { return }
            released = true
            let continuation = releaseContinuation
            releaseContinuation = nil
            continuation?.resume()
        }

        func invocationCounts() -> ContendedModelInvocationCounts {
            counts
        }
    }

    private actor SuspendedEvidenceClassifier: GemmaPhysicalExecutionClassifying {
        private let classificationVerdict: GemmaEvidenceVerdict
        private var calls = 0
        private var invocationWaiters: [CheckedContinuation<Void, Never>] = []
        private var releaseContinuation: CheckedContinuation<Void, Never>?
        private var released = false

        init(classificationVerdict: GemmaEvidenceVerdict) {
            self.classificationVerdict = classificationVerdict
        }

        func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
            await performClassification()
        }

        func classifyWithPhysicalExecution(
            _ bundle: ISOEvidenceBundle
        ) async -> GemmaPhysicalExecutionOutcome<GemmaEvidenceVerdict> {
            guard !Task.isCancelled else {
                return .notInvoked(.cancelledBeforeStart, error: CancellationError())
            }
            let verdict = await performClassification()
            return Task.isCancelled
                ? .invokedCancelled
                : .invokedSuccess(verdict)
        }

        func interpretSessionFailureWithPhysicalExecution(
            stageReached: String?,
            errorDescriptions: [String],
            kernelOutputExcerpt: String?,
            initrdOutputExcerpt: String?,
            profileDisplayName: String?
        ) async -> GemmaPhysicalExecutionOutcome<GemmaFailureVerdict> {
            .notInvoked(.preflightFailed, error: nil)
        }

        private func performClassification() async -> GemmaEvidenceVerdict {
            calls += 1
            let waiters = invocationWaiters
            invocationWaiters.removeAll(keepingCapacity: true)
            waiters.forEach { $0.resume() }
            if !released {
                await withCheckedContinuation { continuation in
                    releaseContinuation = continuation
                }
            }
            return classificationVerdict
        }

        func waitUntilClassificationStarts() async {
            guard calls == 0 else { return }
            await withCheckedContinuation { continuation in
                invocationWaiters.append(continuation)
            }
        }

        func release() {
            guard !released else { return }
            released = true
            let continuation = releaseContinuation
            releaseContinuation = nil
            continuation?.resume()
        }

        func invocationCount() -> Int { calls }
    }

    private actor SuspendedControllerEntryClassifier: GemmaAdvisoryExecutionControlling {
        nonisolated let controller: GemmaAssistanceController
        private var entryWaiters: [CheckedContinuation<Void, Never>] = []
        private var releaseContinuation: CheckedContinuation<Void, Never>?
        private var entered = false
        private var released = false

        init(controller: GemmaAssistanceController) {
            self.controller = controller
        }

        nonisolated var modelIdentity: String? { controller.modelIdentity }
        nonisolated var advisoryExecutionBinding: GemmaAdvisoryExecutionBinding {
            controller.advisoryExecutionBinding
        }

        func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
            try await controller.classify(bundle)
        }

        func classify(
            _ bundle: ISOEvidenceBundle,
            boundTo executionBinding: GemmaAdvisoryExecutionBinding
        ) async -> GemmaAdvisoryControllerExecution<GemmaEvidenceVerdict> {
            entered = true
            let waiters = entryWaiters
            entryWaiters.removeAll(keepingCapacity: true)
            waiters.forEach { $0.resume() }
            if !released {
                await withCheckedContinuation { continuation in
                    releaseContinuation = continuation
                }
            }
            return await controller.classify(bundle, boundTo: executionBinding)
        }

        func interpretSessionFailure(
            stageReached: String?,
            errorDescriptions: [String],
            kernelOutputExcerpt: String?,
            initrdOutputExcerpt: String?,
            profileDisplayName: String?
        ) async throws -> GemmaFailureVerdict? {
            try await controller.interpretSessionFailure(
                stageReached: stageReached,
                errorDescriptions: errorDescriptions,
                kernelOutputExcerpt: kernelOutputExcerpt,
                initrdOutputExcerpt: initrdOutputExcerpt,
                profileDisplayName: profileDisplayName
            )
        }

        func waitUntilControllerEntryIsSuspended() async {
            guard !entered else { return }
            await withCheckedContinuation { continuation in
                entryWaiters.append(continuation)
            }
        }

        func release() {
            guard !released else { return }
            released = true
            let continuation = releaseContinuation
            releaseContinuation = nil
            continuation?.resume()
        }
    }

    private struct StubSourceMounting: DiskImageMounting {
        let mountPoint: URL

        func mountReadOnly(imageURL: URL) async throws -> MountedDiskImage {
            MountedDiskImage(
                deviceIdentifier: "disk5",
                mountPoint: mountPoint,
                sourceImageURL: imageURL
            )
        }

        func unmount(_ image: MountedDiskImage) async throws {}
    }

    private struct FailingUnmountSourceMounting: DiskImageMounting {
        struct UnmountFailed: Error {}

        let mountPoint: URL

        func mountReadOnly(imageURL: URL) async throws -> MountedDiskImage {
            MountedDiskImage(
                deviceIdentifier: "disk5",
                mountPoint: mountPoint,
                sourceImageURL: imageURL
            )
        }

        func unmount(_ image: MountedDiskImage) async throws {
            throw UnmountFailed()
        }
    }

    private actor CancellationSuspendingSourceMounting: DiskImageMounting {
        let mountPoint: URL
        private var unmountCalls = 0
        private var firstUnmountWaiters: [CheckedContinuation<Void, Never>] = []

        init(mountPoint: URL) {
            self.mountPoint = mountPoint
        }

        func mountReadOnly(imageURL: URL) async throws -> MountedDiskImage {
            MountedDiskImage(
                deviceIdentifier: "disk5",
                mountPoint: mountPoint,
                sourceImageURL: imageURL
            )
        }

        func unmount(_ image: MountedDiskImage) async throws {
            unmountCalls += 1
            if unmountCalls == 1 {
                let waiters = firstUnmountWaiters
                firstUnmountWaiters.removeAll(keepingCapacity: true)
                waiters.forEach { $0.resume() }
            }
            try await Task.sleep(for: .seconds(30))
        }

        func waitUntilFirstUnmountStarts() async {
            guard unmountCalls == 0 else { return }
            await withCheckedContinuation { continuation in
                firstUnmountWaiters.append(continuation)
            }
        }
    }

    private actor SuspendedConditionalAuditForwarder:
        GemmaAdvisoryAuditRecording,
        GemmaAdvisoryAuditConditionalRecording {
        private let journal: ServiceEventJournal
        private var conditionalCommitCount = 0
        private var commitWaiters: [CheckedContinuation<Void, Never>] = []
        private var releaseContinuation: CheckedContinuation<Void, Never>?
        private var released = false

        init(journal: ServiceEventJournal) {
            self.journal = journal
        }

        func recordGemmaAdvisoryAudit(
            _ event: GemmaAdvisoryAuditEvent,
            timestamp: Date
        ) async throws -> ServiceEvent {
            try await journal.recordGemmaAdvisoryAudit(event, timestamp: timestamp)
        }

        func commitGemmaAdvisoryAudit(
            _ request: GemmaAdvisoryAuditConditionalCommitRequest,
            currentExecutionBinding: @escaping @Sendable () -> GemmaAdvisoryExecutionBinding
        ) async throws -> GemmaAdvisoryAuditCommitReceipt {
            conditionalCommitCount += 1
            let waiters = commitWaiters
            commitWaiters.removeAll(keepingCapacity: true)
            waiters.forEach { $0.resume() }
            if !released {
                await withCheckedContinuation { continuation in
                    releaseContinuation = continuation
                }
            }
            return try await journal.commitGemmaAdvisoryAudit(
                request,
                currentExecutionBinding: currentExecutionBinding
            )
        }

        func waitUntilConditionalCommitIsSuspended() async {
            guard conditionalCommitCount == 0 else { return }
            await withCheckedContinuation { continuation in
                commitWaiters.append(continuation)
            }
        }

        func release() {
            guard !released else { return }
            released = true
            let continuation = releaseContinuation
            releaseContinuation = nil
            continuation?.resume()
        }
    }

    private struct BindingReadForwardingAuditRecorder:
        GemmaAdvisoryAuditRecording,
        GemmaAdvisoryAuditConditionalRecording {
        let journal: ServiceEventJournal
        let didReadBinding: @Sendable () -> Void

        func recordGemmaAdvisoryAudit(
            _ event: GemmaAdvisoryAuditEvent,
            timestamp: Date
        ) async throws -> ServiceEvent {
            try await journal.recordGemmaAdvisoryAudit(event, timestamp: timestamp)
        }

        func commitGemmaAdvisoryAudit(
            _ request: GemmaAdvisoryAuditConditionalCommitRequest,
            currentExecutionBinding: @escaping @Sendable () -> GemmaAdvisoryExecutionBinding
        ) async throws -> GemmaAdvisoryAuditCommitReceipt {
            try await journal.commitGemmaAdvisoryAudit(
                request,
                currentExecutionBinding: {
                    let binding = currentExecutionBinding()
                    didReadBinding()
                    return binding
                }
            )
        }
    }

    private struct FailingConditionalAuditRecorder:
        GemmaAdvisoryAuditRecording,
        GemmaAdvisoryAuditConditionalRecording {
        struct AppendFailed: Error {}

        func recordGemmaAdvisoryAudit(
            _ event: GemmaAdvisoryAuditEvent,
            timestamp: Date
        ) async throws -> ServiceEvent {
            throw AppendFailed()
        }

        func commitGemmaAdvisoryAudit(
            _ request: GemmaAdvisoryAuditConditionalCommitRequest,
            currentExecutionBinding: @escaping @Sendable () -> GemmaAdvisoryExecutionBinding
        ) async throws -> GemmaAdvisoryAuditCommitReceipt {
            throw AppendFailed()
        }
    }

    private struct MismatchedReceiptAuditRecorder:
        GemmaAdvisoryAuditRecording,
        GemmaAdvisoryAuditConditionalRecording {
        func recordGemmaAdvisoryAudit(
            _ event: GemmaAdvisoryAuditEvent,
            timestamp: Date
        ) async throws -> ServiceEvent {
            ServiceEvent(sequence: 1, timestamp: timestamp, payload: .gemmaAdvisoryAudit(event))
        }

        func commitGemmaAdvisoryAudit(
            _ request: GemmaAdvisoryAuditConditionalCommitRequest,
            currentExecutionBinding: @escaping @Sendable () -> GemmaAdvisoryExecutionBinding
        ) async throws -> GemmaAdvisoryAuditCommitReceipt {
            let mismatchedAudit = GemmaAdvisoryAuditEvent(
                attemptID: request.attemptID,
                subject: request.subject,
                operation: request.operation,
                outcome: .failedClosed,
                executionDisposition: .modelNotInvoked,
                authorityDisposition: .deterministicEvidenceOnly,
                reviewRequirement: .notApplicable,
                modelBinding: .current(
                    modelIdentitySHA256: request.executionBinding.modelIdentitySHA256
                )
            )
            let event = ServiceEvent(
                sequence: 1,
                timestamp: Date(),
                payload: .gemmaAdvisoryAudit(mismatchedAudit)
            )
            return GemmaAdvisoryAuditCommitReceipt(
                event: event,
                executionBinding: request.executionBinding,
                selection: .bindingCurrent
            )
        }
    }

    private actor TestSignal {
        private var signaled = false
        private var waiters: [CheckedContinuation<Void, Never>] = []

        func signal() {
            guard !signaled else { return }
            signaled = true
            let continuations = waiters
            waiters.removeAll(keepingCapacity: true)
            continuations.forEach { $0.resume() }
        }

        func wait() async {
            guard !signaled else { return }
            await withCheckedContinuation { continuation in
                waiters.append(continuation)
            }
        }
    }

    private static func makeISO() -> Data {
        ISO9660FixtureBuilder.makeStandardsShapedISO().image
    }

    private struct Fixture {
        let parentRoot: URL
        let libraryRoot: URL
        let observedISO: URL
        let source: LibrarySource
        let observation: DiscoveredLibraryImage
    }

    private static func makeFixture(isoData: Data = makeISO()) async throws -> Fixture {
        let parentRoot = FileManager.default.temporaryDirectory.appendingPathComponent(
            "PXEGemmaEnrichmentTests-\(UUID().uuidString)",
            isDirectory: true
        )
        let libraryRoot = parentRoot.appendingPathComponent("Library", isDirectory: true)
        _ = try ManagedLibrary(root: libraryRoot, mounter: nil)

        let sourceRoot = parentRoot.appendingPathComponent("User ISOs", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceRoot, withIntermediateDirectories: true)
        let observedISO = sourceRoot.appendingPathComponent("ubuntu-24.04.4-desktop-amd64.iso")
        try isoData.write(to: observedISO)
        let source = LibrarySource(
            id: UUID(),
            name: "Mounted-evidence ISOs",
            bookmarkData: try sourceObservationRuntimeBookmark(for: sourceRoot),
            folderDisplayHint: sourceRoot.lastPathComponent,
            availability: .available
        )
        let observation = try sourceObservationRuntimeObservation(
            id: UUID(),
            sourceID: source.id,
            fileURL: observedISO
        )
        let catalogURL = libraryRoot.appendingPathComponent("catalog.sqlite3")
        let store = CatalogStore(catalogURL: catalogURL)
        try await store.upsertLibrarySource(source)
        let scanAt = Date()
        try await store.commitLibrarySourceScan(.init(
            sourceID: source.id,
            expectedSourceRevision: source.revision,
            startedAt: scanAt,
            completedAt: scanAt,
            outcome: .completed,
            availability: .available,
            images: [observation],
            visitedEntryCount: 1
        ))
        let persistedSource = try #require(
            try await store.listLibrarySources().first { $0.id == source.id }
        )
        let persistedObservation = try #require(
            try await store.listDiscoveredLibraryImages(sourceID: source.id)
                .first { $0.id == observation.id }
        )
        return Fixture(
            parentRoot: parentRoot,
            libraryRoot: libraryRoot,
            observedISO: observedISO,
            source: persistedSource,
            observation: persistedObservation
        )
    }

    private static func makeAuditJournal(for fixture: Fixture) -> ServiceEventJournal {
        ServiceEventJournal(
            databaseURL: fixture.parentRoot.appendingPathComponent("State/service-events.sqlite3")
        )
    }

    private static func gemmaAuditEvents(
        in journal: ServiceEventJournal
    ) async throws -> [GemmaAdvisoryAuditEvent] {
        let page = try await journal.page(.init(limit: ServiceEventListingRequest.maximumLimit))
        return page.events.compactMap { event in
            guard case .gemmaAdvisoryAudit(let audit) = event.payload else { return nil }
            return audit
        }
    }

    private func makeVerifyRequest(
        fixture: Fixture
    ) throws -> LibrarySourceObservationReconciliationRequest {
        var request = LibrarySourceObservationReconciliationRequest(
            sourceID: fixture.source.id,
            observationID: fixture.observation.id,
            expectedSourceRevision: fixture.source.revision,
            bookmarkData: try sourceObservationRuntimeBookmark(for: fixture.observedISO),
            intent: .verifyOnly,
            admissionEvidence: nil
        )
        request.sourceLease = try sourceObservationRuntimeLease(
            for: request,
            observationFingerprintSHA256: fixture.observation.observationFingerprintSHA256,
            contentSHA256: nil,
            byteCount: fixture.observation.byteCount
        )
        return request
    }

    private static func enrichmentCacheEntry(
        for fixture: Fixture,
        modelIdentity: String = GemmaVerdictEnrichmentTests.modelIdentity
    ) throws -> (cache: GemmaEnrichmentCache, key: String) {
        let handle = try FileHandle(forReadingFrom: fixture.observedISO)
        defer { try? handle.close() }
        let bundle = try ISOEvidenceBundleExtractor.extract(
            from: handle,
            filename: fixture.observation.filename,
            byteCount: fixture.observation.byteCount
        )
        let key = try #require(GemmaEnrichmentCache.key(
            for: bundle,
            modelIdentity: modelIdentity
        ))
        let url = fixture.parentRoot
            .appendingPathComponent("State/gemma-enrichment-cache.json")
        return (GemmaEnrichmentCache(url: url), key)
    }

    @Test("mounted-evidence admission adds only a provenance-bound advisory assessment")
    func mountedAdmissionAddsOnlyAdvisoryAssessment() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let auditJournal = Self.makeAuditJournal(for: fixture)
        let commandID = UUID()
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let library = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: StubSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: StubGemmaClassifier(verdict: verdict()),
            gemmaAuditRecorder: auditJournal
        )

        let preparation = try await library.prepareLibrarySourceObservationReconciliation(
            fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            request: try makeVerifyRequest(fixture: fixture),
            commandID: commandID
        )
        guard case .verified(let verified) = preparation else {
            Issue.record("The verification preparation was not verified")
            return
        }
        #expect(verified.classification.family == .unknown)
        #expect(verified.classification.architecture == .unknown)
        #expect(verified.classification.kernelArguments == nil)
        #expect(verified.classification.recommendation == nil)
        #expect(verified.classification.observedFirmware == nil)
        #expect(verified.classification.supportedFirmware.isEmpty)
        #expect(verified.classification.recipeID == nil)
        #expect(verified.classification.recipePackID == nil)
        #expect(verified.classification.detectedBaseFamily == nil)
        let assessment = verified.classification.gemmaAssessment
        #expect(assessment != nil)
        #expect(assessment?.suggestedFamily == .ubuntu)
        #expect(assessment?.bootFramework == .casper)
        #expect(assessment?.confidence == 0.95)
        #expect(assessment?.requiresUserReview == true)
        #expect(assessment?.filledFields.isEmpty == true)
        #expect(assessment?.modelIdentity == Self.modelIdentity)
        let audits = try await Self.gemmaAuditEvents(in: auditJournal)
        #expect(audits.count == 1)
        let audit = try #require(audits.first)
        #expect(audit.attemptID == commandID)
        #expect(audit.subject == .sourceObservation(
            sourceID: fixture.source.id,
            observationID: fixture.observation.id
        ))
        #expect(audit.operation == .evidenceClassification)
        #expect(audit.outcome == .classifiedEvidence)
        #expect(audit.executionDisposition == .modelInvoked)
        #expect(audit.authorityDisposition == .advisorySupplement)
        #expect(audit.reviewRequirement == .required)
        #expect(audit.modelBinding == .current(modelIdentitySHA256: Self.modelIdentity))
    }

    @Test("saved On is verified only when full source verification requests advisory recognition")
    func restoredOnVerifiesAtExplicitSourceUse() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let auditJournal = Self.makeAuditJournal(for: fixture)
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let classifier = CountingGemmaClassifier(identity: Self.modelIdentity, verdict: verdict())
        let controller = GemmaAssistanceController(
            classifier: classifier, modelProbe: { .available(modelIdentity: Self.modelIdentity) }
        )
        let observed = try await controller.policyStatus()
        let restored = try await controller.restoreRequestedPolicy(.init(policy: .enabled, expectedRevision: observed.revision))
        let library = try ManagedLibrary(root: fixture.libraryRoot, classifier: UnknownFamilyClassifier(),
                                         mounter: StubSourceMounting(mountPoint: mountPoint), gemmaClassifier: controller, gemmaAuditRecorder: auditJournal)
        #expect(!restored.permitsModelInvocation)
        #expect(controller.modelIdentity == nil)
        #expect(classifier.calls == 0)
        let commandID = UUID()
        let input = try FileHandle(forReadingFrom: fixture.observedISO)
        defer { try? input.close() }
        let preparation = try await library.prepareLibrarySourceObservationReconciliation(
            fromReadOnlyFileHandle: input, request: try makeVerifyRequest(fixture: fixture), commandID: commandID
        )
        guard case .verified(let verified) = preparation else {
            Issue.record("Expected a verified deterministic source result")
            return
        }
        #expect(classifier.calls == 1)
        #expect(controller.advisoryExecutionBinding.permitsModelInvocation)
        #expect(controller.advisoryExecutionBinding.assistanceStatusRevision == restored.revision + 1)
        #expect(verified.classification.family == .unknown)
        #expect(verified.classification.supportedFirmware.isEmpty)
        #expect(verified.classification.recipeID == nil)
        #expect(verified.classification.gemmaAssessment?.requiresUserReview == true)
        #expect(verified.classification.gemmaAssessment?.modelIdentity == Self.modelIdentity)
        let events = try await Self.gemmaAuditEvents(in: auditJournal)
        #expect(events.count == 1)
        #expect(events.first?.attemptID == commandID)
        #expect(events.first?.executionDisposition == .modelInvoked)
        #expect(events.first?.authorityDisposition == .advisorySupplement)
        #expect(events.first?.modelBinding == .current(modelIdentitySHA256: Self.modelIdentity))
    }

    @Test("malformed mounted media never reaches the Gemma classifier")
    func malformedMountedMediaSkipsGemma() async throws {
        let fixture = try await Self.makeFixture(isoData: Data("not-an-iso".utf8))
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let auditJournal = Self.makeAuditJournal(for: fixture)
        let commandID = UUID()
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let classifier = CountingGemmaClassifier(
            identity: Self.modelIdentity,
            verdict: verdict()
        )
        let library = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: StubSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: classifier,
            gemmaAuditRecorder: auditJournal
        )

        let preparation = try await library.prepareLibrarySourceObservationReconciliation(
            fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            request: try makeVerifyRequest(fixture: fixture),
            commandID: commandID
        )
        guard case .verified(let verified) = preparation else {
            Issue.record("The malformed-media preparation was not verified")
            return
        }
        #expect(verified.classification.family == .unknown)
        #expect(verified.classification.gemmaAssessment == nil)
        #expect(classifier.calls == 0)
        let audits = try await Self.gemmaAuditEvents(in: auditJournal)
        #expect(audits.count == 1)
        let audit = try #require(audits.first)
        #expect(audit.attemptID == commandID)
        #expect(audit.outcome == .failedClosed)
        #expect(audit.executionDisposition == .modelNotInvoked)
        #expect(audit.authorityDisposition == .deterministicEvidenceOnly)
        #expect(audit.reviewRequirement == .notApplicable)
    }

    @Test("verify commit and reload retain only bounded advisory provenance")
    func committedAssessmentRoundTripsWithoutAuthorityMutation() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let auditJournal = Self.makeAuditJournal(for: fixture)
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let library = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: StubSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: StubGemmaClassifier(verdict: verdict(profileCompatibility: .high)),
            gemmaAuditRecorder: auditJournal
        )

        let metadataBefore = try await library.catalogMetadataSnapshot()
        let verifyPreparation = try await library.prepareLibrarySourceObservationReconciliation(
            fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            request: try makeVerifyRequest(fixture: fixture),
            commandID: UUID()
        )
        guard case .verified(let verified) = verifyPreparation else {
            Issue.record("The verification preparation was not verified")
            return
        }
        let verifiedAssessment = try #require(verified.classification.gemmaAssessment)
        #expect(verifiedAssessment.modelIdentity == Self.modelIdentity)
        #expect(verifiedAssessment.requiresUserReview)
        #expect(verifiedAssessment.filledFields.isEmpty)
        #expect(verifiedAssessment.suggestedRecipeID == nil)

        let verificationCommit = try await library.commitLibrarySourceObservationReconciliation(
            verified,
            revalidatingReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            commandID: UUID(),
            deadline: Date().addingTimeInterval(30)
        )
        #expect(verificationCommit.result.disposition == .verifiedUnmatched)

        let identity = verificationCommit.result.identity
        var admissionRequest = LibrarySourceObservationReconciliationRequest(
            sourceID: fixture.source.id,
            observationID: fixture.observation.id,
            expectedSourceRevision: verificationCommit.result.sourceRevision,
            bookmarkData: try sourceObservationRuntimeBookmark(for: fixture.observedISO),
            intent: .addReference,
            admissionEvidence: .init(identity: identity)
        )
        admissionRequest.sourceLease = try sourceObservationRuntimeLease(
            for: admissionRequest,
            observationFingerprintSHA256: identity.observationFingerprintSHA256,
            contentSHA256: identity.contentSHA256,
            byteCount: identity.verifiedByteCount
        )
        let admissionPreparation = try await library.prepareLibrarySourceObservationReconciliation(
            fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            request: admissionRequest,
            commandID: UUID()
        )
        guard case .verified(let admitted) = admissionPreparation else {
            Issue.record("The admission preparation was not verified")
            return
        }
        #expect(admitted.classification.gemmaAssessment == verifiedAssessment)
        let admissionCommit = try await library.commitLibrarySourceObservationReconciliation(
            admitted,
            revalidatingReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            commandID: UUID(),
            deadline: Date().addingTimeInterval(30)
        )
        #expect(admissionCommit.result.disposition == .admittedReferenced)

        let imageID = try #require(admissionCommit.result.canonicalImageID)
        let reopenedStore = CatalogStore(
            catalogURL: fixture.libraryRoot.appendingPathComponent("catalog.sqlite3")
        )
        let reloadedImage = try #require(
            try await reopenedStore.load().images.first { $0.id == imageID }
        )
        #expect(reloadedImage.classification.family == .unknown)
        #expect(reloadedImage.classification.architecture == .unknown)
        #expect(reloadedImage.classification.supportedFirmware.isEmpty)
        #expect(reloadedImage.classification.observedFirmware == nil)
        #expect(reloadedImage.classification.requiredRelativePaths.isEmpty)
        #expect(reloadedImage.classification.recommendation == nil)
        #expect(reloadedImage.classification.kernelArguments == nil)
        #expect(reloadedImage.classification.recipeID == nil)
        #expect(reloadedImage.classification.recipePackID == nil)
        #expect(reloadedImage.classification.recipePackVersion == nil)
        #expect(reloadedImage.classification.recipePackManifestSHA256 == nil)
        #expect(reloadedImage.classification.windowsMedia == nil)
        #expect(reloadedImage.classification.partitionLayout == nil)
        #expect(reloadedImage.classification.detectedBaseFamily == nil)
        #expect(reloadedImage.state == .actionRequired)
        #expect(reloadedImage.classification.gemmaAssessment == verifiedAssessment)
        #expect(reloadedImage.classification.gemmaAssessment?.requiresUserReview == true)
        #expect(reloadedImage.classification.gemmaAssessment?.filledFields.isEmpty == true)

        let metadataAfter = try await reopenedStore.catalogMetadataSnapshot()
        #expect(metadataAfter.profiles == metadataBefore.profiles)
        #expect(metadataAfter.recipes == metadataBefore.recipes)
        #expect(metadataAfter.evidence == metadataBefore.evidence)
        #expect(metadataAfter.profiles.isEmpty)
    }

    @Test("an absent or failing Gemma tier leaves the deterministic classification untouched")
    func absentGemmaTierLeavesClassificationUntouched() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let auditJournal = Self.makeAuditJournal(for: fixture)
        let commandID = UUID()
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let library = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: StubSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: StubGemmaClassifier(verdict: nil),
            gemmaAuditRecorder: auditJournal
        )

        let preparation = try await library.prepareLibrarySourceObservationReconciliation(
            fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            request: try makeVerifyRequest(fixture: fixture),
            commandID: commandID
        )
        guard case .verified(let verified) = preparation else {
            Issue.record("The verification preparation was not verified")
            return
        }
        #expect(verified.classification.family == .unknown)
        #expect(verified.classification.kernelArguments == nil)
        #expect(verified.classification.recommendation == nil)
        #expect(verified.classification.observedFirmware == nil)
        let audits = try await Self.gemmaAuditEvents(in: auditJournal)
        #expect(audits.count == 1)
        let audit = try #require(audits.first)
        #expect(audit.attemptID == commandID)
        #expect(audit.outcome == .abstained)
        #expect(audit.executionDisposition == .modelInvoked)
        #expect(audit.authorityDisposition == .deterministicEvidenceOnly)
        #expect(audit.reviewRequirement == .notApplicable)
    }

    @Test("a disabled Gemma policy makes zero calls and preserves deterministic classification")
    func disabledPolicyPreservesDeterministicClassification() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let classifier = CountingGemmaClassifier(
            identity: String(repeating: "d", count: 64),
            verdict: verdict()
        )
        let controller = GemmaAssistanceController(
            classifier: classifier,
            modelProbe: {
                .available(modelIdentity: String(repeating: "d", count: 64))
            }
        )
        let status = try await controller.status()
        #expect(status.policy == .disabled)
        let library = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: StubSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: controller
        )

        let preparation = try await library.prepareLibrarySourceObservationReconciliation(
            fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            request: try makeVerifyRequest(fixture: fixture),
            commandID: UUID()
        )
        guard case .verified(let verified) = preparation else {
            Issue.record("The verification preparation was not verified")
            return
        }
        #expect(verified.classification.family == .unknown)
        #expect(verified.classification.gemmaAssessment == nil)
        #expect(classifier.calls == 0)
        #expect(controller.modelIdentity == nil)
    }

    @Test("an untyped classifier cannot consume a matching cache entry")
    func untypedClassifierFailsClosedBeforeInvocation() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let auditJournal = Self.makeAuditJournal(for: fixture)
        let commandID = UUID()
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let cachedVerdict = verdict()
        let cacheEntry = try Self.enrichmentCacheEntry(for: fixture)
        cacheEntry.cache.store(cachedVerdict, forKey: cacheEntry.key)
        let classifier = UncontrolledGemmaClassifier(verdict: cachedVerdict)
        let library = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: StubSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: classifier,
            gemmaAuditRecorder: auditJournal
        )

        let preparation = try await library.prepareLibrarySourceObservationReconciliation(
            fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            request: try makeVerifyRequest(fixture: fixture),
            commandID: commandID
        )

        guard case .verified(let verified) = preparation else {
            Issue.record("The untyped-classifier verification preparation was not verified")
            return
        }
        #expect(verified.classification.gemmaAssessment == nil)
        #expect(classifier.calls == 0)
        #expect(classifier.bindingReads == 0)
        #expect(classifier.modelIdentityReads == 0)
        let audits = try await Self.gemmaAuditEvents(in: auditJournal)
        #expect(audits.count == 1)
        let audit = try #require(audits.first)
        #expect(audit.outcome == .failedClosed)
        #expect(audit.executionDisposition == .modelNotInvoked)
        #expect(audit.modelBinding.modelIdentitySHA256 == nil)
        #expect(audits.allSatisfy { $0.outcome != .cacheHit })
        #expect(cacheEntry.cache.entry(forKey: cacheEntry.key) == cachedVerdict)
    }

    @Test("a gate change before controller entry fails closed without invocation")
    func gateChangeBeforeControllerEntryFailsClosedAsNotInvoked() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let auditJournal = Self.makeAuditJournal(for: fixture)
        let commandID = UUID()
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let classifier = CountingGemmaClassifier(
            identity: Self.modelIdentity,
            verdict: verdict()
        )
        let controller = GemmaAssistanceController(
            classifier: classifier,
            modelProbe: { .available(modelIdentity: Self.modelIdentity) }
        )
        let observed = try await controller.status()
        let enabled = try await controller.setPolicy(.init(
            policy: .enabled,
            expectedRevision: observed.revision
        ))
        let suspendedEntry = SuspendedControllerEntryClassifier(controller: controller)
        let library = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: StubSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: suspendedEntry,
            gemmaAuditRecorder: auditJournal
        )
        let preparationTask = Task {
            try await library.prepareLibrarySourceObservationReconciliation(
                fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
                request: try makeVerifyRequest(fixture: fixture),
                commandID: commandID
            )
        }
        await suspendedEntry.waitUntilControllerEntryIsSuspended()

        _ = try await controller.setPolicy(.init(
            policy: .disabled,
            expectedRevision: enabled.revision
        ))
        await suspendedEntry.release()
        let preparation = try await preparationTask.value

        guard case .verified(let verified) = preparation else {
            Issue.record("The not-admitted verification preparation was not verified")
            return
        }
        #expect(verified.classification.gemmaAssessment == nil)
        #expect(classifier.calls == 0)
        let audits = try await Self.gemmaAuditEvents(in: auditJournal)
        #expect(audits.count == 1)
        let audit = try #require(audits.first)
        #expect(audit.attemptID == commandID)
        #expect(audit.outcome == .failedClosed)
        #expect(audit.executionDisposition == .modelNotInvoked)
        #expect(audit.authorityDisposition == .deterministicEvidenceOnly)
    }

    @Test("a contended model slot fails ISO enrichment before invocation without caching")
    func contendedModelSlotFailsISOEnrichmentBeforeInvocation() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let auditJournal = Self.makeAuditJournal(for: fixture)
        let commandID = UUID()
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let classifier = SuspendedFailureInterpreter(
            classificationVerdict: verdict()
        )
        let controller = GemmaAssistanceController(
            classifier: classifier,
            modelProbe: { .available(modelIdentity: Self.modelIdentity) }
        )
        let observed = try await controller.status()
        let enabled = try await controller.setPolicy(.init(
            policy: .enabled,
            expectedRevision: observed.revision
        ))
        #expect(enabled.permitsModelInvocation)
        let library = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: StubSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: controller,
            gemmaAuditRecorder: auditJournal
        )
        let occupiedSlot = Task {
            try await controller.interpretSessionFailure(
                stageReached: "http",
                errorDescriptions: ["non-cooperative failure interpretation"],
                kernelOutputExcerpt: nil,
                initrdOutputExcerpt: nil,
                profileDisplayName: nil
            )
        }
        await classifier.waitUntilFailureInterpretationStarts()

        do {
            let preparation = try await library.prepareLibrarySourceObservationReconciliation(
                fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
                request: try makeVerifyRequest(fixture: fixture),
                commandID: commandID
            )
            let countsDuringContention = await classifier.invocationCounts()
            let cacheURL = fixture.parentRoot
                .appendingPathComponent("State/gemma-enrichment-cache.json")
            let evidenceHandle = try FileHandle(forReadingFrom: fixture.observedISO)
            defer { try? evidenceHandle.close() }
            let extractedBundle = try ISOEvidenceBundleExtractor.extract(
                from: evidenceHandle,
                filename: fixture.observation.filename,
                byteCount: fixture.observation.byteCount
            )
            let cacheKey = try #require(GemmaEnrichmentCache.key(
                for: extractedBundle,
                modelIdentity: Self.modelIdentity
            ))

            await classifier.release()
            #expect(try await occupiedSlot.value == nil)

            guard case .verified(let verified) = preparation else {
                Issue.record("The contended verification preparation was not verified")
                return
            }
            #expect(verified.classification.family == .unknown)
            #expect(verified.classification.displayName == "Unresolved by deterministic rules")
            #expect(verified.classification.gemmaAssessment == nil)
            #expect(countsDuringContention == .init(
                classifications: 0,
                failureInterpretations: 1
            ))
            #expect(await classifier.invocationCounts() == countsDuringContention)

            let audits = try await Self.gemmaAuditEvents(in: auditJournal)
            #expect(audits.count == 1)
            let audit = try #require(audits.first)
            #expect(audit.attemptID == commandID)
            #expect(audit.subject == .sourceObservation(
                sourceID: fixture.source.id,
                observationID: fixture.observation.id
            ))
            #expect(audit.operation == .evidenceClassification)
            #expect(audit.outcome == .failedClosed)
            #expect(audit.executionDisposition == .modelNotInvoked)
            #expect(audit.authorityDisposition == .deterministicEvidenceOnly)
            #expect(audit.reviewRequirement == .notApplicable)
            #expect(audit.modelBinding == .current(modelIdentitySHA256: Self.modelIdentity))
            #expect(GemmaEnrichmentCache(url: cacheURL).entry(forKey: cacheKey) == nil)
        } catch {
            await classifier.release()
            occupiedSlot.cancel()
            _ = try? await occupiedSlot.value
            throw error
        }
    }

    @Test("a gate change during inference fails closed after a confirmed invocation")
    func gateChangeDuringInferenceFailsClosedAsInvoked() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let auditJournal = Self.makeAuditJournal(for: fixture)
        let commandID = UUID()
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let classifier = SuspendedEvidenceClassifier(classificationVerdict: verdict())
        let controller = GemmaAssistanceController(
            classifier: classifier,
            modelProbe: { .available(modelIdentity: Self.modelIdentity) }
        )
        let observed = try await controller.status()
        let enabled = try await controller.setPolicy(.init(
            policy: .enabled,
            expectedRevision: observed.revision
        ))
        let library = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: StubSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: controller,
            gemmaAuditRecorder: auditJournal
        )
        let preparationTask = Task {
            try await library.prepareLibrarySourceObservationReconciliation(
                fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
                request: try makeVerifyRequest(fixture: fixture),
                commandID: commandID
            )
        }
        await classifier.waitUntilClassificationStarts()

        _ = try await controller.setPolicy(.init(
            policy: .disabled,
            expectedRevision: enabled.revision
        ))
        await classifier.release()
        let preparation = try await preparationTask.value

        guard case .verified(let verified) = preparation else {
            Issue.record("The invalidated verification preparation was not verified")
            return
        }
        #expect(verified.classification.family == .unknown)
        #expect(verified.classification.gemmaAssessment == nil)
        #expect(await classifier.invocationCount() == 1)
        let audits = try await Self.gemmaAuditEvents(in: auditJournal)
        #expect(audits.count == 1)
        let audit = try #require(audits.first)
        #expect(audit.outcome == .failedClosed)
        #expect(audit.executionDisposition == .modelInvoked)
        #expect(audit.authorityDisposition == .deterministicEvidenceOnly)
        let cacheURL = fixture.parentRoot
            .appendingPathComponent("State/gemma-enrichment-cache.json")
        #expect(!FileManager.default.fileExists(atPath: cacheURL.path))
    }

    @Test("cleanup failure precedes positive audit and cache admission")
    func cleanupFailurePreventsPositiveAuditAndCacheAdmission() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let auditJournal = Self.makeAuditJournal(for: fixture)
        let commandID = UUID()
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let classifier = CountingGemmaClassifier(
            identity: Self.modelIdentity,
            verdict: verdict()
        )
        let library = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: FailingUnmountSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: classifier,
            gemmaAuditRecorder: auditJournal
        )

        let preparation = try await library.prepareLibrarySourceObservationReconciliation(
            fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            request: try makeVerifyRequest(fixture: fixture),
            commandID: commandID
        )

        guard case .verified(let verified) = preparation else {
            Issue.record("The cleanup-failed verification preparation was not verified")
            return
        }
        #expect(verified.classification.family == .unknown)
        #expect(verified.classification.gemmaAssessment == nil)
        #expect(classifier.calls == 1)
        let audits = try await Self.gemmaAuditEvents(in: auditJournal)
        #expect(audits.count == 1)
        let audit = try #require(audits.first)
        #expect(audit.attemptID == commandID)
        #expect(audit.outcome == .failedClosed)
        #expect(audit.executionDisposition == .modelInvoked)
        #expect(audit.authorityDisposition == .deterministicEvidenceOnly)
        let cacheURL = fixture.parentRoot
            .appendingPathComponent("State/gemma-enrichment-cache.json")
        #expect(!FileManager.default.fileExists(atPath: cacheURL.path))
    }

    @Test("cleanup failure replaces a deferred abstention with one invoked failure")
    func cleanupFailureBeforeAbstentionCommitFailsClosed() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let auditJournal = Self.makeAuditJournal(for: fixture)
        let commandID = UUID()
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let library = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: FailingUnmountSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: StubGemmaClassifier(verdict: nil),
            gemmaAuditRecorder: auditJournal
        )

        let preparation = try await library.prepareLibrarySourceObservationReconciliation(
            fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            request: try makeVerifyRequest(fixture: fixture),
            commandID: commandID
        )

        guard case .verified(let verified) = preparation else {
            Issue.record("The abstention-cleanup-failed preparation was not verified")
            return
        }
        #expect(verified.classification.gemmaAssessment == nil)
        let audits = try await Self.gemmaAuditEvents(in: auditJournal)
        #expect(audits.count == 1)
        let audit = try #require(audits.first)
        #expect(audit.attemptID == commandID)
        #expect(audit.outcome == .failedClosed)
        #expect(audit.executionDisposition == .modelInvoked)
        #expect(audit.authorityDisposition == .deterministicEvidenceOnly)
    }

    @Test("cancellation after candidate preparation records one failed-closed terminal event")
    func cancellationAfterPendingCandidateFailsClosed() async throws {
        enum CandidateSource: Equatable {
            case model
            case cache
        }

        for source in [CandidateSource.model, .cache] {
            let fixture = try await Self.makeFixture()
            defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
            let auditJournal = Self.makeAuditJournal(for: fixture)
            let commandID = UUID()
            let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
            try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
            let candidateVerdict = verdict()
            let cacheEntry = try Self.enrichmentCacheEntry(for: fixture)
            if source == .cache {
                cacheEntry.cache.store(candidateVerdict, forKey: cacheEntry.key)
            }
            let classifier = CountingGemmaClassifier(
                identity: Self.modelIdentity,
                verdict: candidateVerdict
            )
            let mounter = CancellationSuspendingSourceMounting(mountPoint: mountPoint)
            let library = try ManagedLibrary(
                root: fixture.libraryRoot,
                classifier: UnknownFamilyClassifier(),
                mounter: mounter,
                gemmaClassifier: classifier,
                gemmaAuditRecorder: auditJournal
            )
            let preparationTask = Task {
                try await library.prepareLibrarySourceObservationReconciliation(
                    fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
                    request: try makeVerifyRequest(fixture: fixture),
                    commandID: commandID
                )
            }
            await mounter.waitUntilFirstUnmountStarts()

            preparationTask.cancel()
            await #expect(throws: CancellationError.self) {
                try await preparationTask.value
            }

            let audits = try await Self.gemmaAuditEvents(in: auditJournal)
            #expect(audits.count == 1)
            let audit = try #require(audits.first)
            #expect(audit.attemptID == commandID)
            #expect(audit.outcome == .failedClosed)
            #expect(audit.executionDisposition == (
                source == .model ? .modelInvoked : .modelNotInvoked
            ))
            #expect(audit.authorityDisposition == .deterministicEvidenceOnly)
            if source == .model {
                #expect(classifier.calls == 1)
                #expect(cacheEntry.cache.entry(forKey: cacheEntry.key) == nil)
            } else {
                #expect(classifier.calls == 0)
                #expect(cacheEntry.cache.entry(forKey: cacheEntry.key) == candidateVerdict)
            }
        }
    }

    @Test("cancellation while conditional audit commit is suspended fails closed exactly once")
    func cancellationDuringConditionalAuditCommitFailsClosedExactlyOnce() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let auditJournal = Self.makeAuditJournal(for: fixture)
        let auditRecorder = SuspendedConditionalAuditForwarder(journal: auditJournal)
        let commandID = UUID()
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let cacheEntry = try Self.enrichmentCacheEntry(for: fixture)
        let classifier = CountingGemmaClassifier(
            identity: Self.modelIdentity,
            verdict: verdict()
        )
        let library = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: StubSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: classifier,
            gemmaAuditRecorder: auditRecorder
        )
        let preparationTask = Task {
            try await library.prepareLibrarySourceObservationReconciliation(
                fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
                request: try makeVerifyRequest(fixture: fixture),
                commandID: commandID
            )
        }
        await auditRecorder.waitUntilConditionalCommitIsSuspended()

        preparationTask.cancel()
        await auditRecorder.release()

        await #expect(throws: CancellationError.self) {
            try await preparationTask.value
        }
        #expect(classifier.calls == 1)
        #expect(cacheEntry.cache.entry(forKey: cacheEntry.key) == nil)
        let audits = try await Self.gemmaAuditEvents(in: auditJournal)
        #expect(audits.count == 1)
        let audit = try #require(audits.first)
        #expect(audit.attemptID == commandID)
        #expect(audit.subject == .sourceObservation(
            sourceID: fixture.source.id,
            observationID: fixture.observation.id
        ))
        #expect(audit.outcome == .failedClosed)
        #expect(audit.executionDisposition == .modelInvoked)
        #expect(audit.authorityDisposition == .deterministicEvidenceOnly)
        #expect(audit.reviewRequirement == .notApplicable)
    }

    @Test("a throwing Gemma tier never fails admission")
    func throwingGemmaTierNeverFailsAdmission() async throws {
        struct ThrowingClassifier: TestGemmaAdvisoryControlling {
            var modelIdentity: String? { GemmaVerdictEnrichmentTests.modelIdentity }

            func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
                throw GemmaClassificationError.invalidModelOutput("boom")
            }
        }
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let auditJournal = Self.makeAuditJournal(for: fixture)
        let commandID = UUID()
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let library = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: StubSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: ThrowingClassifier(),
            gemmaAuditRecorder: auditJournal
        )

        let preparation = try await library.prepareLibrarySourceObservationReconciliation(
            fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            request: try makeVerifyRequest(fixture: fixture),
            commandID: commandID
        )
        guard case .verified(let verified) = preparation else {
            Issue.record("The verification preparation was not verified")
            return
        }
        #expect(verified.classification.family == .unknown)
        #expect(verified.classification.gemmaAssessment == nil)
        let audits = try await Self.gemmaAuditEvents(in: auditJournal)
        #expect(audits.count == 1)
        let audit = try #require(audits.first)
        #expect(audit.attemptID == commandID)
        #expect(audit.outcome == .failedClosed)
        #expect(audit.executionDisposition == .modelInvoked)
        #expect(audit.authorityDisposition == .deterministicEvidenceOnly)
        #expect(audit.reviewRequirement == .notApplicable)
        let encodedAudit = String(decoding: try JSONEncoder().encode(audit), as: UTF8.self)
        #expect(!encodedAudit.contains("boom"))
    }

    @Test("an invalid model identity cannot apply advice and records fail closed")
    func invalidModelIdentityFailsClosed() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let auditJournal = Self.makeAuditJournal(for: fixture)
        let commandID = UUID()
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let classifier = CountingGemmaClassifier(
            identity: "invalid-model-identity",
            verdict: verdict()
        )
        let library = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: StubSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: classifier,
            gemmaAuditRecorder: auditJournal
        )

        let preparation = try await library.prepareLibrarySourceObservationReconciliation(
            fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            request: try makeVerifyRequest(fixture: fixture),
            commandID: commandID
        )
        guard case .verified(let verified) = preparation else {
            Issue.record("The verification preparation was not verified")
            return
        }
        #expect(classifier.calls == 1)
        #expect(verified.classification.gemmaAssessment == nil)
        let audits = try await Self.gemmaAuditEvents(in: auditJournal)
        #expect(audits.count == 1)
        let audit = try #require(audits.first)
        #expect(audit.attemptID == commandID)
        #expect(audit.outcome == .failedClosed)
        #expect(audit.executionDisposition == .modelInvoked)
        #expect(audit.authorityDisposition == .deterministicEvidenceOnly)
        #expect(audit.modelBinding.modelIdentitySHA256 == nil)
    }

    @Test("an unavailable audit sink prevents advisory exposure and cache admission")
    func auditFailureKeepsDeterministicClassification() async throws {
        struct ThrowingAuditRecorder: GemmaAdvisoryAuditRecording {
            struct AuditUnavailable: Error {}

            func recordGemmaAdvisoryAudit(
                _ event: GemmaAdvisoryAuditEvent,
                timestamp: Date
            ) async throws -> ServiceEvent {
                throw AuditUnavailable()
            }
        }

        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let classifier = CountingGemmaClassifier(
            identity: Self.modelIdentity,
            verdict: verdict()
        )
        let library = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: StubSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: classifier,
            gemmaAuditRecorder: ThrowingAuditRecorder()
        )

        func reconcile() async throws -> ISOClassification {
            let preparation = try await library.prepareLibrarySourceObservationReconciliation(
                fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
                request: try makeVerifyRequest(fixture: fixture),
                commandID: UUID()
            )
            guard case .verified(let verified) = preparation else {
                Issue.record("The verification preparation was not verified")
                return ISOClassification(family: .unknown, displayName: "")
            }
            return verified.classification
        }

        let first = try await reconcile()
        let second = try await reconcile()
        #expect(first.family == .unknown)
        #expect(first.gemmaAssessment == nil)
        #expect(second.gemmaAssessment == nil)
        #expect(classifier.calls == 2, "an unaudited verdict must not enter the advisory cache")
        let cacheURL = fixture.parentRoot
            .appendingPathComponent("State/gemma-enrichment-cache.json")
        #expect(!FileManager.default.fileExists(atPath: cacheURL.path))
    }

    @Test("a conditional audit append failure prevents advisory exposure and cache admission")
    func conditionalAuditAppendFailureKeepsDeterministicClassification() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let classifier = CountingGemmaClassifier(
            identity: Self.modelIdentity,
            verdict: verdict()
        )
        let library = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: StubSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: classifier,
            gemmaAuditRecorder: FailingConditionalAuditRecorder()
        )

        let preparation = try await library.prepareLibrarySourceObservationReconciliation(
            fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            request: try makeVerifyRequest(fixture: fixture),
            commandID: UUID()
        )

        guard case .verified(let verified) = preparation else {
            Issue.record("The append-failed verification preparation was not verified")
            return
        }
        #expect(verified.classification.gemmaAssessment == nil)
        #expect(classifier.calls == 1)
        let cacheURL = fixture.parentRoot
            .appendingPathComponent("State/gemma-enrichment-cache.json")
        #expect(!FileManager.default.fileExists(atPath: cacheURL.path))
    }

    @Test("a mismatched conditional audit receipt cannot authorize advisory exposure")
    func mismatchedAuditReceiptKeepsDeterministicClassification() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let classifier = CountingGemmaClassifier(
            identity: Self.modelIdentity,
            verdict: verdict()
        )
        let library = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: StubSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: classifier,
            gemmaAuditRecorder: MismatchedReceiptAuditRecorder()
        )

        let preparation = try await library.prepareLibrarySourceObservationReconciliation(
            fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            request: try makeVerifyRequest(fixture: fixture),
            commandID: UUID()
        )

        guard case .verified(let verified) = preparation else {
            Issue.record("The receipt-mismatched verification preparation was not verified")
            return
        }
        #expect(verified.classification.gemmaAssessment == nil)
        #expect(classifier.calls == 1)
        let cacheURL = fixture.parentRoot
            .appendingPathComponent("State/gemma-enrichment-cache.json")
        #expect(!FileManager.default.fileExists(atPath: cacheURL.path))
    }

    @Test("conditional audit commit rejects missing and invalid assistance revisions")
    func conditionalAuditCommitRejectsInvalidAssistanceRevisions() async throws {
        let invalidRevisions: [UInt64?] = [
            nil,
            0,
            UInt64(Int64.max) + 1,
        ]
        for revision in invalidRevisions {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(
                "PXEGemmaInvalidRevisionAudit-\(UUID().uuidString)",
                isDirectory: true
            )
            defer { try? FileManager.default.removeItem(at: root) }
            let journal = ServiceEventJournal(
                databaseURL: root.appendingPathComponent("service-events.sqlite3")
            )
            let binding = GemmaAdvisoryExecutionBinding(
                permitsModelInvocation: true,
                assistanceStatusRevision: revision,
                modelIdentitySHA256: Self.modelIdentity
            )
            let request = GemmaAdvisoryAuditConditionalCommitRequest(
                attemptID: UUID(),
                subject: .sourceObservation(sourceID: UUID(), observationID: UUID()),
                operation: .evidenceClassification,
                candidate: .cacheApplied,
                executionBinding: binding
            )

            let receipt = try await journal.commitGemmaAdvisoryAudit(
                request,
                currentExecutionBinding: { binding }
            )

            #expect(receipt.selection == .failedClosed)
            let audit: GemmaAdvisoryAuditEvent? = if case .gemmaAdvisoryAudit(let event) = receipt.event.payload {
                event
            } else {
                nil
            }
            let committedAudit = try #require(audit)
            #expect(committedAudit.outcome == .failedClosed)
            #expect(committedAudit.executionDisposition == .modelNotInvoked)
            #expect(committedAudit.authorityDisposition == .deterministicEvidenceOnly)
            let page = try await journal.page(.init(limit: 10))
            #expect(page.events.count == 1)
        }
    }

    // MARK: - Enrichment cache

    private final class CountingGemmaClassifier: TestGemmaAdvisoryControlling, @unchecked Sendable {
        private let lock = NSLock()
        private let identity: String?
        private var classifyCount = 0
        let verdict: GemmaEvidenceVerdict?

        var modelIdentity: String? { identity }
        var calls: Int { lock.withLock { classifyCount } }

        init(identity: String?, verdict: GemmaEvidenceVerdict?) {
            self.identity = identity
            self.verdict = verdict
        }

        func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
            lock.withLock { classifyCount += 1 }
            return verdict
        }
    }

    private final class UncontrolledGemmaClassifier: GemmaEvidenceClassifying, @unchecked Sendable {
        private let lock = NSLock()
        private var classifyCount = 0
        private var bindingReadCount = 0
        private var modelIdentityReadCount = 0
        let verdict: GemmaEvidenceVerdict?

        var modelIdentity: String? {
            lock.withLock {
                modelIdentityReadCount += 1
                return GemmaVerdictEnrichmentTests.modelIdentity
            }
        }
        var advisoryExecutionBinding: GemmaAdvisoryExecutionBinding {
            lock.withLock {
                bindingReadCount += 1
                return GemmaAdvisoryExecutionBinding(
                    permitsModelInvocation: true,
                    assistanceStatusRevision: 1,
                    modelIdentitySHA256: GemmaVerdictEnrichmentTests.modelIdentity
                )
            }
        }
        var calls: Int { lock.withLock { classifyCount } }
        var bindingReads: Int { lock.withLock { bindingReadCount } }
        var modelIdentityReads: Int { lock.withLock { modelIdentityReadCount } }

        init(verdict: GemmaEvidenceVerdict?) {
            self.verdict = verdict
        }

        func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
            lock.withLock { classifyCount += 1 }
            return verdict
        }
    }

    @Test("the cache round-trips verdicts and evicts oldest beyond capacity")
    func cacheRoundTripAndEviction() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("gemma-cache-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let cache = GemmaEnrichmentCache(url: url, capacity: 2)
        let verdict = verdict()
        let key = try #require(
            GemmaEnrichmentCache.key(for: bundle(), modelIdentity: "model-a")
        )
        cache.store(verdict, forKey: key)
        #expect(cache.entry(forKey: key) == verdict)
        // LRU eviction: storing two more keys evicts the first.
        let second = try #require(
            GemmaEnrichmentCache.key(for: bundle(volumeLabel: "SECOND"), modelIdentity: "model-a")
        )
        let third = try #require(
            GemmaEnrichmentCache.key(for: bundle(volumeLabel: "THIRD"), modelIdentity: "model-a")
        )
        cache.store(verdict, forKey: second)
        cache.store(verdict, forKey: third)
        #expect(cache.entry(forKey: key) == nil)
        #expect(cache.entry(forKey: second) == verdict)
        #expect(cache.entry(forKey: third) == verdict)
    }

    @Test("cache keys differ across bundles and model identities")
    func cacheKeyDifferentiation() {
        #expect(
            GemmaEnrichmentCache.key(for: bundle(), modelIdentity: "model-a")
                != GemmaEnrichmentCache.key(for: bundle(volumeLabel: "OTHER"), modelIdentity: "model-a")
        )
        #expect(
            GemmaEnrichmentCache.key(for: bundle(), modelIdentity: "model-a")
                != GemmaEnrichmentCache.key(for: bundle(), modelIdentity: "model-b")
        )
        #expect(GemmaEnrichmentCache.key(for: bundle(), modelIdentity: nil) == nil)
    }

    @Test("a cache hit skips the model on a repeated admission of the same ISO")
    func repeatedAdmissionHitsTheCache() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let auditJournal = Self.makeAuditJournal(for: fixture)
        let firstCommandID = UUID()
        let secondCommandID = UUID()
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let classifier = CountingGemmaClassifier(
            identity: Self.modelIdentity,
            verdict: verdict()
        )
        let library = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: StubSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: classifier,
            gemmaAuditRecorder: auditJournal
        )

        func reconcile(commandID: UUID) async throws -> ISOClassification {
            let preparation = try await library.prepareLibrarySourceObservationReconciliation(
                fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
                request: try makeVerifyRequest(fixture: fixture),
                commandID: commandID
            )
            guard case .verified(let verified) = preparation else {
                Issue.record("The verification preparation was not verified")
                return ISOClassification(family: .unknown, displayName: "")
            }
            return verified.classification
        }

        let first = try await reconcile(commandID: firstCommandID)
        #expect(first.family == .unknown)
        #expect(first.architecture == .unknown)
        #expect(first.recipeID == nil)
        #expect(first.gemmaAssessment?.modelIdentity == Self.modelIdentity)
        #expect(classifier.calls == 1)
        let second = try await reconcile(commandID: secondCommandID)
        #expect(second.family == .unknown)
        #expect(second.gemmaAssessment?.modelIdentity == Self.modelIdentity)
        #expect(second == first)
        #expect(classifier.calls == 1, "the second admission must reuse the cached verdict")
        let audits = try await Self.gemmaAuditEvents(in: auditJournal)
        #expect(audits.map(\.attemptID) == [firstCommandID, secondCommandID])
        #expect(audits.map(\.outcome) == [.classifiedEvidence, .cacheHit])
        #expect(audits.map(\.executionDisposition) == [.modelInvoked, .validatedCacheUsed])
        #expect(audits.allSatisfy {
            $0.subject == .sourceObservation(
                sourceID: fixture.source.id,
                observationID: fixture.observation.id
            )
        })
    }

    @Test("a binding change while cache audit waits commits one model-not-invoked failure")
    func bindingChangeWhileCacheAuditWaitsFailsClosed() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let auditJournal = Self.makeAuditJournal(for: fixture)
        let auditRecorder = SuspendedConditionalAuditForwarder(journal: auditJournal)
        let commandID = UUID()
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let cachedVerdict = verdict()
        let cacheEntry = try Self.enrichmentCacheEntry(for: fixture)
        cacheEntry.cache.store(cachedVerdict, forKey: cacheEntry.key)
        let classifier = CountingGemmaClassifier(
            identity: Self.modelIdentity,
            verdict: cachedVerdict
        )
        let controller = GemmaAssistanceController(
            classifier: classifier,
            modelProbe: { .available(modelIdentity: Self.modelIdentity) }
        )
        let observed = try await controller.status()
        let enabled = try await controller.setPolicy(.init(
            policy: .enabled,
            expectedRevision: observed.revision
        ))
        let library = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: StubSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: controller,
            gemmaAuditRecorder: auditRecorder
        )
        let preparationTask = Task {
            try await library.prepareLibrarySourceObservationReconciliation(
                fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
                request: try makeVerifyRequest(fixture: fixture),
                commandID: commandID
            )
        }
        await auditRecorder.waitUntilConditionalCommitIsSuspended()

        _ = try await controller.setPolicy(.init(
            policy: .disabled,
            expectedRevision: enabled.revision
        ))
        await auditRecorder.release()
        let preparation = try await preparationTask.value

        guard case .verified(let verified) = preparation else {
            Issue.record("The cache-invalidated verification preparation was not verified")
            return
        }
        #expect(verified.classification.gemmaAssessment == nil)
        #expect(classifier.calls == 0)
        let audits = try await Self.gemmaAuditEvents(in: auditJournal)
        #expect(audits.count == 1)
        let audit = try #require(audits.first)
        #expect(audit.attemptID == commandID)
        #expect(audit.outcome == .failedClosed)
        #expect(audit.executionDisposition == .modelNotInvoked)
        #expect(audit.authorityDisposition == .deterministicEvidenceOnly)
        #expect(audit.reviewRequirement == .notApplicable)
        #expect(cacheEntry.cache.entry(forKey: cacheEntry.key) == cachedVerdict)
    }

    @Test("the journal binding read linearizes before an overlapping disable")
    func bindingReadWinsOverlappingDisable() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let auditJournal = Self.makeAuditJournal(for: fixture)
        let commandID = UUID()
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let classifier = CountingGemmaClassifier(
            identity: Self.modelIdentity,
            verdict: verdict()
        )
        let controller = GemmaAssistanceController(
            classifier: classifier,
            modelProbe: { .available(modelIdentity: Self.modelIdentity) }
        )
        let observed = try await controller.status()
        let enabled = try await controller.setPolicy(.init(
            policy: .enabled,
            expectedRevision: observed.revision
        ))
        let disableCompleted = TestSignal()
        let auditRecorder = BindingReadForwardingAuditRecorder(
            journal: auditJournal,
            didReadBinding: {
                Task {
                    _ = try? await controller.setPolicy(.init(
                        policy: .disabled,
                        expectedRevision: enabled.revision
                    ))
                    await disableCompleted.signal()
                }
            }
        )
        let library = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: StubSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: controller,
            gemmaAuditRecorder: auditRecorder
        )

        let preparation = try await library.prepareLibrarySourceObservationReconciliation(
            fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
            request: try makeVerifyRequest(fixture: fixture),
            commandID: commandID
        )
        await disableCompleted.wait()

        guard case .verified(let verified) = preparation else {
            Issue.record("The binding-linearized verification preparation was not verified")
            return
        }
        #expect(verified.classification.gemmaAssessment != nil)
        #expect(classifier.calls == 1)
        #expect(!controller.advisoryExecutionBinding.permitsModelInvocation)
        let audits = try await Self.gemmaAuditEvents(in: auditJournal)
        #expect(audits.count == 1)
        let audit = try #require(audits.first)
        #expect(audit.attemptID == commandID)
        #expect(audit.outcome == .classifiedEvidence)
        #expect(audit.executionDisposition == .modelInvoked)
        #expect(audit.authorityDisposition == .advisorySupplement)
    }

    @Test("a model identity swap invalidates cached verdict provenance")
    func modelIdentitySwapInvalidatesCachedVerdict() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.parentRoot) }
        let auditJournal = Self.makeAuditJournal(for: fixture)
        let mountPoint = fixture.parentRoot.appendingPathComponent("mount", isDirectory: true)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)

        func reconcile(using library: ManagedLibrary) async throws -> ISOClassification {
            let preparation = try await library.prepareLibrarySourceObservationReconciliation(
                fromReadOnlyFileHandle: try FileHandle(forReadingFrom: fixture.observedISO),
                request: try makeVerifyRequest(fixture: fixture),
                commandID: UUID()
            )
            guard case .verified(let verified) = preparation else {
                Issue.record("The verification preparation was not verified")
                return ISOClassification(family: .unknown, displayName: "")
            }
            return verified.classification
        }

        let firstClassifier = CountingGemmaClassifier(
            identity: Self.modelIdentity,
            verdict: verdict(family: .ubuntu)
        )
        let firstLibrary = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: StubSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: firstClassifier,
            gemmaAuditRecorder: auditJournal
        )
        let first = try await reconcile(using: firstLibrary)
        #expect(first.family == .unknown)
        #expect(first.gemmaAssessment?.suggestedFamily == .ubuntu)
        #expect(first.gemmaAssessment?.modelIdentity == Self.modelIdentity)
        #expect(firstClassifier.calls == 1)

        let swappedClassifier = CountingGemmaClassifier(
            identity: Self.swappedModelIdentity,
            verdict: verdict(family: .fedora)
        )
        let swappedLibrary = try ManagedLibrary(
            root: fixture.libraryRoot,
            classifier: UnknownFamilyClassifier(),
            mounter: StubSourceMounting(mountPoint: mountPoint),
            gemmaClassifier: swappedClassifier,
            gemmaAuditRecorder: auditJournal
        )
        let swapped = try await reconcile(using: swappedLibrary)
        #expect(swapped.family == .unknown)
        #expect(swapped.gemmaAssessment?.suggestedFamily == .fedora)
        #expect(swapped.gemmaAssessment?.modelIdentity == Self.swappedModelIdentity)
        #expect(swappedClassifier.calls == 1, "the prior model's cache entry must not be reused")

        let repeatedSwap = try await reconcile(using: swappedLibrary)
        #expect(repeatedSwap == swapped)
        #expect(swappedClassifier.calls == 1, "the exact swapped model identity may reuse its own cache entry")
    }

    // MARK: - Tokenizer conformance vectors (landed payload)

    private struct TokenizerVectorFile: Decodable {
        struct EncodeVector: Decodable {
            let text: String
            let ids: [Int]
        }

        struct DecodeVector: Decodable {
            let ids: [Int]
            let text: String
        }

        let schemaVersion: Int
        let encode: [EncodeVector]
        let decode: [DecodeVector]
    }

    /// The conversion lane's emitted vectors live under the repo payload
    /// (git-ignored). The test is enabled only where the payload exists so
    /// the suite stays green on machines without the model.
    private static let conformancePayloadRoot: URL? = {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let root = repoRoot.appendingPathComponent(
            "Resources/App/ThirdParty/gemma-classifier",
            isDirectory: true
        )
        let marker = root.appendingPathComponent("gemma-vocab.json")
        return FileManager.default.fileExists(atPath: marker.path) ? root : nil
    }()

    @Test("tokenizer conformance vectors from the landed payload",
          .enabled(if: Self.conformancePayloadRoot != nil))
    func tokenizerConformanceVectors() throws {
        let root = try #require(Self.conformancePayloadRoot)
        let tokenizer = try GemmaTokenizer(
            contentsOf: root.appendingPathComponent("gemma-vocab.json")
        )
        let vectors = try JSONDecoder().decode(
            TokenizerVectorFile.self,
            from: Data(contentsOf: root.appendingPathComponent("tokenizer-test-vectors.json"))
        )
        #expect(vectors.schemaVersion == 1)
        for vector in vectors.encode {
            #expect(
                tokenizer.encode(vector.text) == vector.ids,
                "encode mismatch for \(String(reflecting: vector.text))"
            )
        }
        for vector in vectors.decode {
            #expect(
                tokenizer.decode(vector.ids) == vector.text,
                "decode mismatch for \(vector.ids)"
            )
        }
    }
}

private func sourceObservationRuntimeBookmark(for url: URL) throws -> Data {
    try url.bookmarkData(
        options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
        includingResourceValuesForKeys: nil,
        relativeTo: nil
    )
}

private func sourceObservationRuntimeLease(
    for request: LibrarySourceObservationReconciliationRequest,
    observationFingerprintSHA256: String,
    contentSHA256: String?,
    byteCount: Int64
) throws -> LibrarySourceLease {
    let issuedAt = Date().addingTimeInterval(-1)
    return LibrarySourceLease(
        sessionID: UUID(),
        sourceID: request.sourceID,
        sourceRevision: request.expectedSourceRevision,
        observationID: request.observationID,
        generation: 1,
        bookmarkSHA256: request.bookmarkSHA256,
        observationFingerprintSHA256: observationFingerprintSHA256,
        contentSHA256: contentSHA256,
        verifiedByteCount: byteCount,
        issuedAt: issuedAt,
        expiresAt: issuedAt.addingTimeInterval(120)
    )
}

private func sourceObservationRuntimeObservation(
    id: UUID,
    sourceID: UUID,
    fileURL: URL
) throws -> DiscoveredLibraryImage {
    let values = try fileURL.resourceValues(forKeys: [
        .fileSizeKey,
        .contentModificationDateKey,
        .fileResourceIdentifierKey,
        .volumeIdentifierKey,
    ])
    return DiscoveredLibraryImage(
        id: id,
        sourceID: sourceID,
        relativePath: fileURL.lastPathComponent,
        filename: fileURL.lastPathComponent,
        byteCount: Int64(try #require(values.fileSize)),
        modificationDate: try #require(values.contentModificationDate),
        fileResourceIdentifier: sourceObservationRuntimeArchive(values.fileResourceIdentifier),
        volumeIdentifier: sourceObservationRuntimeArchive(values.volumeIdentifier),
        discoveredAt: Date()
    )
}

private func sourceObservationRuntimeArchive(
    _ identifier: (any NSCopying & NSSecureCoding & NSObjectProtocol)?
) -> Data? {
    guard let identifier else { return nil }
    return try? NSKeyedArchiver.archivedData(
        withRootObject: identifier,
        requiringSecureCoding: true
    )
}
