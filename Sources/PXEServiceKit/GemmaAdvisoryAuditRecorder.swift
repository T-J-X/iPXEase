import Foundation
import PXECore

/// The service-authority boundary for durable advisory history. Callers pass
/// only the typed audit DTO; raw model inputs and outputs cannot cross it.
public protocol GemmaAdvisoryAuditRecording: Sendable {
    @discardableResult
    func recordGemmaAdvisoryAudit(
        _ event: GemmaAdvisoryAuditEvent,
        timestamp: Date
    ) async throws -> ServiceEvent
}

/// One service-confirmed terminal result from a real advisory execution path.
/// The type intentionally carries no prompt, evidence, generated text, model
/// error, confidence, path, or other private/free-form payload.
enum GemmaAdvisoryAuditTerminalResult: Equatable, Sendable {
    case cacheApplied
    case modelApplied
    case modelAbstained
    case failedClosed(modelWasInvoked: Bool)
}

/// A bounded terminal candidate whose final authority depends on one exact
/// advisory execution binding remaining current and the caller remaining
/// uncancelled at the journal commit point. The candidate carries no model
/// input, output, error, or caller-supplied invocation boolean.
enum GemmaAdvisoryAuditBindingCandidate: Equatable, Sendable {
    case cacheApplied
    case modelApplied
    case modelAbstained

    fileprivate var terminalResult: GemmaAdvisoryAuditTerminalResult {
        switch self {
        case .cacheApplied: .cacheApplied
        case .modelApplied: .modelApplied
        case .modelAbstained: .modelAbstained
        }
    }

    var modelWasInvoked: Bool {
        switch self {
        case .cacheApplied: false
        case .modelApplied, .modelAbstained: true
        }
    }

    fileprivate var invalidatedResult: GemmaAdvisoryAuditTerminalResult {
        .failedClosed(modelWasInvoked: modelWasInvoked)
    }
}

struct GemmaAdvisoryAuditConditionalCommitRequest: Equatable, Sendable {
    let attemptID: UUID
    let subject: GemmaAdvisoryAuditSubject
    let operation: GemmaAdvisoryAuditOperation
    let candidate: GemmaAdvisoryAuditBindingCandidate
    let executionBinding: GemmaAdvisoryExecutionBinding
}

enum GemmaAdvisoryAuditCommitSelection: Equatable, Sendable {
    case bindingCurrent
    case failedClosed
}

struct GemmaAdvisoryAuditCommitReceipt: Equatable, Sendable {
    let event: ServiceEvent
    let executionBinding: GemmaAdvisoryExecutionBinding
    let selection: GemmaAdvisoryAuditCommitSelection

    func isValid(for request: GemmaAdvisoryAuditConditionalCommitRequest) -> Bool {
        guard (try? event.validate()) != nil,
              executionBinding == request.executionBinding,
              case .gemmaAdvisoryAudit(let recordedAudit) = event.payload else {
            return false
        }
        guard (try? recordedAudit.validateForPersistence()) != nil else { return false }
        let selectedResult = selection == .bindingCurrent
            ? request.candidate.terminalResult
            : request.candidate.invalidatedResult
        guard let expectedAudit = try? makeGemmaAdvisoryAuditEvent(
            attemptID: request.attemptID,
            subject: request.subject,
            operation: request.operation,
            result: selectedResult,
            modelIdentitySHA256: request.executionBinding.modelIdentitySHA256
        ) else {
            return false
        }
        var normalizedAudit = recordedAudit
        normalizedAudit.id = expectedAudit.id
        return normalizedAudit == expectedAudit
    }
}

enum GemmaAdvisoryAuditCommitAcknowledgement: Equatable, Sendable {
    case unsupported
    case committed(GemmaAdvisoryAuditCommitReceipt)
}

/// Optional stronger authority supported by the real append-only journal.
/// Other audit sinks remain useful for failed-closed history, but cannot
/// authorize advisory exposure or cache admission.
protocol GemmaAdvisoryAuditConditionalRecording: GemmaAdvisoryAuditRecording {
    func commitGemmaAdvisoryAudit(
        _ request: GemmaAdvisoryAuditConditionalCommitRequest,
        currentExecutionBinding: @escaping @Sendable () -> GemmaAdvisoryExecutionBinding
    ) async throws -> GemmaAdvisoryAuditCommitReceipt
}

func validatedGemmaAdvisoryModelIdentity(_ value: String?) -> String? {
    guard let value else { return nil }
    let binding = GemmaAdvisoryModelBinding.current(modelIdentitySHA256: value)
    guard binding.isComplete,
          (try? binding.validateForPersistence()) != nil else {
        return nil
    }
    return value
}

extension GemmaAdvisoryAuditRecording {
    func commitGemmaAdvisoryAuditIfSupported(
        _ request: GemmaAdvisoryAuditConditionalCommitRequest,
        currentExecutionBinding: @escaping @Sendable () -> GemmaAdvisoryExecutionBinding
    ) async throws -> GemmaAdvisoryAuditCommitAcknowledgement {
        guard let recorder = self as? any GemmaAdvisoryAuditConditionalRecording else {
            return .unsupported
        }
        return .committed(try await recorder.commitGemmaAdvisoryAudit(
            request,
            currentExecutionBinding: currentExecutionBinding
        ))
    }

