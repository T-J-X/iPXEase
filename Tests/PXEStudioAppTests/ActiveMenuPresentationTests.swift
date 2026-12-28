import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Active client menu presentation")
struct ActiveMenuPresentationTests {
    @Test("presentation uses immutable Active entries and never desired profile names")
    func immutableEntriesRemainSeparateFromDesiredPlan() {
        let entry = PXECore.BootMenuPublicationEntry(
            id: "published-linux",
            profileID: UUID(),
            imageID: UUID(),
            title: "Published Ubuntu 24.04",
            allowedFirmware: [.legacyBIOS, .uefiX64],
            scriptPath: "boot/published-linux.ipxe"
        )
        let snapshot = PXECore.BootMenuPublicationSnapshot(
            state: .active,
            generationID: UUID(),
            catalogRevision: 7,
            entries: [entry],
            defaultEntryID: entry.id,
            timeoutMilliseconds: 8_000,
            desiredMatchesActive: false,
            observedAt: Date()
        )

        let presentation = StudioActiveBootMenuPresentation.resolve(snapshot, connection: .available)
        #expect(presentation.state == PXECore.BootMenuPublicationState.active)
        #expect(presentation.entries.map { $0.title } == ["Published Ubuntu 24.04"])
        #expect(presentation.defaultEntryID == entry.id)
        #expect(presentation.desiredMatchesActive == false)
        #expect(presentation.detail.contains("differs"))
    }

    @Test("missing and legacy Active metadata are unavailable rather than inferred")
    func unavailableDoesNotFallbackToDesiredProfiles() {
        let missing = StudioActiveBootMenuPresentation.resolve(nil, connection: .available)
        #expect(missing.state == .unavailable)
        #expect(missing.entries.isEmpty)

        let legacy = PXECore.BootMenuPublicationSnapshot(
            state: .unavailable,
            observedAt: Date(),
            reason: "Legacy Active generation has no immutable menu metadata."
        )
        let legacyPresentation = StudioActiveBootMenuPresentation.resolve(legacy, connection: .available)
        #expect(legacyPresentation.entries.isEmpty)
        #expect(legacyPresentation.detail.contains("Legacy Active"))
    }

    @Test("The response and menu must both be current to confirm the default")
    func publicationAge() {
        let now = Date(timeIntervalSince1970: 20_000)
        let entry = PXECore.BootMenuPublicationEntry(
            id: "last", title: "Last menu entry", allowedFirmware: [.uefiX64], scriptPath: "fixture.txt"
        )
        let generation = UUID()
        for responseAge in [-1.0, 0, 15, 16] {
            for menuAge in [-1.0, 0, 15, 16] {
                let menu = PXECore.BootMenuPublicationSnapshot(
                    state: .active, generationID: generation, entries: [entry], defaultEntryID: entry.id,
                    desiredMatchesActive: true, observedAt: now.addingTimeInterval(-menuAge)
                )
                for connection in [StudioObservationAvailability.available, .stale, .unavailable] {
                    let view = StudioActiveBootMenuPresentation.observe(
                        menu, connection: connection, generatedAt: now.addingTimeInterval(-responseAge),
                        at: now, lifetime: 15
                    )
                    let current = connection == .available
                        && (0...15).contains(responseAge) && (0...15).contains(menuAge)
                    #expect(view.hasPublishedMenu == current)
                    #expect(view.currentPublication == (current ? menu : nil))
                    #expect(view.currentGenerationID == (current ? generation : nil))
                    #expect(view.defaultEntryID == (current ? entry.id : nil))
                    #expect(view.observedEntryCount == (connection == .unavailable ? nil : 1))
                    #expect(view.hasHistoricalEntries == (!current && connection != .unavailable))
                }
            }
        }
    }

    @Test("Inactive publication metadata cannot supply an active generation or entries",
          arguments: [PXECore.BootMenuPublicationState.none, .unavailable])
    func inactiveMenu(_ state: PXECore.BootMenuPublicationState) {
        let entry = PXECore.BootMenuPublicationEntry(
            id: "old", title: "Earlier entry", allowedFirmware: [.uefiX64], scriptPath: "fixture.txt"
        )
        let publication = PXECore.BootMenuPublicationSnapshot(
            state: state, generationID: UUID(), entries: [entry], defaultEntryID: entry.id,
            desiredMatchesActive: false
        )
        let presentation = StudioActiveBootMenuPresentation.resolve(publication, connection: .available)
        #expect(presentation.state == state)
        #expect(presentation.entries.isEmpty)
        #expect(presentation.currentGenerationID == nil)
        #expect(presentation.defaultEntryID == nil)
        #expect(presentation.desiredMatchesActive == nil)
    }

