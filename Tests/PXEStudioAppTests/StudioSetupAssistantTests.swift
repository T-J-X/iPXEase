import Foundation
import Observation
import PXECore
import Testing
@testable import PXEStudioApp

@MainActor
@Suite("Optional setup assistant")
struct StudioSetupAssistantTests {
    @Test("opening, changing inputs, and reviewing a draft never invoke a model")
    func guidanceIsUsefulWithoutInference() throws {
        let generator = SetupAdviceGeneratorStub()
        let session = StudioSetupAssistantSession(
            context: .init(image: nil, catalogRevision: 1), generator: generator
        )
        #expect(session.plan.options.contains { $0.id == "chooseImage" })
        #expect(!session.plan.canReviewDraft)
        session.updateContext(.init(image: setupAssistantImage(), catalogRevision: 2))
        let draft = try session.plan.makeDisabledDraft(sortOrder: 4)
        #expect(!draft.isEnabled)
        #expect(!draft.isDefault)
        #expect(draft.sortOrder == 4)
        #expect(draft.imageID == session.context.image?.id)
        #expect(generator.callCount == 0)
        #expect(session.advice == nil)
    }

    @Test("model unavailability keeps deterministic guidance and invokes nothing")
    func unavailableModelDoesNotBlockSetup() throws {
        let generator = SetupAdviceGeneratorStub()
        generator.availability = .init(title: "Unavailable", detail: "Apple Intelligence is off.", isAvailable: false)
        let session = StudioSetupAssistantSession(
            context: .init(image: setupAssistantImage(), catalogRevision: 1), generator: generator
        )
        session.generateAdvice()
        #expect(generator.callCount == 0)
        #expect(!session.isGenerating)
        #expect(session.failure == generator.availability.detail)
        #expect(session.plan.canReviewDraft)
        #expect(try !session.plan.makeDisabledDraft().isEnabled)
    }

    @Test("only bounded unique actions with their exact fact bindings are accepted")
    func generatedOutputIsValidated() throws {
        let plan = StudioSetupAssistantPlan.make(context: .init(image: nil, catalogRevision: 1))
        let accepted = try StudioSetupAssistantAdvice(
            recommendations: [
                .init(optionID: "chooseNetwork", reasonFactID: "network"),
                .init(optionID: "chooseImage", reasonFactID: "media"),
            ]
        ).validated(for: plan)
        #expect(accepted.nextOptionIDs == ["chooseNetwork", "chooseImage"])
        #expect(accepted.explanation.contains("1. Choose a wired interface: Select the wired interface connected to the client network."))
        #expect(accepted.explanation.contains("2. Choose installation media: Add or select installation media to build a profile draft."))
        #expect(accepted.explanation.contains(StudioSetupAssistantPreflightState.notRun.detail))
        #expect(try accepted.validated(for: plan) == accepted)
        let invalid: [StudioSetupAssistantAdvice] = [
            .init(recommendations: [.init(optionID: "startServer", reasonFactID: "preflight")]),
            .init(recommendations: [
                .init(optionID: "chooseImage", reasonFactID: "media"),
                .init(optionID: "chooseImage", reasonFactID: "media"),
            ]),
            .init(recommendations: []),
            .init(recommendations: [
                .init(optionID: "chooseImage", reasonFactID: "media"),
                .init(optionID: "chooseNetwork", reasonFactID: "network"),
                .init(optionID: "runPreflight", reasonFactID: "preflight"),
                .init(optionID: "reviewProfile", reasonFactID: "draft"),
                .init(optionID: "prepareImage", reasonFactID: "media"),
            ]),
            .init(recommendations: [.init(optionID: "chooseImage", reasonFactID: "preflight")]),
            .init(recommendations: [.init(optionID: "chooseImage", reasonFactID: "inventedFact")]),
        ]
        for advice in invalid {
            #expect(throws: StudioSetupAssistantError.invalidAdvice) { try advice.validated(for: plan) }
        }
    }

