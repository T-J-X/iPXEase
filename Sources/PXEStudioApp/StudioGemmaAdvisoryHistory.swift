import Foundation
import PXECore

enum StudioActivityFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case info = "Info"
    case success = "Success"
    case notable = "Warnings & errors"
    case transfers = "Transfers"
    case onDeviceAssistance = "On-device assistance"

    var id: String { rawValue }
}

enum StudioActivityQuery {
    static func events(
        from sourceEvents: [StudioActivityEvent],
        filter: StudioActivityFilter,
        searchQuery: String
    ) -> [StudioActivityEvent] {
        sourceEvents.filter { event in
            let searchMatch = searchQuery.isEmpty
                || event.title.localizedCaseInsensitiveContains(searchQuery)
                || event.detail.localizedCaseInsensitiveContains(searchQuery)
            let filterMatch: Bool = switch filter {
            case .all:
                true
            case .info:
                event.level == .info
            case .success:
                event.level == .success
            case .notable:
                event.level == .warning || event.level == .error
            case .transfers:
                event.category != .onDeviceAssistance
                    && (event.title.localizedCaseInsensitiveContains("transfer")
                        || event.detail.localizedCaseInsensitiveContains("image")
                        || event.title.localizedCaseInsensitiveContains("import"))
            case .onDeviceAssistance:
                event.category == .onDeviceAssistance
            }
            return searchMatch && filterMatch
        }
    }
}

enum StudioGemmaAdvisoryActivityProjection {
    static let maximumDetailUTF8Bytes = 1_024

    static func activityEvent(
        from auditEvent: GemmaAdvisoryAuditEvent,
        timestamp: Date
    ) -> StudioActivityEvent? {
        guard (try? auditEvent.validateForPersistence()) != nil else { return nil }

        let presentation = outcomePresentation(auditEvent.outcome)
        let detail = [
            subjectDescription(auditEvent.subject),
            operationDescription(auditEvent.operation),
            executionDescription(auditEvent.executionDisposition),
            authorityDescription(auditEvent.authorityDisposition),
            reviewDescription(auditEvent.reviewRequirement),
            modelDescription(auditEvent.modelBinding),
            versionDescription(auditEvent.modelBinding),
            "Confirmed by the in-process service authority.",
            "This event did not create, activate, or publish a Boot Profile.",
        ].joined(separator: " ")
        guard detail.utf8.count <= maximumDetailUTF8Bytes else { return nil }

        return StudioActivityEvent(
            id: auditEvent.id,
            date: timestamp,
            level: presentation.level,
            title: presentation.title,
            detail: detail,
            symbol: presentation.symbol,
            category: .onDeviceAssistance
        )
    }

    private static func outcomePresentation(
        _ outcome: GemmaAdvisoryAuditOutcome
    ) -> (level: StudioActivityLevel, title: String, symbol: String) {
        switch outcome {
        case .classifiedEvidence:
            (.info, "On-device evidence classified", "cpu")
        case .suppliedSuggestion:
            (.warning, "On-device suggestion supplied", "lightbulb.fill")
        case .abstained:
            (.info, "On-device assistance abstained", "hand.raised.fill")
        case .disabled:
            (.info, "On-device assistance disabled", "slash.circle")
        case .cacheHit:
            (.info, "Validated advisory cache used", "archivebox.fill")
        case .failedClosed:
            (.warning, "On-device assistance failed closed", "checkmark.shield.fill")
        case .unavailable:
            (.warning, "On-device assistance unavailable", "questionmark.circle")
        case .incompatible:
            (.warning, "On-device assistance incompatible", "exclamationmark.triangle.fill")
        }
    }

    private static func subjectDescription(_ subject: GemmaAdvisoryAuditSubject) -> String {
        switch subject {
        case .image(let imageID):
            "Image: \(imageID.uuidString.lowercased())."
        case .sourceObservation(let sourceID, let observationID):
            "Image observation: source \(sourceID.uuidString.lowercased()); observation \(observationID.uuidString.lowercased())."
        case .clientSession(let sessionID):
            "Session: \(sessionID.uuidString.lowercased())."
        }
    }

