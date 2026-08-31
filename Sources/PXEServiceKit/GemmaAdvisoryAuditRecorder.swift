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

extension ServiceEventJournal: GemmaAdvisoryAuditRecording {
    @discardableResult
    public func recordGemmaAdvisoryAudit(
        _ event: GemmaAdvisoryAuditEvent,
        timestamp: Date = Date()
    ) async throws -> ServiceEvent {
        try event.validateForPersistence()
        return try append(.gemmaAdvisoryAudit(event), timestamp: timestamp)
    }
}