    @Test("rendered advice preserves every exact preflight state instead of inferring failure")
    func preflightStatesRemainExact() throws {
        let mapping: [(StudioPreflightState, StudioSetupAssistantPreflightState)] = [
            (.notRun, .notRun), (.running, .running), (.passed, .passed),
            (.needsAttention, .needsAttention), (.stale, .stale), (.unavailable, .unavailable),
        ]
        for (actual, projected) in mapping {
            #expect(StudioSetupAssistantPreflightState(actual) == projected)
            let context = StudioSetupAssistantContext(
                image: setupAssistantImage(), catalogRevision: 1, hasWiredInterface: true,
                preflightState: projected
            )
            let plan = StudioSetupAssistantPlan.make(context: context)
            let recommendation = projected == .passed
                ? StudioSetupAssistantRecommendation(optionID: "reviewProfile", reasonFactID: "draft")
                : StudioSetupAssistantRecommendation(optionID: "runPreflight", reasonFactID: "preflight")
            let advice = try StudioSetupAssistantAdvice(recommendations: [recommendation]).validated(for: plan)
            #expect(advice.explanation.contains(projected.detail))
            #expect(advice.explanation.utf8.count <= 1_200)
            #expect(!advice.explanation.contains("preflight failed"))
            #expect(!advice.explanation.contains("no actions are available"))
            let prompt = try StudioSystemSetupAdviceGenerator.prompt(for: context)
            let facts = try #require(JSONSerialization.jsonObject(with: Data(prompt.utf8)) as? [String: Any])
            #expect(facts["currentPreflightState"] as? String == projected.rawValue)
            #expect(facts["currentPreflightPassed"] == nil)
        }
    }

    @Test("a blocked editor action and its draft fact are excluded from model advice")
    func blockedDraftIsExcludedFromAdviceChoices() throws {
        var image = setupAssistantImage()
        image.supportedFirmware = [.legacyBIOS]
        let context = StudioSetupAssistantContext(
            image: image, catalogRevision: 1, firmwareTarget: .uefi,
            hasWiredInterface: true, preflightState: .passed
        )
        let plan = StudioSetupAssistantPlan.make(context: context)
        #expect(plan.options.contains { $0.id == "reviewProfile" })
        #expect(!plan.adviceOptions.contains { $0.id == "reviewProfile" })
        #expect(!plan.adviceFacts.contains { $0.id == "draft" })
        let blocked = StudioSetupAssistantAdvice(recommendations: [.init(optionID: "reviewProfile", reasonFactID: "draft")])
        #expect(throws: StudioSetupAssistantError.invalidAdvice) { try blocked.validated(for: plan) }
        let offered = try StudioSetupAssistantAdvice(recommendations: [.init(optionID: "reviewFirmware", reasonFactID: "firmware")]).validated(for: plan)
        #expect(offered.explanation.contains("The requested firmware is not validated for this media."))
        let prompt = try StudioSystemSetupAdviceGenerator.prompt(for: context)
        let facts = try #require(JSONSerialization.jsonObject(with: Data(prompt.utf8)) as? [String: Any])
        let choices = try #require(facts["offeredChoices"] as? [[String: Any]])
        #expect(!choices.contains { $0["id"] as? String == "reviewProfile" })
        #expect(choices.allSatisfy { $0["reasonFactID"] as? String != nil })
    }

    @Test("an invalid provider result is surfaced without replacing guidance")
    func invalidProviderResultIsRejected() async {
        let generator = SetupAdviceGeneratorStub()
        generator.result = .init(recommendations: [.init(optionID: "inventedCommand", reasonFactID: "media")])
        let session = StudioSetupAssistantSession(
            context: .init(image: nil, catalogRevision: 1), generator: generator
        )
        session.generateAdvice()
        #expect(await awaitSetupCondition { !session.isGenerating })
        #expect(generator.callCount == 1)
        #expect(session.advice == nil)
        #expect(session.failure == StudioSetupAssistantError.invalidAdvice.localizedDescription)
        #expect(session.plan.options.contains { $0.id == "chooseImage" })
    }

