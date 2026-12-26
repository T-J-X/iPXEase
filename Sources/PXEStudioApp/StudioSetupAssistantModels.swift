import Foundation
import PXECore

enum StudioSetupAssistantGoal: String, CaseIterable, Identifiable, Hashable, Sendable {
    case manual
    case unattended
    var id: Self { self }
    var title: String { self == .manual ? "Attended installation" : "Unattended installation" }
}

enum StudioSetupAssistantFirmwareTarget: String, CaseIterable, Identifiable, Hashable, Sendable {
    case automatic
    case bios
    case uefi
    var id: Self { self }
    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .bios: "Legacy BIOS"
        case .uefi: "UEFI x86-64"
        }
    }
    var mode: PXECore.FirmwareMode? {
        switch self {
        case .automatic: nil
        case .bios: .legacyBIOS
        case .uefi: .uefiX64
        }
    }
}

enum StudioSetupAssistantPreflightState: String, CaseIterable, Sendable {
    case notRun, running, passed, needsAttention, stale, unavailable

    init(_ state: StudioPreflightState) {
        switch state {
        case .notRun: self = .notRun
        case .running: self = .running
        case .passed: self = .passed
        case .needsAttention: self = .needsAttention
        case .stale: self = .stale
        case .unavailable: self = .unavailable
        }
    }

    var detail: String {
        switch self {
        case .notRun: "Current preflight has not run. Run checks for the selected network configuration before starting network boot."
        case .running: "Current preflight is running. Review its result before starting network boot."
        case .passed: "The app reports a current passing preflight. Starting the server remains an explicit operator action."
        case .needsAttention: "Current preflight needs attention. Review the diagnostic findings before starting network boot."
        case .stale: "Current preflight is stale. Run checks again for the current network configuration."
        case .unavailable: "Current preflight is unavailable. Review the diagnostics connection before starting network boot."
        }
    }
}

/// The full image stays on the host for draft construction. Model input is
/// separately projected into enum facts and host-owned choices only.
struct StudioSetupAssistantContext: Equatable, Sendable {
    let image: StudioBootImage?
    let catalogRevision: Int
    var goal: StudioSetupAssistantGoal = .manual
    var firmwareTarget: StudioSetupAssistantFirmwareTarget = .automatic
    var hasWiredInterface = false
    var preflightState: StudioSetupAssistantPreflightState = .notRun
}

struct StudioSetupAssistantCheck: Identifiable, Equatable, Sendable {
    enum Status: Equatable, Sendable { case ready, attention, information }
    let id: String
    let title: String
    let detail: String
    let status: Status
}

struct StudioSetupAssistantOption: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let detail: String
    let destination: StudioDestination?
    let reasonFactID: String
}

enum StudioSetupAssistantError: Error, LocalizedError, Equatable {
    case noImage
    case unsupportedFirmware
    case automationUnavailable
    case invalidAdvice
    case unavailable(String)

    var errorDescription: String? {
        switch self {
        case .noImage: "Choose an image before reviewing a profile draft."
        case .unsupportedFirmware: "The selected firmware has not been validated for this media. Choose its validated firmware or review the image first."
        case .automationUnavailable: "This image has no supported unattended configuration. Review an attended profile or prepare a supported image first."
        case .invalidAdvice: "The on-device advice did not match the available setup choices. The guided checks remain available."
        case .unavailable(let detail): detail
        }
    }
}

struct StudioSetupAssistantPlan: Sendable {
    let context: StudioSetupAssistantContext
    let checks: [StudioSetupAssistantCheck]
    let options: [StudioSetupAssistantOption]
    @MainActor var canReviewDraft: Bool {
        context.image != nil
            && (context.firmwareTarget.mode.map { context.image?.supportedFirmware.contains($0) == true } ?? true)
            && (context.goal == .manual || context.image.flatMap {
                StudioProfileEditorPolicy.automatedInstallReference(for: $0)
            } != nil)
    }

    /// The editor action can be visible but blocked by firmware or unattended
    /// prerequisites. Advice may rank only actions the current plan can offer.
    @MainActor var adviceOptions: [StudioSetupAssistantOption] {
        options.filter { $0.id != "reviewProfile" || canReviewDraft }
    }

    @MainActor var adviceFacts: [StudioSetupAssistantCheck] {
        guard canReviewDraft else { return checks }
        return checks + [
            .init(id: "draft", title: "Profile review", detail: "Review firmware and installation settings in an unsaved, disabled draft before saving. Advice does not enable or publish profiles or start services.", status: .information),
        ]
    }

