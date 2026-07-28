import Foundation

public enum AuditEventOutcome: String, Codable, Sendable {
    case success
    case failure
}

public struct AuditEvent: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var sequence: UInt64
    public var timestamp: Date
    public var action: String
    public var identity: String
    public var outcome: AuditEventOutcome
    public var resourceID: String?
    public var context: String?

    public init(
        id: UUID = UUID(),
        sequence: UInt64,
        timestamp: Date = Date(),
        action: String,
        identity: String,
        outcome: AuditEventOutcome,
        resourceID: String? = nil,
        context: String? = nil
    ) {
        self.id = id
        self.sequence = sequence
        self.timestamp = timestamp
        self.action = action
        self.identity = identity
        self.outcome = outcome
        self.resourceID = resourceID
        self.context = context
    }
}

public struct TransferSample: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var sessionID: UUID
    public var timestamp: Date
    public var bytesTransferred: Int64
    public var role: String

    public init(
        id: UUID = UUID(),
        sessionID: UUID,
        timestamp: Date = Date(),
        bytesTransferred: Int64,
        role: String
    ) {
        self.id = id
        self.sessionID = sessionID
        self.timestamp = timestamp
        self.bytesTransferred = bytesTransferred
        self.role = role
    }
}

public enum SystemEvent: Codable, Hashable, Sendable, Identifiable {
    case audit(AuditEvent)
    case sessionEvent(ClientSessionEvent, sessionID: UUID)
    
    public var id: UUID {
        switch self {
        case .audit(let a): return a.id
        case .sessionEvent(let s, _): return s.id
        }
    }
}
