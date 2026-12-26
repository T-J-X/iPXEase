import Foundation
import FoundationModels
import Observation

struct StudioSetupAssistantAvailability: Equatable, Sendable {
    let title: String
    let detail: String
    let isAvailable: Bool
    static let available = Self(title: "On-device advice available", detail: "Apple's on-device model can prioritize these verified setup choices when you request advice. This is separate from AI-assisted media recognition.", isAvailable: true)
    static let busy = Self(title: "Previous advice request is finishing", detail: "Another on-device advice request must finish before you can generate new advice. Guided checks and profile review remain available.", isAvailable: false)
}

/// Shared by sessions using the same physical provider. Dismissing a sheet
/// revokes its result, but does not release this reservation before work returns.
@MainActor
@Observable
final class StudioSetupAdviceAdmission {
    private var ownerID: UUID?

    var isBusy: Bool { ownerID != nil }

    func isOwned(by requestID: UUID?) -> Bool {
        guard let requestID else { return false }
        return ownerID == requestID
    }

    func acquire(for requestID: UUID) -> Bool {
        guard ownerID == nil else { return false }
        ownerID = requestID
        return true
    }

    func release(for requestID: UUID) {
        guard ownerID == requestID else { return }
        ownerID = nil
    }
}

@MainActor
protocol StudioSetupAdviceGenerating {
    var availability: StudioSetupAssistantAvailability { get }
    var requestAdmission: StudioSetupAdviceAdmission { get }
    func generate(context: StudioSetupAssistantContext) async throws -> StudioSetupAssistantAdvice
}

@Generable
private struct StudioGeneratedSetupRecommendation {
    @Guide(description: "An exact option ID from offeredChoices. Select only a currently offered operator action.")
    var optionID: String
    @Guide(description: "Copy the selected option's exact reasonFactID. This identifies the supplied verified fact that explains that action.")
    var reasonFactID: String
}

@Generable
private struct StudioGeneratedSetupAdvice {
    @Guide(description: "One to four unique offered choices ordered by usefulness. Prioritize unresolved prerequisites using their supplied facts; do not invent IDs or reasons.", .count(1...4))
    var recommendations: [StudioGeneratedSetupRecommendation]
}

@MainActor
struct StudioSystemSetupAdviceGenerator: StudioSetupAdviceGenerating {
    private static let sharedRequestAdmission = StudioSetupAdviceAdmission()
    var requestAdmission: StudioSetupAdviceAdmission { Self.sharedRequestAdmission }

    var availability: StudioSetupAssistantAvailability {
        switch SystemLanguageModel.default.availability {
        case .available: .available
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible:
                .init(title: "On-device advice unavailable", detail: "This Mac does not support the Apple on-device model. Guided setup and profile drafts remain available.", isAvailable: false)
            case .appleIntelligenceNotEnabled:
                .init(title: "Apple Intelligence is off", detail: "Enable Apple Intelligence in macOS System Settings to request on-device advice. Guided setup works without it.", isAvailable: false)
            case .modelNotReady:
                .init(title: "On-device model is not ready", detail: "macOS is preparing the Apple Intelligence model. You can use the guided checks now and request advice later.", isAvailable: false)
            @unknown default:
                .init(title: "On-device advice unavailable", detail: "macOS cannot currently provide on-device model advice. Guided setup remains available.", isAvailable: false)
            }
        }
    }

    func generate(context: StudioSetupAssistantContext) async throws -> StudioSetupAssistantAdvice {
        guard availability.isAvailable else { throw StudioSetupAssistantError.unavailable(availability.detail) }
        try Task.checkCancellation()
        let session = LanguageModelSession(model: .default, instructions: """
        Prioritize the currently offered IPXease setup choices using only supplied verified facts.
        Return one to four unique recommendations. Copy each offered option ID and its exact
        reasonFactID; the app will render the explanation from that fact. Prefer unresolved
        prerequisites over ordinary draft review. Not-run, running, needs-attention, stale and
        unavailable preflight states are distinct; only passed means a current passing result.
        The offered choices are operator actions. You cannot execute tools, change or save a
        profile, enable or publish it, or start services. The proposed draft says nothing about
        existing saved profiles or published menus. Do not supply prose, commands or extra facts.
        """)
        let response = try await session.respond(
            to: Self.prompt(for: context), generating: StudioGeneratedSetupAdvice.self,
            options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 300)
        )
        try Task.checkCancellation()
        return try StudioSetupAssistantAdvice(recommendations: response.content.recommendations.map {
            .init(optionID: $0.optionID, reasonFactID: $0.reasonFactID)
        }).validated(for: .make(context: context))
    }

    /// Strict projection: no image names, paths, filenames, metadata strings,
    /// kernel arguments, passwords, SMB tokens, or media contents are sent.
    static func prompt(for context: StudioSetupAssistantContext) throws -> String {
        struct Option: Encodable { let id: String; let title: String; let detail: String; let reasonFactID: String }
        struct Fact: Encodable { let id: String; let status: String; let detail: String }
        struct Facts: Encodable {
            let imageFamily: String
            let sourceReadiness: String
            let validatedFirmware: [String]
            let referencedSource: Bool
            let installGoal: String
            let requestedFirmware: String
            let wiredInterfaceSelected: Bool
            let currentPreflightState: String
            let proposedProfileState: String
            let existingSavedProfileState: String
            let offeredChoices: [Option]
            let verifiedFacts: [Fact]
        }
        let plan = StudioSetupAssistantPlan.make(context: context)
        let facts = Facts(
            imageFamily: context.image?.family.rawValue ?? "No image selected",
            sourceReadiness: context.image?.readiness.rawValue ?? "No image selected",
            validatedFirmware: context.image?.supportedFirmware.map(\.rawValue) ?? [],
            referencedSource: context.image?.isReferencedOnly ?? false,
            installGoal: context.goal.rawValue,
            requestedFirmware: context.firmwareTarget.rawValue,
            wiredInterfaceSelected: context.hasWiredInterface,
            currentPreflightState: context.preflightState.rawValue,
            proposedProfileState: context.image == nil ? "imageSelectionRequired"
                : plan.canReviewDraft ? "unsavedDisabledDraft" : "draftReviewBlockedByPrerequisites",
            existingSavedProfileState: "unknown",
            offeredChoices: plan.adviceOptions.map {
                Option(id: $0.id, title: $0.title, detail: $0.detail, reasonFactID: $0.reasonFactID)
            },
            verifiedFacts: plan.adviceFacts.map {
                let status: String
                switch $0.status {
                case .ready: status = "ready"
                case .attention: status = "attention"
                case .information: status = "information"
                }
                return Fact(id: $0.id, status: status, detail: $0.detail)
            }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(facts)
        guard data.count <= 8_192 else { throw StudioSetupAssistantError.invalidAdvice }
        return String(decoding: data, as: UTF8.self)
    }
}