    @MainActor
    static func make(context: StudioSetupAssistantContext) -> Self {
        var checks: [StudioSetupAssistantCheck] = []
        var options: [StudioSetupAssistantOption] = []
        func add(_ id: String, _ title: String, _ detail: String, _ destination: StudioDestination, reason: String) {
            options.append(.init(id: id, title: title, detail: detail, destination: destination, reasonFactID: reason))
        }
        if let image = context.image {
            let ready = image.readiness == .ready
            checks.append(.init(id: "media", title: "Image source checks", detail: ready
                ? "Local source checks are ready. Boot and installation support still require the ordinary readiness and publication checks."
                : "This image needs preparation or review before it can be enabled for clients.", status: ready ? .ready : .attention))
            if !ready { add("prepareImage", "Review and prepare the image", "Resolve the image's preparation requirements in Image Library.", .images, reason: "media") }
            let matchesFirmware = context.firmwareTarget.mode.map { image.supportedFirmware.contains($0) }
                ?? !image.supportedFirmware.isEmpty
            checks.append(.init(id: "firmware", title: "Client firmware", detail: matchesFirmware
                ? "The selected firmware is within this media's validated modes."
                : "The requested firmware is not validated for this media. Review its modes before changing the profile.", status: matchesFirmware ? .ready : .attention))
            if !matchesFirmware { add("reviewFirmware", "Review firmware compatibility", "Choose only firmware validated for the selected media.", .profiles, reason: "firmware") }
            if context.goal == .unattended {
                let supported = StudioProfileEditorPolicy.automatedInstallReference(for: image) != nil
                checks.append(.init(id: "automation", title: "Unattended configuration", detail: supported
                    ? "A supported configuration adapter is available. Review every installation setting in the profile editor."
                    : "No supported unattended adapter is available for this image. Choose an attended profile or prepare supported media.", status: supported ? .information : .attention))
                if !supported { add("reviewAutomation", "Review unattended support", "Use an attended profile until a supported unattended adapter is available.", .profiles, reason: "automation") }
            }
            add("reviewProfile", "Review a disabled profile draft", "Review firmware and installation settings in the editor before saving. The assistant does not enable or publish profiles.", .profiles, reason: "draft")
        } else {
            checks.append(.init(id: "media", title: "Choose an image", detail: "Add or select installation media to build a profile draft.", status: .attention))
            add("chooseImage", "Choose installation media", "Select a real image from Image Library.", .images, reason: "media")
        }
        checks.append(.init(id: "network", title: "Wired network", detail: context.hasWiredInterface
            ? "A wired interface is selected. Preflight must still validate its current binding."
            : "Select the wired interface connected to the client network.", status: context.hasWiredInterface ? .information : .attention))
        if !context.hasWiredInterface { add("chooseNetwork", "Choose a wired interface", "Select the client network in Network & Services.", .network, reason: "network") }
        checks.append(.init(id: "preflight", title: "Current preflight", detail: context.preflightState.detail,
                            status: context.preflightState == .passed ? .ready : .attention))
        if context.preflightState != .passed {
            add("runPreflight", "Run current checks", "Run or review current diagnostics before starting network boot.", .diagnostics, reason: "preflight")
        }
        return Self(context: context, checks: checks, options: options)
    }

    /// A review artifact only. No catalog, service, source, or publication is
    /// mutated here, and generated advice cannot supply draft fields.
    @MainActor
    func makeDisabledDraft(sortOrder: Int = 0) throws -> PXECore.BootProfile {
        guard var image = context.image else { throw StudioSetupAssistantError.noImage }
        image.assessment = nil
        var draft = StudioProfileEditorPolicy.draft(for: image, sortOrder: sortOrder)
        draft.allowedFirmware = image.supportedFirmware
        if let mode = context.firmwareTarget.mode {
            guard image.supportedFirmware.contains(mode) else { throw StudioSetupAssistantError.unsupportedFirmware }
            draft.allowedFirmware = [mode]
        }
        draft.kernelArguments = image.kernelArguments.filter(IPXEScriptRenderer.isSafeKernelArgument)
        if context.goal == .unattended {
            guard let reference = StudioProfileEditorPolicy.automatedInstallReference(for: image) else {
                throw StudioSetupAssistantError.automationUnavailable
            }
            draft.installMode = .automated
            draft.automatedInstall = reference
            // Passwords, disk policy, and answer-file fields are reviewed in
            // the ordinary editor; the assistant supplies none of them.
            draft.unattendedPayload = nil
        }
        draft.isEnabled = false
        draft.isDefault = false
        draft.customScript = nil
        draft.customization?.firmwareIntent = draft.allowedFirmware
        return draft
    }
}

struct StudioSetupAssistantRecommendation: Equatable, Sendable {
    let optionID: String
    let reasonFactID: String
}

struct StudioSetupAssistantAdvice: Equatable, Sendable {
    let recommendations: [StudioSetupAssistantRecommendation]
    let explanation: String
    var nextOptionIDs: [String] { recommendations.map(\.optionID) }

    init(recommendations: [StudioSetupAssistantRecommendation]) {
        self.recommendations = recommendations
        explanation = ""
    }

    private init(recommendations: [StudioSetupAssistantRecommendation], explanation: String) {
        self.recommendations = recommendations
        self.explanation = explanation
    }

    /// Model output supplies priority only. Every displayed reason comes from
    /// its exact current host-owned fact binding; no generated prose is shown.
    @MainActor
    func validated(for plan: StudioSetupAssistantPlan) throws -> Self {
        guard (1...4).contains(recommendations.count),
              Set(nextOptionIDs).count == recommendations.count else {
            throw StudioSetupAssistantError.invalidAdvice
        }
        var reasons: [String] = []
        for (index, recommendation) in recommendations.enumerated() {
            guard let option = plan.adviceOptions.first(where: { $0.id == recommendation.optionID }),
                  option.reasonFactID == recommendation.reasonFactID,
                  let fact = plan.adviceFacts.first(where: { $0.id == recommendation.reasonFactID }) else {
                throw StudioSetupAssistantError.invalidAdvice
            }
            reasons.append("\(index + 1). \(option.title): \(fact.detail)")
        }
        let includesPreflight = recommendations.contains { $0.reasonFactID == "preflight" }
        let sections = includesPreflight ? reasons : [plan.context.preflightState.detail] + reasons
        let text = sections.joined(separator: "\n\n")
        guard text.utf8.count <= 1_200 else { throw StudioSetupAssistantError.invalidAdvice }
        return Self(recommendations: recommendations, explanation: text)
    }
}