    private static func operationDescription(_ operation: GemmaAdvisoryAuditOperation) -> String {
        switch operation {
        case .evidenceClassification:
            "Purpose: evidence classification."
        case .sessionFailureSuggestion:
            "Purpose: session failure suggestion."
        }
    }

    private static func executionDescription(
        _ disposition: GemmaAdvisoryExecutionDisposition
    ) -> String {
        switch disposition {
        case .modelInvoked:
            "Execution: model invoked."
        case .validatedCacheUsed:
            "Execution: validated cache used; model not invoked for this attempt."
        case .modelNotInvoked:
            "Execution: model not invoked."
        }
    }

    private static func authorityDescription(
        _ disposition: GemmaAdvisoryAuthorityDisposition
    ) -> String {
        switch disposition {
        case .advisorySupplement:
            "Authority: advisory supplement; deterministic evidence remains authoritative."
        case .deterministicEvidenceOnly:
            "Authority: deterministic evidence only; no advisory result was applied."
        }
    }

    private static func reviewDescription(
        _ requirement: GemmaAdvisoryReviewRequirement
    ) -> String {
        switch requirement {
        case .required:
            "Review: required before relying on this advisory result."
        case .notApplicable:
            "Review: not applicable because no advisory result was applied."
        }
    }

    private static func modelDescription(_ binding: GemmaAdvisoryModelBinding) -> String {
        guard let identity = binding.modelIdentitySHA256 else {
            return "Model SHA-256: not available for this outcome."
        }
        return "Model SHA-256: \(identity)."
    }

    private static func versionDescription(_ binding: GemmaAdvisoryModelBinding) -> String {
        let scanner = binding.scannerSchemaVersion.map(String.init) ?? "not recorded"
        let prompt = binding.promptVersion.map(String.init) ?? "not recorded"
        let policy = binding.policyVersion.map(String.init) ?? "not recorded"
        return "Versions: scanner \(scanner); prompt \(prompt); policy \(policy)."
    }
}

/// Bounded replay state for the in-process service-event authority.
///
/// `InProcessStudioService` should own one instance alongside its event cursor,
/// feed each validated `listServiceEvents` page here, and assign
/// `activityEvents` to the adapted snapshot. The runner adapter must not feed
/// this projection because the installed daemon never owns Gemma execution.
struct StudioGemmaAdvisoryHistoryReplay: Sendable {
    static let maximumActivityEvents = 512

    private(set) var activityEvents: [StudioActivityEvent] = []
    private var retainedEventIDs: Set<UUID> = []
    private var lastIngestedSequence: UInt64?

    mutating func ingest(
        _ page: ServiceEventPage,
        for request: ServiceEventListingRequest
    ) throws {
        try page.validate(for: request)
        if page.discontinuity != .none {
            reset()
        }

        for serviceEvent in page.events {
            guard serviceEvent.sequence > (lastIngestedSequence ?? 0) else { continue }
            lastIngestedSequence = serviceEvent.sequence
            guard case .gemmaAdvisoryAudit(let auditEvent) = serviceEvent.payload,
                  !retainedEventIDs.contains(auditEvent.id),
                  let activityEvent = StudioGemmaAdvisoryActivityProjection.activityEvent(
                      from: auditEvent,
                      timestamp: serviceEvent.timestamp
                  ) else { continue }
            retainedEventIDs.insert(auditEvent.id)
            activityEvents.insert(activityEvent, at: 0)
        }

        if activityEvents.count > Self.maximumActivityEvents {
            activityEvents.removeLast(activityEvents.count - Self.maximumActivityEvents)
            retainedEventIDs = Set(activityEvents.map(\.id))
        }
    }

    mutating func reset() {
        activityEvents.removeAll(keepingCapacity: true)
        retainedEventIDs.removeAll(keepingCapacity: true)
        lastIngestedSequence = nil
    }
}