    @discardableResult
    func recordGemmaAdvisoryAudit(
        attemptID: UUID,
        subject: GemmaAdvisoryAuditSubject,
        operation: GemmaAdvisoryAuditOperation,
        result: GemmaAdvisoryAuditTerminalResult,
        modelIdentitySHA256: String?,
        timestamp: Date = Date()
    ) async throws -> ServiceEvent {
        let event = try makeGemmaAdvisoryAuditEvent(
            attemptID: attemptID,
            subject: subject,
            operation: operation,
            result: result,
            modelIdentitySHA256: modelIdentitySHA256
        )
        return try await recordGemmaAdvisoryAudit(event, timestamp: timestamp)
    }
}

private func makeGemmaAdvisoryAuditEvent(
    attemptID: UUID,
    subject: GemmaAdvisoryAuditSubject,
    operation: GemmaAdvisoryAuditOperation,
    result: GemmaAdvisoryAuditTerminalResult,
    modelIdentitySHA256: String?
) throws -> GemmaAdvisoryAuditEvent {
    let outcome: GemmaAdvisoryAuditOutcome
    let executionDisposition: GemmaAdvisoryExecutionDisposition
    switch result {
    case .cacheApplied:
        outcome = .cacheHit
        executionDisposition = .validatedCacheUsed
    case .modelApplied:
        outcome = operation == .evidenceClassification
            ? .classifiedEvidence
            : .suppliedSuggestion
        executionDisposition = .modelInvoked
    case .modelAbstained:
        outcome = .abstained
        executionDisposition = .modelInvoked
    case .failedClosed(let modelWasInvoked):
        outcome = .failedClosed
        executionDisposition = modelWasInvoked ? .modelInvoked : .modelNotInvoked
    }
    let appliedAdvisory = result == .cacheApplied || result == .modelApplied
    let event = GemmaAdvisoryAuditEvent(
        attemptID: attemptID,
        subject: subject,
        operation: operation,
        outcome: outcome,
        executionDisposition: executionDisposition,
        authorityDisposition: appliedAdvisory
            ? .advisorySupplement
            : .deterministicEvidenceOnly,
        reviewRequirement: appliedAdvisory ? .required : .notApplicable,
        modelBinding: .current(
            modelIdentitySHA256: validatedGemmaAdvisoryModelIdentity(
                modelIdentitySHA256
            )
        )
    )
    try event.validateForPersistence()
    return event
}

private func gemmaBindingIsCompleteForConditionalCommit(
    _ binding: GemmaAdvisoryExecutionBinding
) -> Bool {
    guard binding.permitsModelInvocation,
          let statusRevision = binding.assistanceStatusRevision,
          statusRevision > 0,
          statusRevision <= UInt64(Int64.max),
          let modelIdentity = binding.modelIdentitySHA256,
          validatedGemmaAdvisoryModelIdentity(modelIdentity) == modelIdentity else {
        return false
    }
    return binding.scannerSchemaVersion == GemmaEnrichmentEnvelope.currentScannerSchemaVersion
        && binding.promptVersion == GemmaEnrichmentEnvelope.currentPromptVersion
        && binding.inferencePolicyVersion == GemmaEnrichmentEnvelope.currentPolicyVersion
}

extension ServiceEventJournal: GemmaAdvisoryAuditRecording, GemmaAdvisoryAuditConditionalRecording {
    @discardableResult
    public func recordGemmaAdvisoryAudit(
        _ event: GemmaAdvisoryAuditEvent,
        timestamp: Date = Date()
    ) async throws -> ServiceEvent {
        try event.validateForPersistence()
        return try append(.gemmaAdvisoryAudit(event), timestamp: timestamp)
    }

    func commitGemmaAdvisoryAudit(
        _ request: GemmaAdvisoryAuditConditionalCommitRequest,
        currentExecutionBinding: @escaping @Sendable () -> GemmaAdvisoryExecutionBinding
    ) async throws -> GemmaAdvisoryAuditCommitReceipt {
        let currentEvent = try makeGemmaAdvisoryAuditEvent(
            attemptID: request.attemptID,
            subject: request.subject,
            operation: request.operation,
            result: request.candidate.terminalResult,
            modelIdentitySHA256: request.executionBinding.modelIdentitySHA256
        )
        let invalidatedEvent = try makeGemmaAdvisoryAuditEvent(
            attemptID: request.attemptID,
            subject: request.subject,
            operation: request.operation,
            result: request.candidate.invalidatedResult,
            modelIdentitySHA256: request.executionBinding.modelIdentitySHA256
        )

        // This synchronous full-binding and cancellation snapshot is the
        // linearization point. A policy mutation or cancellation ordered after
        // the snapshot does not retroactively invalidate this commit. The
        // controller's state lock is released by the provider before SQLite
        // validation and FULL-sync persistence.
        let observedBinding = currentExecutionBinding()
        let cancellationWasRequested = Task.isCancelled
        let bindingIsCurrent = !cancellationWasRequested
            && gemmaBindingIsCompleteForConditionalCommit(request.executionBinding)
            && observedBinding == request.executionBinding
        let selection: GemmaAdvisoryAuditCommitSelection = bindingIsCurrent
            ? .bindingCurrent
            : .failedClosed
        let selectedEvent = bindingIsCurrent ? currentEvent : invalidatedEvent

        // No await or callback may occur between the decision above and this
        // append-only journal transaction. Exactly one selected row is added;
        // the unselected canonical event is never submitted for persistence.
        let event = try append(.gemmaAdvisoryAudit(selectedEvent))
        return GemmaAdvisoryAuditCommitReceipt(
            event: event,
            executionBinding: request.executionBinding,
            selection: selection
        )
    }
}
