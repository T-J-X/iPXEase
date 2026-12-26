import Foundation
import PXECore
import PXEServiceKit
import Testing
@testable import PXEStudioApp

@Suite("Gemma selected image request lifecycle", .serialized)
@MainActor
struct StudioGemmaImageIdentificationTests {
    @Test("pending cancellation remains visible ahead of stale results and ordinary cancellation status")
    func pendingCancellationIsTruthful() {
        let pending = StudioGemmaImageIdentificationPresentation.resolve(
            result: nil, failure: "Identification cancelled.", isRunning: true,
            wasCancelled: true, requestedPolicy: .enabled, isCancelling: true
        )
        #expect(pending.title == "Finishing cancellation…")
        #expect(pending.detail.contains("Profile review remains available"))
        #expect(!pending.detail.contains("stopped"))
        #expect(!pending.offersSettings)
        let finished = StudioGemmaImageIdentificationPresentation.resolve(
            result: nil, failure: nil, isRunning: false,
            wasCancelled: true, requestedPolicy: .enabled
        )
        #expect(finished.title == "Identification cancelled")
        #expect(finished.detail.contains("No suggestions were applied"))
    }

    @Test("unknown-enabled permission admits explicit use; the verified revision and transient result are shown")
    func firstExplicitUseAcceptsAdvancedVerifiedRevision() async throws {
        let fixture = try await makeModel()
        let image = try #require(fixture.model.selectedImage)
        let images = fixture.model.snapshot.images
        let profiles = fixture.model.snapshot.profiles
        #expect(fixture.model.gemmaImageIdentificationAvailability(for: image.id).isEnabled)
        #expect(fixture.service.gemmaImageIdentificationRequests.isEmpty)
        fixture.service.gemmaImageIdentificationHandler = { id, digest, size in
            Self.result(imageID: id, digest: digest, size: size)
        }
        fixture.model.identifyImageWithGemma(id: image.id)
        try await waitUntil { !fixture.model.isIdentifyingImageWithGemma }
        let result = try #require(fixture.model.gemmaIdentificationResult(for: image.id))
        #expect(result.disposition == .assessment)
        #expect(result.policyRevision == 3)
        #expect(fixture.model.gemmaAssistanceStatus?.revision == 3)
        #expect(fixture.service.gemmaImageIdentificationRequests.count == 1)
        #expect(fixture.model.snapshot.images == images)
        #expect(fixture.model.snapshot.profiles == profiles)
        #expect(fixture.service.upsertProfileCalls.isEmpty)
        #expect(fixture.service.profileEnabledCalls.isEmpty)
    }

    @Test("cancelling before the owned recognition task starts invokes no service request")
    func cancellationBeforeStartInvokesNothing() async throws {
        let fixture = try await makeModel()
        let image = try #require(fixture.model.selectedImage)
        fixture.model.identifyImageWithGemma(id: image.id)
        fixture.model.cancelGemmaImageIdentification()
        try await waitUntil { !fixture.model.isIdentifyingImageWithGemma }
        #expect(fixture.service.gemmaImageIdentificationRequests.isEmpty)
        #expect(!fixture.model.isCancellingImageWithGemma)
        #expect(fixture.model.gemmaIdentificationWasCancelled)
        #expect(fixture.model.gemmaIdentificationResult(for: image.id) == nil)
    }

    @Test("bounded inspection errors reach the selected image without producing advice or changing boot settings",
          arguments: [ISOEvidenceBundleExtractor.ExtractionError.notISO9660,
                      .resourceLimitExceeded, .unreadable, .malformedVolumeDescriptor])
    func inspectionFailureRemainsActionable(error: ISOEvidenceBundleExtractor.ExtractionError) async throws {
        let fixture = try await makeModel()
        let image = try #require(fixture.model.selectedImage)
        let images = fixture.model.snapshot.images
        let profiles = fixture.model.snapshot.profiles
        let message = try #require(error.errorDescription)
        fixture.service.gemmaImageIdentificationHandler = { _, _, _ in throw error }

        fixture.model.identifyImageWithGemma(id: image.id)
        try await waitUntil { !fixture.model.isIdentifyingImageWithGemma }

        let failure = try #require(fixture.model.gemmaIdentificationFailure(for: image.id))
        #expect(failure == message)
        let presentation = StudioGemmaImageIdentificationPresentation.resolve(
            result: fixture.model.gemmaIdentificationResult(for: image.id),
            failure: failure, isRunning: false, wasCancelled: false,
            requestedPolicy: .enabled
        )
        #expect(presentation.detail == message)
        #expect(fixture.model.gemmaIdentificationResult(for: image.id) == nil)
        #expect(fixture.service.gemmaImageIdentificationRequests.count == 1)
        #expect(fixture.model.snapshot.images == images)
        #expect(fixture.model.snapshot.profiles == profiles)
        #expect(fixture.service.upsertProfileCalls.isEmpty)
        #expect(fixture.service.profileEnabledCalls.isEmpty)
    }