    @Test("late cancelled results cannot replace advice for a newer catalog context")
    func staleInferenceCannotApplyOrFinishANewerRequest() async throws {
        let generator = SetupAdviceGeneratorStub()
        generator.suspends = true
        let session = StudioSetupAssistantSession(
            context: .init(image: nil, catalogRevision: 1), generator: generator
        )
        defer { session.cancel(); generator.completeAllPending() }
        session.generateAdvice()
        session.generateAdvice()
        try #require(await awaitSetupCondition { generator.pending.count == 1 })
        #expect(generator.callCount == 1)
        session.updateContext(.init(image: setupAssistantImage(), catalogRevision: 2))
        session.generateAdvice()
        #expect(generator.callCount == 1)
        #expect(session.isGenerating)
        #expect(session.isCancelling)
        #expect(session.plan.canReviewDraft)
        #expect(try !session.plan.makeDisabledDraft().isEnabled)
        try #require(generator.resumePending(0, returning: .init(recommendations: [.init(optionID: "chooseImage", reasonFactID: "media")])))
        try #require(await awaitSetupCondition { !session.isGenerating })
        #expect(session.advice == nil)
        #expect(!session.isCancelling)
        session.generateAdvice()
        try #require(await awaitSetupCondition { generator.pending.count == 2 })
        try #require(generator.resumePending(1, returning: .init(recommendations: [.init(optionID: "runPreflight", reasonFactID: "preflight")])))
        #expect(await awaitSetupCondition { !session.isGenerating })
        #expect(session.advice?.nextOptionIDs == ["runPreflight"])
        #expect(session.advice?.explanation.contains(StudioSetupAssistantPreflightState.notRun.detail) == true)
        #expect(session.context.catalogRevision == 2)
        session.updateContext(.init(image: setupAssistantImage(), catalogRevision: 3))
        #expect(session.advice == nil)
    }

    @Test("an exact preflight-state change cancels old advice even at the same catalog revision")
    func preflightChangeInvalidatesPendingAdvice() async throws {
        let generator = SetupAdviceGeneratorStub()
        generator.suspends = true
        var context = StudioSetupAssistantContext(
            image: setupAssistantImage(), catalogRevision: 1, hasWiredInterface: true,
            preflightState: .notRun
        )
        let session = StudioSetupAssistantSession(context: context, generator: generator)
        defer { session.cancel(); generator.completeAllPending() }
        session.generateAdvice()
        try #require(await awaitSetupCondition { generator.pending.count == 1 })
        context.preflightState = .needsAttention
        session.updateContext(context)
        session.generateAdvice()
        #expect(generator.callCount == 1)
        #expect(session.isGenerating)
        #expect(session.isCancelling)
        let recommendation = StudioSetupAssistantAdvice(recommendations: [.init(optionID: "runPreflight", reasonFactID: "preflight")])
        try #require(generator.resumePending(0, returning: recommendation))
        try #require(await awaitSetupCondition { !session.isGenerating })
        #expect(generator.completedCount == 1)
        #expect(session.advice == nil)
        session.generateAdvice()
        try #require(await awaitSetupCondition { generator.pending.count == 2 })
        try #require(generator.resumePending(1, returning: recommendation))
        #expect(await awaitSetupCondition { !session.isGenerating })
        #expect(session.advice?.explanation.contains(StudioSetupAssistantPreflightState.needsAttention.detail) == true)
        #expect(session.advice?.explanation.contains(StudioSetupAssistantPreflightState.notRun.detail) == false)
        #expect(session.context.catalogRevision == 1)
    }

