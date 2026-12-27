import Foundation

/// Each side starts its own elapsed timer. The app starts before sending
/// Stop, so its deadline also covers the runner and the return trip.
public struct HelperMaintenanceWindow: Sendable {
    private let startedAt: ContinuousClock.Instant

    public init(startedAt: ContinuousClock.Instant = .now) {
        self.startedAt = startedAt
    }

    public func isCurrent(at now: ContinuousClock.Instant = .now) -> Bool {
        let elapsed = startedAt.duration(to: now)
        return elapsed >= .zero && elapsed < .seconds(30)
    }
}

/// The service actor owns this value. A failed retry must not drop the
/// original reservation or replace a newer one after an await.
struct HelperMaintenanceBarrier: Sendable {
    fileprivate struct Hold: Sendable {
        let id = UUID()
        let window: HelperMaintenanceWindow
    }

    struct Reservation: Sendable {
        fileprivate let hold: Hold
        fileprivate let previous: Hold?
    }

    private var current: Hold?

    func isReserved(at now: ContinuousClock.Instant = .now) -> Bool {
        current?.window.isCurrent(at: now) == true
    }

    func owns(_ reservation: Reservation, at now: ContinuousClock.Instant = .now) -> Bool {
        current?.id == reservation.hold.id && isReserved(at: now)
    }

    mutating func reserve(at now: ContinuousClock.Instant = .now) -> Reservation {
        let hold = Hold(window: HelperMaintenanceWindow(startedAt: now))
        let reservation = Reservation(hold: hold, previous: current)
        current = hold
        return reservation
    }

    mutating func rollback(_ reservation: Reservation) {
        guard current?.id == reservation.hold.id else { return }
        current = reservation.previous
    }
}