    @Test("local cancel has no invented catalog binding and ignores a late noncooperative reply")
    func cancelDiscardsLateReply() async throws {
        let fixture = try await makeModel()
        let image = try #require(fixture.model.selectedImage)
        let gate = RecognitionReplyPause()
        fixture.service.gemmaImageIdentificationHandler = { id, digest, size in
            await gate.wait()
            return Self.result(imageID: id, digest: digest, size: size)
        }
        fixture.model.identifyImageWithGemma(id: image.id)
        do {
            try await gate.waitUntilEntered()
            fixture.model.cancelGemmaImageIdentification()
            #expect(fixture.model.isIdentifyingImageWithGemma)
            #expect(fixture.model.isCancellingImageWithGemma)
            #expect(!fixture.model.gemmaImageIdentificationAvailability(for: image.id).isEnabled)
            fixture.model.identifyImageWithGemma(id: image.id)
            #expect(fixture.service.gemmaImageIdentificationRequests.count == 1)
            #expect(fixture.model.gemmaIdentificationWasCancelled)
            #expect(fixture.model.gemmaIdentificationResult(for: image.id) == nil)
            #expect(fixture.model.gemmaIdentificationFailure(for: image.id) != nil)
            await gate.release()
            try await waitUntil { !fixture.model.isIdentifyingImageWithGemma }
            #expect(fixture.model.gemmaIdentificationResult(for: image.id) == nil)
            #expect(fixture.model.gemmaIdentificationWasCancelled)
            fixture.model.snapshot.images[0].checksum = String(repeating: "d", count: 64)
            #expect(fixture.model.gemmaIdentificationFailure(for: image.id) == nil)
        } catch {
            fixture.model.cancelGemmaImageIdentification(clearResult: true)
            await gate.release()
            throw error
        }
    }