/// Creating or updating this session never invokes a model. Only the explicit
/// Generate action does; deterministic plans are always available.
@MainActor
@Observable
final class StudioSetupAssistantSession {
    private(set) var context: StudioSetupAssistantContext
    private(set) var advice: StudioSetupAssistantAdvice?
    private(set) var failure: String?
    private(set) var isGenerating = false
    private(set) var isCancelling = false
    var plan: StudioSetupAssistantPlan { .make(context: context) }
    var availability: StudioSetupAssistantAvailability {
        let admission = generator.requestAdmission
        if admission.isBusy, !admission.isOwned(by: activeRequestID) { return .busy }
        return generator.availability
    }
    @ObservationIgnored private let generator: any StudioSetupAdviceGenerating
    @ObservationIgnored private let generationTimeout: Duration
    @ObservationIgnored private var requestID: UUID?
    /// Result authority and owned work are separate: cancellation invalidates
    /// output immediately, but a provider can take time to return.
    @ObservationIgnored private var activeRequestID: UUID?
    @ObservationIgnored private var inferenceTask: Task<Void, Never>?
    @ObservationIgnored private var timeoutTask: Task<Void, Never>?

    init(
        context: StudioSetupAssistantContext,
        generator: any StudioSetupAdviceGenerating = StudioSystemSetupAdviceGenerator(),
        generationTimeout: Duration = .seconds(30)
    ) {
        self.context = context
        self.generator = generator
        self.generationTimeout = generationTimeout
    }

    func updateContext(_ context: StudioSetupAssistantContext) {
        guard self.context != context else { return }
        cancel()
        self.context = context
        advice = nil
        failure = nil
    }

    func generateAdvice() {
        guard !isGenerating else { return }
        guard availability.isAvailable else {
            failure = availability.detail
            return
        }
        let id = UUID()
        let admission = generator.requestAdmission
        guard admission.acquire(for: id) else {
            failure = StudioSetupAssistantAvailability.busy.detail
            return
        }
        let capturedContext = context
        requestID = id
        activeRequestID = id
        advice = nil
        failure = nil
        isGenerating = true
        isCancelling = false
        inferenceTask = Task { [weak self] in
            // Capture the provider reservation separately from the sheet. Even
            // cancellation before this task begins must release its exact owner.
            defer { admission.release(for: id) }
            guard let self else { return }
            defer {
                if activeRequestID == id {
                    activeRequestID = nil
                    isGenerating = false
                    isCancelling = false
                    inferenceTask = nil
                    timeoutTask?.cancel()
                    timeoutTask = nil
                }
            }
            do {
                try Task.checkCancellation()
                let generated = try await generator.generate(context: capturedContext)
                try Task.checkCancellation()
                guard requestID == id, context == capturedContext, availability.isAvailable else { return }
                advice = try generated.validated(for: .make(context: capturedContext))
            } catch is CancellationError {
                // Input changes and closing the sheet are ordinary cancellation.
            } catch {
                guard requestID == id, context == capturedContext else { return }
                failure = error.localizedDescription
            }
        }
        timeoutTask = Task { [weak self] in
            guard let self else { return }
            do { try await Task.sleep(for: generationTimeout) } catch { return }
            guard requestID == id, activeRequestID == id else { return }
            cancel()
            failure = "On-device advice took too long. Cancellation was requested; you can use the guided checks and review a profile while the request finishes."
        }
    }

    func cancel() {
        requestID = nil
        inferenceTask?.cancel()
        timeoutTask?.cancel()
        timeoutTask = nil
        // Retain admission until generate() actually returns. Input changes,
        // sheet dismissal and timeout must not overlap a replacement request.
        if activeRequestID != nil {
            isCancelling = true
        }
    }
}