    @Test("on-device model availability is rechecked before displaying an in-flight result")
    func availabilityLossRejectsPendingAdviceWithoutAutomaticRetry() async throws {
        let generator = SetupAdviceGeneratorStub()
        generator.suspends = true
        let session = StudioSetupAssistantSession(
            context: .init(image: nil, catalogRevision: 1), generator: generator
        )
        defer { session.cancel(); generator.completeAllPending() }
        session.generateAdvice()
        try #require(await awaitSetupCondition { generator.pending.count == 1 })
        generator.availability = .init(title: "Unavailable", detail: "Apple Intelligence is off.", isAvailable: false)
        try #require(generator.resumePending(0, returning: generator.result))
        #expect(await awaitSetupCondition { !session.isGenerating })
        #expect(session.advice == nil)
        #expect(generator.callCount == 1)
        #expect(session.plan.options.contains { $0.id == "chooseImage" })
        session.generateAdvice()
        #expect(session.failure == generator.availability.detail)
        #expect(generator.callCount == 1)
    }

    @Test("explicit cancellation discards a provider which ignores cancellation")
    func explicitCancellationRejectsLateOutput() async throws {
        let generator = SetupAdviceGeneratorStub()
        generator.suspends = true
        let session = StudioSetupAssistantSession(
            context: .init(image: nil, catalogRevision: 1), generator: generator
        )
        defer { session.cancel(); generator.completeAllPending() }
        session.generateAdvice()
        try #require(await awaitSetupCondition { generator.pending.count == 1 })
        session.cancel()
        #expect(session.isGenerating)
        #expect(session.isCancelling)
        session.generateAdvice()
        #expect(generator.callCount == 1)
        try #require(generator.resumePending(0, returning: .init(recommendations: [.init(optionID: "chooseImage", reasonFactID: "media")])))
        try #require(await awaitSetupCondition { !session.isGenerating })
        #expect(generator.completedCount == 1)
        #expect(!session.isCancelling)
        #expect(session.advice == nil)
        #expect(session.failure == nil)
    }

    @Test("cancelling before generation starts invokes no provider")
    func cancelledBeforeStartInvokesNothing() async throws {
        let generator = SetupAdviceGeneratorStub()
        let session = StudioSetupAssistantSession(
            context: .init(image: setupAssistantImage(), catalogRevision: 1), generator: generator
        )
        defer { session.cancel(); generator.completeAllPending() }
        session.generateAdvice()
        #expect(generator.requestAdmission.isBusy)
        session.cancel()
        try #require(await awaitSetupCondition { !session.isGenerating })
        #expect(!generator.requestAdmission.isBusy)
        #expect(generator.callCount == 0)
        #expect(session.advice == nil)
        #expect(!session.isCancelling)
        #expect(session.plan.canReviewDraft)
    }

    @Test("a bounded timeout retains provider admission while guided setup remains usable")
    func timeoutRetainsAdmissionUntilProviderReturns() async throws {
        let generator = SetupAdviceGeneratorStub()
        generator.suspends = true
        let session = StudioSetupAssistantSession(
            context: .init(image: nil, catalogRevision: 1), generator: generator,
            generationTimeout: .milliseconds(30)
        )
        defer { session.cancel(); generator.completeAllPending() }
        session.generateAdvice()
        try #require(await awaitSetupCondition { generator.pending.count == 1 })
        try #require(await awaitSetupCondition { session.failure != nil })
        #expect(session.isGenerating)
        #expect(session.isCancelling)
        session.generateAdvice()
        #expect(generator.callCount == 1)
        #expect(session.plan.options.contains { $0.id == "chooseImage" })
        try #require(generator.resumePending(0, returning: .init(recommendations: [.init(optionID: "chooseImage", reasonFactID: "media")])))
        try #require(await awaitSetupCondition { !session.isGenerating })
        #expect(generator.completedCount == 1)
        #expect(!session.isCancelling)
        #expect(session.advice == nil)
    }