    @Test("Only a current empty menu or confirmed absence can report zero entries",
          arguments: [PXECore.BootMenuPublicationState.active, .none, .unavailable])
    func emptyCountRequiresEvidence(_ state: PXECore.BootMenuPublicationState) {
        let publication = PXECore.BootMenuPublicationSnapshot(
            state: state, generationID: state == .none ? nil : UUID(), entries: []
        )
        let current = StudioActiveBootMenuPresentation.resolve(publication, connection: .available)
        let expected: Int? = state == .unavailable ? nil : 0
        #expect(current.observedEntryCount == expected)
        #expect(!current.hasPublishedMenu)
        for connection in [StudioObservationAvailability.stale, .unavailable] {
            let hidden = StudioActiveBootMenuPresentation.resolve(publication, connection: connection)
            #expect(hidden.observedEntryCount == nil)
            #expect(!hidden.hasHistoricalEntries)
            #expect(hidden.overviewTitle == "Menu status unavailable")
            #expect(hidden.currentGenerationID == nil)
        }
    }

    @Test("A current failure keeps its reason while an empty message offers recovery")
    func menuFailureReason() {
        let reason = "The Active generation failed route validation."
        var failure = PXECore.BootMenuPublicationSnapshot(
            state: .unavailable, generationID: UUID(), reason: reason
        )
        let current = StudioActiveBootMenuPresentation.resolve(failure, connection: .available)
        #expect(current.detail == reason)
        #expect(current.currentGenerationID == nil)
        #expect(current.observedEntryCount == nil)
        let stale = StudioActiveBootMenuPresentation.resolve(failure, connection: .stale)
        #expect(!stale.detail.contains(reason))
        failure.reason = " \n "
        #expect(StudioActiveBootMenuPresentation.resolve(failure, connection: .available).detail.contains("Refresh"))
    }
}

@Suite("Protected Windows share observations")
struct StudioProtectedWindowsSMBTests {
    private let now = Date(timeIntervalSince1970: 10_000)
    private let generation = UUID()

    private var active: BootMenuPublicationSnapshot {
        .init(state: .active, generationID: generation, observedAt: now)
    }

    private var smb: StudioServiceState {
        .init(
            kind: .smb, lifecycle: .running,
            bindEndpoints: [445, 9_091].map {
                .init(address: "192.0.2.10", port: $0, transport: .tcp, interfaceName: "en7")
            },
            observedAt: now, lastTransitionAt: now,
            activeGeneration: generation.uuidString.lowercased(),
            healthEvidence: [
                .init(kind: .ownedShare, summary: "One temporary share", observedAt: now),
                .init(kind: .protectedWindowsSMBReady, summary: "Verified test share", observedAt: now),
            ],
            observationAvailability: .available
        )
    }

    private func ready(
        _ rows: [StudioServiceState], status: StudioShellStatus = .online,
        menu: BootMenuPublicationSnapshot? = nil, address: String = "192.0.2.10",
        interface: String = "en7", lifetime: TimeInterval = 15
    ) -> Bool {
        StudioServiceEvidencePresentation(shellStatus: status).confirmsProtectedWindowsSMB(
            services: rows, menu: menu, address: address, interfaceName: interface,
            at: now, lifetime: lifetime
        )
    }

    @Test("A running share can coexist with a runner fault, never a closed or transitioning server")
    func serverPhase() {
        for status in [StudioShellStatus.online, .attention] {
            #expect(ready([smb], status: status))
            #expect(ready([smb], status: status, menu: active))
        }
        for status in [StudioShellStatus.stale, .disconnected, .starting, .stopping, .offline] {
            #expect(!ready([smb], status: status, menu: active))
        }
        #expect(!ready([]))
        #expect(!ready([smb, smb]))
        #expect(!ready([smb], lifetime: .infinity))
    }

    @Test("Duplicate component rows leave the affected role unknown and keep explicit recovery visible")
    func duplicateServices() throws {
        let http = ServiceComponentSnapshot(
            kind: .http, lifecycle: .running, observedAt: now, lastTransitionAt: now
        )
        for kind in ServiceComponentKind.allCases {
            var first = http
            first.kind = kind
            var other = first
            other.lifecycle = .stopped
            #expect(StudioServiceRows.components([first])[kind] == first)
            for rows in [[first, first], [first, other], [other, first], [first, other, first]] {
                #expect(StudioServiceRows.components(rows)[kind] == nil)
            }
        }
        var healthy = http
        healthy.kind = .smb
        var failed = healthy
        failed.lifecycle = .failed
        failed.lastError = "Cleanup unconfirmed"
        failed.healthEvidence = [.init(kind: .notObserved, summary: "Cleanup unconfirmed", observedAt: now)]
        for rows in [[healthy, failed, http], [http, failed, healthy]] {
            let result = StudioServiceRows.components(rows)
            #expect(result[.smb] == failed)
            #expect(result[.http] == http)
        }

        var recovery = smb
        recovery.lifecycle = .failed
        recovery.lastError = failed.lastError
        recovery.healthEvidence = failed.healthEvidence
        #expect(StudioServiceRows.presented([smb])[.smb] == smb)
        #expect(StudioServiceRows.presented([smb, smb])[.smb] == nil)
        for rows in [[smb, recovery], [recovery, smb]] {
            let retained = try #require(StudioServiceRows.presented(rows)[.smb])
            #expect(retained.hasUnconfirmedSMBCleanup)
            #expect(retained.detail == "Cleanup unconfirmed")
            #expect(!retained.isHealthy)
        }
    }

