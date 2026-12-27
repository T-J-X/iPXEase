import Foundation

public enum ServiceEventContractError: Error, LocalizedError, Sendable, Equatable {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): message
        }
    }
}

public struct ServiceTransferObservation: Codable, Hashable, Sendable {
    public var transport: ServiceComponentKind
    public var sessionID: UUID?
    public var bytesTransferred: Int64
    public var elapsedNanoseconds: UInt64?
    public var activeTransferCount: Int?

    public init(
        transport: ServiceComponentKind,
        sessionID: UUID? = nil,
        bytesTransferred: Int64,
        elapsedNanoseconds: UInt64? = nil,
        activeTransferCount: Int? = nil
    ) {
        self.transport = transport
        self.sessionID = sessionID
        self.bytesTransferred = bytesTransferred
        self.elapsedNanoseconds = elapsedNanoseconds
        self.activeTransferCount = activeTransferCount
    }

    /// Scale before dividing to keep the whole-byte rate exact. The product
    /// fits in 93 bits, even when the byte counter reaches Int64.max.
    public static func wholeBytesPerSecond(byteCount: Int64, elapsedNanoseconds: UInt64) -> Int64 {
        guard byteCount > 0, elapsedNanoseconds > 0 else { return 0 }
        let numerator = UInt128(byteCount) * 1_000_000_000
        return Int64(clamping: numerator / UInt128(elapsedNanoseconds))
    }

    public func validate() throws {
        guard transport == .http || transport == .tftp,
              bytesTransferred >= 0,
              (transport == .http ? elapsedNanoseconds.map({ $0 > 0 }) == true : true),
              elapsedNanoseconds.map({ $0 > 0 }) ?? true,
              (transport == .http ? activeTransferCount != nil : true),
              activeTransferCount.map({ (0...1_024).contains($0) }) ?? true else {
            throw ServiceEventContractError.invalid("The transfer observation is invalid.")
        }
    }
}

public struct ServiceEventCursor: Codable, Hashable, Sendable {
    public var journalID: UUID
    public var afterSequence: UInt64

    public init(journalID: UUID, afterSequence: UInt64) {
        self.journalID = journalID
        self.afterSequence = afterSequence
    }
}

public struct ServiceEventListingRequest: Codable, Hashable, Sendable {
    public static let maximumLimit = 32

    public var cursor: ServiceEventCursor?
    public var limit: Int

    public init(cursor: ServiceEventCursor? = nil, limit: Int = Self.maximumLimit) {
        self.cursor = cursor
        self.limit = limit
    }

    public func validate() throws {
        guard (1...Self.maximumLimit).contains(limit) else {
            throw ServiceEventContractError.invalid("The service-event page limit is invalid.")
        }
    }
}

public enum ServiceEventReplayDiscontinuity: String, Codable, Hashable, Sendable {
    case none
    case retentionGap
    case journalReset
}

public struct ServiceEventPage: Codable, Hashable, Sendable {
    public var journalID: UUID
    public var events: [ServiceEvent]
    public var cursor: ServiceEventCursor
    public var oldestAvailableSequence: UInt64?
    public var latestSequence: UInt64?
    public var hasMore: Bool
    public var discontinuity: ServiceEventReplayDiscontinuity

    public init(
        journalID: UUID,
        events: [ServiceEvent],
        cursor: ServiceEventCursor,
        oldestAvailableSequence: UInt64?,
        latestSequence: UInt64?,
        hasMore: Bool,
        discontinuity: ServiceEventReplayDiscontinuity = .none
    ) {
        self.journalID = journalID
        self.events = events
        self.cursor = cursor
        self.oldestAvailableSequence = oldestAvailableSequence
        self.latestSequence = latestSequence
        self.hasMore = hasMore
        self.discontinuity = discontinuity
    }