    @Test("a reopened sheet cannot overlap cancelled or timed-out advice from the same provider", arguments: [false, true])
    func newSessionRetainsProviderAdmissionAfterCancellation(timesOut: Bool) async throws {
        let admission = StudioSetupAdviceAdmission()
        let previousGenerator = SetupAdviceGeneratorStub(requestAdmission: admission)
        let reopenedGenerator = SetupAdviceGeneratorStub(requestAdmission: admission)
        previousGenerator.suspends = true
        reopenedGenerator.suspends = true
        let previous = StudioSetupAssistantSession(
            context: .init(image: setupAssistantImage(), catalogRevision: 1),
            generator: previousGenerator,
            generationTimeout: timesOut ? .milliseconds(30) : .seconds(30)
        )
        let reopened = StudioSetupAssistantSession(
            context: .init(image: setupAssistantImage(), catalogRevision: 2),
            generator: reopenedGenerator
        )
        do {
            previous.generateAdvice()
            try #require(await awaitSetupCondition { previousGenerator.pending.count == 1 })
            if timesOut {
                try #require(await awaitSetupCondition { previous.isCancelling })
            } else {
                previous.cancel()
            }
            #expect(previous.isGenerating)
            #expect(admission.isBusy)
            #expect(!reopened.availability.isAvailable)
            #expect(reopened.availability == .busy)
            #expect(reopened.plan.canReviewDraft)
            #expect(try !reopened.plan.makeDisabledDraft().isEnabled)
            let availabilityChange = SetupAdviceAvailabilityObservation()
            withObservationTracking {
                _ = reopened.availability
            } onChange: {
                Task { @MainActor in availabilityChange.didChange = true }
            }
            reopened.generateAdvice()
            #expect(reopenedGenerator.callCount == 0)
            #expect(!reopened.isGenerating)
            #expect(reopened.failure == StudioSetupAssistantAvailability.busy.detail)

            let previousResumed = previousGenerator.resumePending(0, returning: previousGenerator.result)
            try #require(previousResumed)
            try #require(await awaitSetupCondition {
                !previous.isGenerating && !admission.isBusy && availabilityChange.didChange
            })
            #expect(previous.advice == nil)
            #expect(previousGenerator.completedCount == 1)
            #expect(reopened.availability.isAvailable)

