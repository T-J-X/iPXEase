import Foundation
import PXECore

/// The service retains more session records than will fit in a single reply.
/// Only the Stop path can attest to the state of the entire inventory.
struct ServiceSessionInventory: Sendable {
    let sessions: [UUID: PXECore.ClientSession]
    let order: [UUID]
    let monitoringStartedAt: Date?
    let lastObservedAt: Date?
    let discontinuity: String?

    private var recent: (rows: [PXECore.ClientSession], observedAt: Date?) {
        var ids = order
        var latest = lastObservedAt ?? monitoringStartedAt
        if latest == nil {
            // After relaunch the catalog supplies start order. A longer
            // session may have the newest evidence outside the first 32.
            let history = order.compactMap { id -> (id: UUID, time: Date)? in
                guard let session = sessions[id] else { return nil }
                let time = session.endedAt
                    ?? session.events.max(by: { $0.sequence < $1.sequence })?.timestamp
                    ?? session.startedAt
                return (id, time)
            }.sorted { $0.time > $1.time }
            ids = history.map(\.id)
            latest = history.first?.time
        }
        let rows = ids.prefix(32).compactMap { id -> PXECore.ClientSession? in
            guard var session = sessions[id] else { return nil }
            session.events = []
            return session
        }
        return (rows, latest)
    }

    func observation(at observedAt: Date) -> PXECore.TelemetryValue<[PXECore.ClientSession]> {
        let (value, recordedAt) = recent
        let lastObservation = recordedAt ?? observedAt
        if let discontinuity {
            return .unavailable(observedAt: lastObservation, reason: discontinuity)
        }
        if monitoringStartedAt != nil {
            return .available(value: value, observedAt: lastObservation)
        }
        if lastObservedAt != nil || !value.isEmpty {
            return .stale(value: value, observedAt: lastObservation)
        }
        return .unavailable(
            observedAt: observedAt,
            reason: "No authoritative client-session observations have been recorded."
        )
    }

    /// Called after cleanup and the last suspension of this Stop. Re-read
    /// every retained record, including sessions outside the display window.
    /// A missing observation on an ordinary status read is never proof of zero.
    func confirmedAfterStop(
        in stopped: PXECore.ServiceSnapshot,
        hasUnendedSessions: Bool
    ) throws -> PXECore.TelemetryValue<[PXECore.ClientSession]> {
        let busy = ServiceError.busy(retryAfterMilliseconds: 250)
        guard monitoringStartedAt == nil,
              stopped.state == .stopped,
              stopped.sessions == observation(at: stopped.sessions.observedAt),
              case .available(0, _) = stopped.activeTransferCount,
              !stopped.importJobs.contains(where: { $0.state == .queued || $0.state == .running }),
              stopped.services.count == PXECore.ServiceComponentKind.allCases.count,
              Set(stopped.services.map(\.kind)) == Set(PXECore.ServiceComponentKind.allCases),
              stopped.services.allSatisfy({
                  $0.lifecycle == .stopped && $0.processIdentifier == nil && $0.bindEndpoints.isEmpty
                      && $0.activeGeneration == nil && $0.lastError == nil
              }) else { throw busy }

        // Neither an ordinary retry nor paging through recent sessions can
        // repair an older open record. Keep private session details out of
        // the operator-facing error.
        if hasUnendedSessions {
            guard !sessions.values.contains(where: { $0.endedAt == nil }) else { throw busy }
            throw ServiceError.invalidConfiguration(
                "A retained client session has no recorded end. Keep PXE stopped and contact support before continuing."
            )
        }
        if discontinuity != nil {
            throw ServiceError.invalidConfiguration(
                "Session observations were interrupted. Keep PXE stopped and reopen IPXease before trying again."
            )
        }
        guard sessions.count == order.count, Set(order).count == order.count,
              order.allSatisfy({ id in
                  guard let session = sessions[id], session.id == id, let endedAt = session.endedAt else { return false }
                  return session.startedAt <= endedAt && endedAt <= stopped.updatedAt
              }) else { throw busy }
        return .available(value: recent.rows, observedAt: stopped.updatedAt)
    }
}