    @Test("Only a current menu with the same nonzero generation can confirm a reported publication")
    func menuObservation() {
        var menu = active
        menu.observedAt = now.addingTimeInterval(-15)
        #expect(ready([smb], menu: menu))
        for offset in [-15.001, 0.001] {
            menu.observedAt = now.addingTimeInterval(offset)
            #expect(!ready([smb], menu: menu))
        }
        menu = active
        menu.state = .none
        #expect(!ready([smb], menu: menu))
        menu.state = .unavailable
        #expect(!ready([smb], menu: menu))
        menu = active
        menu.generationID = UUID()
        #expect(!ready([smb], menu: menu))
        menu.generationID = nil
        #expect(!ready([smb], menu: menu))
        var row = smb
        for id in [nil, "", "invalid", PXECoreContractIdentifiers.zeroUUID.uuidString] {
            row.activeGeneration = id
            #expect(!ready([row]))
        }
    }

    @Test("Readiness belongs to a running service and the same typed observation")
    func typedEvidence() {
        var row = smb
        row.healthEvidence[1].kind = .ownedShare
        #expect(!ready([row]))
        row = smb
        row.healthEvidence[1].summary = ""
        #expect(ready([row]))
        row.healthEvidence[1].observedAt = now.addingTimeInterval(-1)
        #expect(!ready([row]))
        row.observedAt = row.healthEvidence[1].observedAt
        #expect(ready([row]))
        for offset in [-16.0, 1.0] {
            row.healthEvidence[1].observedAt = now.addingTimeInterval(offset)
            row.observedAt = row.healthEvidence[1].observedAt
            #expect(!ready([row]))
        }
        row = smb
        row.observedAt = nil
        #expect(!ready([row]))
        row = smb
        row.healthEvidence[0].kind = .notObserved
        #expect(!ready([row]))
        row = smb
        row.lastError = "Refresh failed"
        #expect(!ready([row]))
        row = smb
        row.observationAvailability = .stale
        #expect(!ready([row]))
        row = smb
        row.lifecycle = .failed
        #expect(!ready([row]))
    }

    @Test("Both TCP listeners must use the configured interface and address")
    func protectedEndpoints() {
        var row = smb
        for port in [1_024, 9_091, 65_535] {
            row.bindEndpoints[1].port = port
            #expect(ready([row]))
        }
        for port in [-1, 0, 80, 445, 1_023, 65_536] {
            row.bindEndpoints[1].port = port
            #expect(!ready([row]))
        }
        for index in 0...1 {
            row = smb
            row.bindEndpoints[index].transport = .udp
            #expect(!ready([row]))
            row = smb
            row.bindEndpoints[index].interfaceName = nil
            #expect(!ready([row]))
            row = smb
            row.bindEndpoints[index].address = "192.0.2.11"
            #expect(!ready([row]))
        }
        #expect(!ready([smb], address: "192.0.2.11"))
        #expect(!ready([smb], interface: "en8"))
        row = smb
        for i in 0...1 { row.bindEndpoints[i].interfaceName = "—" }
        #expect(!ready([row], interface: "—"))
        row = smb
        for i in 0...1 { row.bindEndpoints[i].address = "Not configured" }
        #expect(!ready([row], address: "Not configured"))
    }

    @Test("Unverified readiness has one neutral explanation and cleanup failures remain visible")
    func serviceHealth() {
        func health(_ row: StudioServiceState, _ availability: StudioObservationAvailability = .available,
                    ready: Bool = false) -> StudioServiceHealthPresentation {
            .resolve(service: row, availability: availability, protectedSMBReady: ready)
        }
        let pending = health(smb)
        #expect(pending.needsSMBRefresh)
        #expect(pending.value.contains("Refresh"))
        #expect(!pending.value.contains("Verified test share"))
        #expect(pending.symbol != "checkmark.circle.fill")
        #expect(health(smb, ready: true).value == "Verified test share")
        #expect(!health(smb, .stale).needsSMBRefresh)
        #expect(!health(smb, .unavailable).needsSMBRefresh)
        var row = smb
        row.healthEvidence.removeLast()
        #expect(health(row).value == "One temporary share")
        row.lifecycle = .failed
        row.lastError = "Retry share cleanup"
        row.healthEvidence[0].kind = .notObserved
        #expect(row.hasUnconfirmedSMBCleanup)
        #expect(!health(row).needsSMBRefresh)
        #expect(health(row).value == "Retry share cleanup")
        #expect(health(row).symbol != "checkmark.circle.fill")
        row = smb
        row.lifecycle = .stopped
        #expect(health(row).value == "Stopped")
        row.lifecycle = .failed
        row.healthEvidence[0].kind = .notObserved
        row.healthEvidence[0].summary = "Previous cleanup is unconfirmed"
        #expect(row.detail == "Previous cleanup is unconfirmed")
        #expect(health(row).value == row.detail)
        #expect(!health(row).needsSMBRefresh)
    }
}
