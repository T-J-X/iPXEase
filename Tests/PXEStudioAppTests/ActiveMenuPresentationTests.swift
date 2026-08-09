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

        let presentation = StudioActiveBootMenuPresentation.resolve(snapshot)
        #expect(presentation.state == PXECore.BootMenuPublicationState.active)
        #expect(presentation.entries.map { $0.title } == ["Published Ubuntu 24.04"])
        #expect(presentation.defaultEntryID == entry.id)
        #expect(presentation.desiredMatchesActive == false)
        #expect(presentation.detail.contains("differs"))
    }

    @Test("missing and legacy Active metadata are unavailable rather than inferred")
    func unavailableDoesNotFallbackToDesiredProfiles() {
        let missing = StudioActiveBootMenuPresentation.resolve(nil)
        #expect(missing.state == .unavailable)
        #expect(missing.entries.isEmpty)

        let legacy = PXECore.BootMenuPublicationSnapshot(
            state: .unavailable,
            observedAt: Date(),
            reason: "Legacy Active generation has no immutable menu metadata."
        )
        let legacyPresentation = StudioActiveBootMenuPresentation.resolve(legacy)
        #expect(legacyPresentation.entries.isEmpty)
        #expect(legacyPresentation.detail.contains("Legacy Active"))
    }
}
