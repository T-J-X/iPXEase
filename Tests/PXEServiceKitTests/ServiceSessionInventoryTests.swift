import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Stop session evidence")
struct ServiceSessionInventoryTests {
    private let now = Date(timeIntervalSince1970: 20_000)

    private func history(_ count: Int) throws -> [PXECore.ClientSession] {
        try (0..<count).map { index in
            let start = now.addingTimeInterval(-100 + Double(index))
            return PXECore.ClientSession(
                client: .init(macAddress: try MACAddress(String(format: "02:00:00:00:10:%02x", index))),
                startedAt: start, endedAt: start.addingTimeInterval(1),
                events: [.init(sequence: 1, timestamp: start, stage: .discovered, message: "Fixture")]
            )
        }
    }

    private func inventory(
        _ rows: [PXECore.ClientSession] = [],
        order: [UUID]? = nil,
        monitoring: Bool = false,
        gap: Bool = false
    ) -> ServiceSessionInventory {
        ServiceSessionInventory(
            sessions: Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) }),
            order: order ?? rows.map(\.id),
            monitoringStartedAt: monitoring ? now.addingTimeInterval(-120) : nil,
            lastObservedAt: rows.last?.endedAt,
            discontinuity: gap ? "Lost session observations" : nil
        )
    }

    private func stopped(_ inventory: ServiceSessionInventory) -> PXECore.ServiceSnapshot {
        PXECore.ServiceSnapshot(
            services: PXECore.ServiceComponentKind.allCases.map {
                .init(kind: $0, lifecycle: .stopped, observedAt: now, lastTransitionAt: now)
            },
            sessions: inventory.observation(at: now.addingTimeInterval(-1)),
            activeTransferCount: .available(value: 0, observedAt: now),
            updatedAt: now
        )
    }

    @Test("An explicit clean Stop can confirm an empty inventory without changing ordinary reads")
    func freshStop() throws {
        let empty = inventory()
        let result = stopped(empty)
        #expect(result.sessions.availability == .unavailable)
        let confirmation = try empty.confirmedAfterStop(in: result, hasUnendedSessions: false)
        #expect(confirmation == .available(value: [], observedAt: now))
        #expect(empty.observation(at: now).availability == .unavailable)
        #expect(result.throughput.availability == .unavailable)
    }

    @Test("Ended sessions remain bounded and ordinary history remains stale")
    func retainedHistory() throws {
        let rows = try history(35)
        let closed = inventory(rows)
        let result = stopped(closed)
        let confirmation = try closed.confirmedAfterStop(in: result, hasUnendedSessions: false)
        let projected = try #require(confirmation.value)
        #expect(confirmation.availability == .available)
        #expect(confirmation.observedAt == now)
        #expect(projected.map(\.id) == rows.prefix(32).map(\.id))
        #expect(projected.allSatisfy { $0.endedAt != nil && $0.events.isEmpty })
        #expect(closed.sessions[rows[0].id]?.events.count == 1)
        #expect(closed.observation(at: now).availability == .stale)
    }

    @Test("Recovered history ranks the latest evidence before trimming sessions and omitting events")
    func restoredHistory() throws {
        var rows = Array(try history(34).reversed())
        let lastEvent = now.addingTimeInterval(-2)
        rows[32].endedAt = now.addingTimeInterval(-3)
        rows[33].endedAt = nil
        rows[33].events.append(.init(
            sequence: 2, timestamp: lastEvent, stage: .discovered, message: "Retained private detail"
        ))
        func restored() -> ServiceSessionInventory {
            ServiceSessionInventory(
                sessions: Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) }),
                order: rows.map(\.id), monitoringStartedAt: nil, lastObservedAt: nil, discontinuity: nil
            )
        }
        let result = restored().observation(at: now)
        let page = try #require(result.value)
        #expect(result.availability == .stale)
        #expect(result.observedAt == lastEvent)
        #expect(page.map(\.id) == [rows[33].id, rows[32].id] + rows.prefix(30).map(\.id))
        #expect(page.allSatisfy { $0.events.isEmpty })

        // Ties retain the catalog order. A confirmed Stop uses the same page.
        rows[32].endedAt = now.addingTimeInterval(-1)
        rows[33].endedAt = rows[32].endedAt
        let closed = restored()
        let stale = closed.observation(at: now)
        #expect(stale.observedAt == now.addingTimeInterval(-1))
        #expect(stale.value?.prefix(2).map(\.id) == [rows[32].id, rows[33].id])
        let confirmed = try closed.confirmedAfterStop(in: stopped(closed), hasUnendedSessions: false)
        #expect(confirmed.value == stale.value)
        #expect(confirmed.observedAt == now)
    }

    @Test("An open or missing record beyond the display window still blocks Stop confirmation")
    func hiddenSession() throws {
        var rows = try history(33)
        let ids = rows.map(\.id)
        var duplicate = ids
        duplicate[32] = ids[0]
        var unknown = ids
        unknown[32] = UUID()
        for order in [Array(ids.prefix(32)), duplicate, unknown] {
            let invalid = inventory(rows, order: order)
            #expect(throws: ServiceError.self) { try invalid.confirmedAfterStop(in: stopped(invalid), hasUnendedSessions: false) }
        }
        for end in [nil, now.addingTimeInterval(1), rows[32].startedAt.addingTimeInterval(-1)] as [Date?] {
            rows[32].endedAt = end
            let invalid = inventory(rows)
            #expect(stopped(invalid).sessions.value?.count == 32)
            #expect(throws: ServiceError.self) { try invalid.confirmedAfterStop(in: stopped(invalid), hasUnendedSessions: false) }
        }
    }

    @Test("Live monitoring, loss or a changed inventory cannot supply a Stop observation")
    func interruptedHistory() throws {
        let rows = try history(2)
        let current = inventory(rows, monitoring: true)
        let missing = inventory(rows, gap: true)
        let closed = inventory(rows)
        #expect(current.observation(at: now).availability == .available)
        #expect(missing.observation(at: now).availability == .unavailable)
        #expect(throws: ServiceError.self) { try current.confirmedAfterStop(in: stopped(current), hasUnendedSessions: false) }
        #expect(throws: ServiceError.self) { try missing.confirmedAfterStop(in: stopped(missing), hasUnendedSessions: false) }
        #expect(throws: ServiceError.self) { try closed.confirmedAfterStop(in: stopped(inventory()), hasUnendedSessions: false) }
        #expect(throws: ServiceError.self) { try inventory().confirmedAfterStop(in: stopped(closed), hasUnendedSessions: false) }
    }

    @Test("Persistent gaps and older open records offer different private recovery steps")
    func recoveryGuidance() {
        let empty = inventory()
        let gap = inventory(gap: true)
        #expect(throws: ServiceError.invalidConfiguration(
            "A retained client session has no recorded end. Keep PXE stopped and contact support before continuing."
        )) {
            try empty.confirmedAfterStop(in: stopped(empty), hasUnendedSessions: true)
        }
        #expect(throws: ServiceError.invalidConfiguration(
            "Session observations were interrupted. Keep PXE stopped and reopen IPXease before trying again."
        )) {
            try gap.confirmedAfterStop(in: stopped(gap), hasUnendedSessions: false)
        }
    }

    @Test("Transfer counts, imports and all four service components must agree on a clean Stop")
    func incompleteStop() {
        let empty = inventory()
        func rejects(_ change: (inout PXECore.ServiceSnapshot) -> Void) {
            var result = stopped(empty)
            change(&result)
            #expect(throws: ServiceError.self) { try empty.confirmedAfterStop(in: result, hasUnendedSessions: false) }
        }
        rejects { $0.state = .running }
        rejects { $0.activeTransferCount = .stale(value: 0, observedAt: now) }
        rejects { $0.activeTransferCount = .unavailable(observedAt: now, reason: "Unavailable") }
        rejects { $0.activeTransferCount = .available(value: 1, observedAt: now) }
        for state in [ImportJobState.queued, .running] {
            rejects { $0.importJobs = [ImportJob(sourceFilename: "fixture.iso", state: state)] }
        }
        rejects { $0.services.removeLast() }
        rejects { $0.services[0] = $0.services[1] }
        rejects { $0.services[0].lifecycle = .running }
        rejects { $0.services[0].processIdentifier = 123 }
        rejects { $0.services[0].bindEndpoints = [.init(address: "192.0.2.1", port: 69, transport: .udp)] }
        rejects { $0.services[0].activeGeneration = "residue" }
        rejects { $0.services[0].lastError = "Cleanup failed" }
    }
}