            reopened.generateAdvice()
            try #require(await awaitSetupCondition { reopenedGenerator.pending.count == 1 })
            let reopenedResumed = reopenedGenerator.resumePending(0, returning: reopenedGenerator.result)
            try #require(reopenedResumed)
            try #require(await awaitSetupCondition { !reopened.isGenerating })
            #expect(reopened.advice?.nextOptionIDs == ["runPreflight"])
            #expect(reopened.failure == nil)
            #expect(reopenedGenerator.callCount == 1)
            #expect(!admission.isBusy)
        } catch {
            previous.cancel()
            reopened.cancel()
            previousGenerator.completeAllPending()
            reopenedGenerator.completeAllPending()
            #expect(await awaitSetupCondition { !previous.isGenerating && !reopened.isGenerating && !admission.isBusy })
            throw error
        }
        previous.cancel()
        reopened.cancel()
        previousGenerator.completeAllPending()
        reopenedGenerator.completeAllPending()
        #expect(await awaitSetupCondition { !previous.isGenerating && !reopened.isGenerating && !admission.isBusy })
    }

    @Test("default Apple generators share admission while independent test providers remain isolated")
    func providerAdmissionScopeIsExplicit() async throws {
        #expect(StudioSystemSetupAdviceGenerator().requestAdmission === StudioSystemSetupAdviceGenerator().requestAdmission)
        let drainingGenerator = SetupAdviceGeneratorStub()
        let independentGenerator = SetupAdviceGeneratorStub()
        #expect(drainingGenerator.requestAdmission !== independentGenerator.requestAdmission)
        drainingGenerator.suspends = true
        let context = StudioSetupAssistantContext(image: setupAssistantImage(), catalogRevision: 1)
        let draining = StudioSetupAssistantSession(context: context, generator: drainingGenerator)
        let independent = StudioSetupAssistantSession(context: context, generator: independentGenerator)
        do {
            draining.generateAdvice()
            try #require(await awaitSetupCondition { drainingGenerator.pending.count == 1 })
            draining.cancel()
            independent.generateAdvice()
            try #require(await awaitSetupCondition { !independent.isGenerating })
            #expect(independentGenerator.callCount == 1)
            #expect(independent.advice?.nextOptionIDs == ["runPreflight"])
            #expect(draining.isGenerating)
            #expect(drainingGenerator.requestAdmission.isBusy)
        } catch {
            draining.cancel()
            independent.cancel()
            drainingGenerator.completeAllPending()
            independentGenerator.completeAllPending()
            #expect(await awaitSetupCondition { !draining.isGenerating && !independent.isGenerating })
            throw error
        }
        draining.cancel()
        independent.cancel()
        drainingGenerator.completeAllPending()
        independentGenerator.completeAllPending()
        #expect(await awaitSetupCondition { !draining.isGenerating && !independent.isGenerating })
        #expect(!drainingGenerator.requestAdmission.isBusy)
    }

    @Test("the native prompt excludes private media data and distinguishes a draft from unknown saved profiles")
    func modelInputIsOnlyBoundedHostFacts() throws {
        var image = setupAssistantImage()
        image.name = "PRIVATE_IMAGE_NAME"
        image.release = "PRIVATE_RELEASE"
        image.architecture = "PRIVATE_ARCHITECTURE"
        image.note = "PRIVATE_PASSWORD"
        image.sourceFilename = "/PRIVATE_PATH/source.iso"
        image.metadata = ["PRIVATE_KEY": "PRIVATE_SMB_TOKEN"]
        image.kernelArguments = ["PRIVATE_KERNEL_SECRET"]
        let prompt = try StudioSystemSetupAdviceGenerator.prompt(for: .init(
            image: image, catalogRevision: 1, firmwareTarget: .uefi
        ))
        for privateValue in ["PRIVATE_IMAGE_NAME", "PRIVATE_RELEASE", "PRIVATE_ARCHITECTURE", "PRIVATE_PASSWORD", "PRIVATE_PATH", "PRIVATE_KEY", "PRIVATE_SMB_TOKEN", "PRIVATE_KERNEL_SECRET"] {
            #expect(!prompt.contains(privateValue))
        }
        #expect(prompt.contains("validatedFirmware"))
        #expect(prompt.contains("offeredChoices"))
        #expect(prompt.contains("reasonFactID"))
        #expect(prompt.contains("verifiedFacts"))
        #expect(prompt.utf8.count < 8_192)
        let facts = try #require(JSONSerialization.jsonObject(with: Data(prompt.utf8)) as? [String: Any])
        #expect(facts["proposedProfileState"] as? String == "unsavedDisabledDraft")
        #expect(facts["existingSavedProfileState"] as? String == "unknown")
        #expect(facts["enabledProfileCount"] == nil, "Omitted catalog facts must not become a zero enabled-profile count.")
    }

    @Test("drafts preserve deterministic firmware and never turn an AI suggestion into authority")
    func reviewedDraftDoesNotPromoteAuthority() throws {
        var image = setupAssistantImage()
        image.readiness = .actionRequired
        image.family = .custom
        image.kernelArguments = ["ip=dhcp", ";"]
        image.assessment = .init(
            suggestedFamily: .archLinux, suggestedFirmwareModes: [.legacyBIOS],
            suggestedKernelArguments: ["unsafe=generated"], confidence: 0.99, requiresUserReview: false
        )
        let plan = StudioSetupAssistantPlan.make(context: .init(
            image: image, catalogRevision: 1, firmwareTarget: .uefi
        ))
        let draft = try plan.makeDisabledDraft()
        #expect(draft.allowedFirmware == [.uefiX64])
        #expect(draft.customization?.firmwareIntent == [.uefiX64])
        #expect(draft.customization?.family == .custom)
        #expect(draft.kernelArguments == ["ip=dhcp"])
        #expect(!draft.isEnabled)
        #expect(!draft.isDefault)
        #expect(draft.customScript == nil)
        #expect(draft.unattendedPayload == nil)
        #expect(plan.context.image?.readiness == .actionRequired)
        #expect(plan.checks.first { $0.id == "media" }?.status == .attention)
        image.supportedFirmware = []
        let unknown = StudioSetupAssistantPlan.make(context: .init(image: image, catalogRevision: 1))
        #expect(try unknown.makeDisabledDraft().allowedFirmware.isEmpty)
    }

    @Test("unsupported firmware and automation give remedies rather than invented support")
    func unsupportedTargetsHaveConcreteChoices() {
        var image = setupAssistantImage()
        image.supportedFirmware = [.legacyBIOS]
        let firmware = StudioSetupAssistantPlan.make(context: .init(
            image: image, catalogRevision: 1, firmwareTarget: .uefi
        ))
        #expect(!firmware.canReviewDraft)
        #expect(firmware.options.contains { $0.id == "reviewFirmware" })
        #expect(throws: StudioSetupAssistantError.unsupportedFirmware) { try firmware.makeDisabledDraft() }
        image.family = .custom
        image.readiness = .actionRequired
        let automated = StudioSetupAssistantPlan.make(context: .init(
            image: image, catalogRevision: 1, goal: .unattended
        ))
        #expect(!automated.canReviewDraft)
        #expect(automated.options.contains { $0.id == "reviewAutomation" })
        #expect(throws: StudioSetupAssistantError.automationUnavailable) { try automated.makeDisabledDraft() }
    }
}