    @Test("selection or policy changes discard late replies without restoring permission",
          arguments: [false, true])
    func changedOperatorIntentDiscardsReply(changePolicy: Bool) async throws {
        let fixture = try await makeModel()
        let image = try #require(fixture.model.selectedImage)
        let gate = RecognitionReplyPause()
        fixture.service.gemmaImageIdentificationHandler = { id, digest, size in
            await gate.wait()
            return Self.result(imageID: id, digest: digest, size: size)
        }
        fixture.model.identifyImageWithGemma(id: image.id)
        do {
            try await gate.waitUntilEntered()
            if changePolicy {
                fixture.model.gemmaAssistanceRequestedPolicy = .disabled
            } else {
                fixture.model.selectedImageIDs = []
            }
            await gate.release()
            try await waitUntil { !fixture.model.isIdentifyingImageWithGemma }
            #expect(!fixture.model.isIdentifyingImageWithGemma)
            #expect(fixture.model.gemmaIdentificationResult(for: image.id) == nil)
            #expect(fixture.model.gemmaIdentificationFailure(for: image.id) == nil)
            if changePolicy { #expect(fixture.model.gemmaAssistanceRequestedPolicy == .disabled) }
        } catch {
            fixture.model.cancelGemmaImageIdentification(clearResult: true)
            await gate.release()
            throw error
        }
    }

    @Test("same-ID media facts and misbound response identities cannot expose advice",
          arguments: [false, true])
    func changedFactsOrWrongResponseDiscardReply(wrongResponse: Bool) async throws {
        let fixture = try await makeModel()
        let image = try #require(fixture.model.selectedImage)
        let gate = RecognitionReplyPause()
        fixture.service.gemmaImageIdentificationHandler = { id, digest, size in
            await gate.wait()
            return Self.result(imageID: wrongResponse ? UUID() : id, digest: digest, size: size)
        }
        fixture.model.identifyImageWithGemma(id: image.id)
        do {
            try await gate.waitUntilEntered()
            if !wrongResponse { fixture.model.snapshot.images[0].readiness = .unsupported }
            await gate.release()
            try await waitUntil { !fixture.model.isIdentifyingImageWithGemma }
            #expect(fixture.model.gemmaIdentificationResult(for: image.id) == nil)
        } catch {
            fixture.model.cancelGemmaImageIdentification(clearResult: true)
            await gate.release()
            throw error
        }
    }

    @Test("a cancelled provider retains admission until its late error returns, then a new request can succeed")
    func cancelledErrorDrainsBeforeNewRequest() async throws {
        let fixture = try await makeModel()
        let image = try #require(fixture.model.selectedImage)
        let gate = RecognitionReplyPause()
        fixture.service.gemmaImageIdentificationHandler = { id, digest, size in
            await gate.wait()
            throw RecognitionModelTestError.oldFailure
        }
        fixture.model.identifyImageWithGemma(id: image.id)
        do {
            try await gate.waitUntilEntered()
            fixture.model.cancelGemmaImageIdentification()
            fixture.service.gemmaImageIdentificationHandler = { id, digest, size in
                Self.result(imageID: id, digest: digest, size: size)
            }
            fixture.model.identifyImageWithGemma(id: image.id)
            #expect(fixture.model.isIdentifyingImageWithGemma)
            #expect(fixture.model.isCancellingImageWithGemma)
            #expect(fixture.service.gemmaImageIdentificationRequests.count == 1)
            await gate.release()
            try await waitUntil { !fixture.model.isIdentifyingImageWithGemma }
            #expect(fixture.model.gemmaIdentificationResult(for: image.id) == nil)
            #expect(!fixture.model.isCancellingImageWithGemma)
            fixture.model.identifyImageWithGemma(id: image.id)
            try await waitUntil { !fixture.model.isIdentifyingImageWithGemma }
            #expect(fixture.service.gemmaImageIdentificationRequests.count == 2)
            #expect(fixture.model.gemmaIdentificationResult(for: image.id)?.disposition == .assessment)
            #expect(fixture.model.gemmaIdentificationFailure(for: image.id) == nil)
        } catch {
            fixture.model.cancelGemmaImageIdentification(clearResult: true)
            await gate.release()
            throw error
        }
    }

    private func makeModel() async throws -> (model: StudioAppModel, service: StudioServiceStub) {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        var snapshot = StudioSnapshot.empty
        snapshot.images = [.init(id: UUID(), name: "Unrecognised ISO", release: "",
                                 family: .custom, architecture: "unknown", sizeBytes: 524_288,
                                 readiness: .actionRequired, secureBoot: false,
                                 checksum: String(repeating: "a", count: 64), importedAt: .now)]
        service.initialSnapshot = snapshot
        service.gemmaAssistancePolicyStatusHandler = { call in
            call == 1
                ? .init(policy: .enabled, availability: .unknown,
                        detail: "Model availability has not been checked.", revision: 2)
                : .init(policy: .enabled, availability: .available,
                        modelIdentity: String(repeating: "c", count: 64), revision: 3)
        }
        let model = StudioAppModel(service: service,
                                   preferencesStore: VolatileStudioPreferencesStore(.init(gemmaAssistancePolicy: .enabled)),
                                   interfaceDiscovery: { [] })
        model.restoreSavedGemmaAssistancePolicy()
        try await waitUntil { !model.isUpdatingGemmaAssistance }
        #expect(model.gemmaAssistanceStatus?.revision == 2)
        #expect(service.gemmaAssistanceStatusCalls == 0)
        #expect(service.gemmaImageIdentificationRequests.isEmpty)
        return (model, service)
    }

    private static func result(imageID: UUID, digest: String, size: Int64) -> GemmaImageIdentificationResult {
        .init(request: .init(imageID: imageID, expectedCatalogRevision: 7,
                             expectedSHA256: digest, expectedByteCount: size),
              disposition: .assessment,
              assessment: .init(suggestedFamily: .ubuntu, suggestedArchitecture: .x86_64,
                                explanation: "Review the observed media layout.", confidence: 0.99,
                                requiresUserReview: true, filledFields: [],
                                modelIdentity: String(repeating: "c", count: 64)),
              modelWasInvoked: true, policyRevision: 3)
    }

    private func waitUntil(_ predicate: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !predicate() {
            guard ContinuousClock.now < deadline else { throw RecognitionModelTestError.timeout }
            try await Task.sleep(for: .milliseconds(5))
        }
    }


}

private enum RecognitionModelTestError: Error { case oldFailure, timeout }

private actor RecognitionReplyPause {
    private var entered = false
    private var released = false
    private var replyContinuation: CheckedContinuation<Void, Never>?
    func wait() async {
        entered = true
        if !released { await withCheckedContinuation { replyContinuation = $0 } }
    }
    func waitUntilEntered() async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !entered {
            guard ContinuousClock.now < deadline else { throw RecognitionModelTestError.timeout }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
    func release() {
        released = true
        replyContinuation?.resume()
        replyContinuation = nil
    }
}