    public func validate(for request: ServiceEventListingRequest) throws {
        try request.validate()
        guard events.count <= request.limit,
              cursor.journalID == journalID,
              oldestAvailableSequence.map({ $0 > 0 }) ?? true,
              latestSequence.map({ $0 > 0 }) ?? true,
              (oldestAvailableSequence == nil) == (latestSequence == nil),
              oldestAvailableSequence.map({ oldest in latestSequence.map({ oldest <= $0 }) == true }) ?? true else {
            throw ServiceEventContractError.invalid("The service-event page metadata is invalid.")
        }
        var previousSequence: UInt64?
        for event in events {
            try event.validate()
            guard event.sequence > (previousSequence ?? 0),
                  oldestAvailableSequence.map({ event.sequence >= $0 }) ?? false,
                  latestSequence.map({ event.sequence <= $0 }) ?? false else {
                throw ServiceEventContractError.invalid("The service-event page is not monotonically ordered.")
            }
            previousSequence = event.sequence
        }
        let expectedDiscontinuity: ServiceEventReplayDiscontinuity
        if let previous = request.cursor, previous.journalID != journalID {
            expectedDiscontinuity = .journalReset
        } else if let previous = request.cursor, let oldestAvailableSequence,
                  previous.afterSequence < oldestAvailableSequence - 1 {
            expectedDiscontinuity = .retentionGap
        } else {
            expectedDiscontinuity = .none
        }

        let prior = expectedDiscontinuity == .none ? (request.cursor?.afterSequence ?? 0) : 0
        let latest = latestSequence ?? 0
        // The in-process projection tolerates a duplicate of the final event
        // at the current cursor. Earlier rows and partial overlaps are stale.
        let repeatsTail = events.count == 1 && prior == latest && events.first?.sequence == prior
        guard discontinuity == expectedDiscontinuity,
              prior <= latest,
              cursor.afterSequence == (events.last?.sequence ?? prior),
              events.first.map({ $0.sequence > prior || repeatsTail }) ?? true,
              oldestAvailableSequence.map({ prior >= $0 || events.first?.sequence == $0 }) ?? true,
              hasMore == (cursor.afterSequence < latest),
              !hasMore || events.count == request.limit else {
            throw ServiceEventContractError.invalid("The service-event replay cursor is invalid.")
        }
    }
}

public extension ServiceEvent {
    static let maximumEncodedPayloadBytes = 16 * 1_024

    func validate() throws {
        guard sequence > 0, timestamp.timeIntervalSince1970.isFinite else {
            throw ServiceEventContractError.invalid("The service event has an invalid sequence or timestamp.")
        }
        try payload.validate()
        guard try JSONEncoder().encode(payload).count <= Self.maximumEncodedPayloadBytes else {
            throw ServiceEventContractError.invalid("The service-event payload exceeds its bounded wire size.")
        }
    }
}

public extension ServiceEventPayload {
    func validate() throws {
        switch self {
        case .operationChanged(let operation):
            try operation.validateForPersistence()
        case .sessionChanged(let session):
            guard session.startedAt.timeIntervalSince1970.isFinite,
                  session.endedAt?.timeIntervalSince1970.isFinite != false,
                  session.endedAt.map({ $0 >= session.startedAt }) ?? true,
                  session.bytesTransferred >= 0 else {
                throw ServiceEventContractError.invalid("The service event contains an invalid session summary.")
            }
        case .sessionEvent(_, let event):
            guard event.timestamp.timeIntervalSince1970.isFinite,
                  !event.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  event.message.utf8.count <= 4_096,
                  !event.message.unicodeScalars.contains(where: {
                      CharacterSet.controlCharacters.contains($0) && $0 != "\n" && $0 != "\t"
                  }) else {
                throw ServiceEventContractError.invalid("The service event contains an invalid session event.")
            }
        case .transferObserved(let observation):
            try observation.validate()
        case .gemmaAdvisoryAudit(let auditEvent):
            try auditEvent.validateForPersistence()
        case .log(_, let message):
            guard !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  message.utf8.count <= 4_096,
                  !message.unicodeScalars.contains(where: {
                      CharacterSet.controlCharacters.contains($0) && $0 != "\n" && $0 != "\t"
                  }) else {
                throw ServiceEventContractError.invalid("The service log event is invalid.")
            }
        case .snapshotChanged, .stateChanged, .importJobChanged,
             .serviceChanged, .diagnosticCompleted:
            break
        }
    }
}