@MainActor
private final class SetupAdviceAvailabilityObservation {
    var didChange = false
}

@MainActor
private final class SetupAdviceGeneratorStub: StudioSetupAdviceGenerating {
    let requestAdmission: StudioSetupAdviceAdmission
    var availability: StudioSetupAssistantAvailability = .available
    var result = StudioSetupAssistantAdvice(recommendations: [.init(optionID: "runPreflight", reasonFactID: "preflight")])
    var suspends = false
    private(set) var callCount = 0
    private(set) var completedCount = 0
    private(set) var pending: [CheckedContinuation<StudioSetupAssistantAdvice, Never>] = []
    private var resumedIndices: Set<Int> = []

    init(requestAdmission: StudioSetupAdviceAdmission = StudioSetupAdviceAdmission()) {
        self.requestAdmission = requestAdmission
    }

    func resumePending(_ index: Int, returning advice: StudioSetupAssistantAdvice) -> Bool {
        guard pending.indices.contains(index), resumedIndices.insert(index).inserted else { return false }
        pending[index].resume(returning: advice)
        return true
    }

    func completeAllPending() {
        for index in pending.indices where !resumedIndices.contains(index) {
            _ = resumePending(index, returning: result)
        }
    }

    func generate(context: StudioSetupAssistantContext) async throws -> StudioSetupAssistantAdvice {
        callCount += 1
        let advice: StudioSetupAssistantAdvice
        if suspends {
            advice = await withCheckedContinuation { pending.append($0) }
        } else {
            advice = result
        }
        completedCount += 1
        return advice
    }
}

private func setupAssistantImage() -> StudioBootImage {
    .init(
        id: UUID(uuidString: "AC000000-0000-0000-0000-000000000001")!,
        name: "Synthetic setup fixture", release: "24.04", family: .ubuntu,
        architecture: "x86_64", sizeBytes: 4_096, readiness: .ready, secureBoot: false,
        supportedFirmware: [.uefiX64], kernelArguments: ["ip=dhcp"],
        checksum: String(repeating: "0", count: 64), importedAt: Date(timeIntervalSince1970: 0)
    )
}

@MainActor
private func awaitSetupCondition(_ predicate: @MainActor () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now.advanced(by: .seconds(2))
    while !predicate(), ContinuousClock.now < deadline {
        try? await Task.sleep(for: .milliseconds(5))
    }
    return predicate()
}
