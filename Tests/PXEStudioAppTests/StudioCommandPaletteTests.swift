import Foundation
import Testing
@testable import PXEStudioApp

@Suite("Command palette search and safe navigation")
struct StudioCommandPaletteTests {
    @Test("exact catalog names outrank destination keywords and broad matches")
    func exactNameRanking() throws {
        let image = paletteImage(name: "Diagnostics")
        let profile = paletteProfile(name: "Diagnostics Lab")
        let catalog = paletteCatalog(images: [image], profiles: [profile])

        let result = StudioCommandPaletteSearch.results(for: "Diagnostics", in: catalog)
        let imageEntry = try #require(result.entries.first { $0.action == .openImage(image.id) })
        let checksIndex = try #require(result.entries.firstIndex { $0.action == .runDiagnostics })
        let imageIndex = try #require(result.entries.firstIndex { $0.id == imageEntry.id })
        #expect(imageIndex < checksIndex)
        #expect(result.entries.contains { $0.action == .openProfile(profile.id) })
    }

    @Test("search accepts accents, case and terms from image metadata")
    func metadataAndAccentSearch() throws {
        var image = paletteImage(name: "Ubuntu Résumé")
        image.architecture = "x86_64"
        image.release = "24.04"
        let catalog = paletteCatalog(images: [image])

        let result = StudioCommandPaletteSearch.results(for: "  RESUME   24.04  X86_64 ", in: catalog)
        let entry = try #require(result.entries.first)
        #expect(entry.action == .openImage(image.id))
        #expect(result.totalCount == 1)
        #expect(StudioCommandPaletteSearch.results(for: "missing installer", in: catalog).totalCount == 0)
    }

    @Test("disabled mutations explain prerequisites while saved catalog navigation remains available")
    func unavailableActionsDoNotHideSavedMedia() throws {
        var image = paletteImage(name: "Needs preparation")
        image.readiness = .actionRequired
        let profile = paletteProfile(name: "Saved disabled profile")
        let reason = "Reconnect the privileged helper before importing images."
        let catalog = StudioCommandPaletteSearch.catalog(
            images: [image],
            profiles: [profile],
            importAvailability: .disabled(reason),
            diagnosticsAvailability: .disabled("Diagnostics are already running."),
            profileCreationAvailability: .disabled("Wait for the current profile operation to finish.")
        )

        let importEntry = try #require(catalog.first { $0.action == .importISO })
        #expect(importEntry.availability.disabledReason == reason)
        #expect(!importEntry.availability.isEnabled)
        #expect(catalog.first { $0.action == .openImage(image.id) }?.availability.isEnabled == true)
        #expect(catalog.first { $0.action == .openProfile(profile.id) }?.availability.isEnabled == true)
        #expect(catalog.first { $0.action == .navigate(.profiles) }?.availability.isEnabled == true)
        #expect(StudioCommandPaletteSearch.nextSelection(in: catalog, currentID: nil, direction: 1) == "operations")
    }

    @Test("keyboard selection skips disabled commands and wraps safely")
    func keyboardSelection() {
        let entries = [
            paletteEntry(id: "blocked", availability: .disabled("Wait for another import.")),
            paletteEntry(id: "first"),
            paletteEntry(id: "last"),
        ]
        #expect(StudioCommandPaletteSearch.nextSelection(in: entries, currentID: nil, direction: 1) == "first")
        #expect(StudioCommandPaletteSearch.nextSelection(in: entries, currentID: "first", direction: -1) == "last")
        #expect(StudioCommandPaletteSearch.nextSelection(in: entries, currentID: "last", direction: 1) == "first")
        #expect(StudioCommandPaletteSearch.nextSelection(in: [entries[0]], currentID: nil, direction: 1) == nil)
        #expect(StudioCommandPaletteSearch.nextSelection(in: [], currentID: nil, direction: -1) == nil)
    }

    @Test("result limits preserve match counts and UUID identity for duplicate names")
    func boundedResultsAndIdentity() throws {
        let images = (0..<100).map { _ in paletteImage(name: "Ubuntu") }
        let catalog = paletteCatalog(images: images)
        let result = StudioCommandPaletteSearch.results(for: "Ubuntu", in: catalog, limit: 17)

        #expect(result.totalCount == 100)
        #expect(result.entries.count == 17)
        #expect(Set(result.entries.map(\.id)).count == 17)
        #expect(result.entries.allSatisfy { $0.section == .images })
        #expect(result == StudioCommandPaletteSearch.results(for: "Ubuntu", in: catalog, limit: 17))
        #expect(StudioCommandPaletteSearch.results(for: "Ubuntu", in: catalog, limit: 0).entries.isEmpty)
    }

    @Test("default quick actions request explicit workflows rather than starting PXE")
    func defaultCommandIsImport() throws {
        let catalog = paletteCatalog()
        let result = StudioCommandPaletteSearch.results(for: "", in: catalog)
        let firstID = try #require(StudioCommandPaletteSearch.nextSelection(in: result.entries, currentID: nil, direction: 1))
        let first = try #require(result.entries.first { $0.id == firstID })
        #expect(first.action == .importISO)
        #expect(result.sections.first?.section == .quickActions)
        #expect(catalog.contains { $0.action == .showOperations })
        #expect(catalog.contains { $0.action == .openSettings })
    }
}

private func paletteCatalog(
    images: [StudioBootImage] = [],
    profiles: [StudioBootProfile] = []
) -> [StudioCommandPaletteEntry] {
    StudioCommandPaletteSearch.catalog(
        images: images,
        profiles: profiles,
        importAvailability: .enabled("Import installation media."),
        diagnosticsAvailability: .enabled("Run checks."),
        profileCreationAvailability: .enabled("Open the setup assistant.")
    )
}

private func paletteEntry(
    id: String,
    availability: StudioControlAvailability = .enabled("Open Operations.")
) -> StudioCommandPaletteEntry {
    .init(id: id, section: .quickActions, title: id, subtitle: "", symbol: "circle", action: .showOperations, availability: availability)
}

private func paletteImage(name: String) -> StudioBootImage {
    .init(
        id: UUID(),
        name: name,
        release: "24.04",
        family: .ubuntu,
        architecture: "amd64",
        sizeBytes: 4_096,
        readiness: .ready,
        secureBoot: false,
        checksum: "",
        importedAt: Date(timeIntervalSince1970: 0),
        note: nil
    )
}

private func paletteProfile(name: String) -> StudioBootProfile {
    .init(
        id: UUID(),
        name: name,
        subtitle: "Ubuntu installation",
        imageID: nil,
        isEnabled: false,
        isDefault: false,
        timeoutSeconds: 8,
        firmware: "UEFI"
    )
}
