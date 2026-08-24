import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Windows SMB profile tokens")
@MainActor
struct WindowsSMBProfileTokenTests {
    @Test("authenticated Windows profiles receive one launch-scoped token")
    func reconcilesOnlyAuthenticatedWindowsProfiles() {
        let windowsImage = image(family: .windows)
        let linuxImage = image(family: .ubuntu)
        let authenticated = profile(imageID: windowsImage.id, mode: .authenticatedSession)
        let local = profile(imageID: windowsImage.id, mode: .notRequired)
        let linux = profile(imageID: linuxImage.id, mode: .authenticatedSession)
        let store = StudioWindowsSMBProfileTokenStore()

        store.reconcile(
            profiles: [authenticated, local, linux],
            images: [windowsImage, linuxImage]
        )

        #expect(store.isReady(for: authenticated.id))
        #expect(store.presentation(for: authenticated.id)?.fingerprint.count == 16)
        #expect(store.presentation(for: local.id) == nil)
        #expect(store.presentation(for: linux.id) == nil)
    }

    @Test("a token is consumed once and only explicit regeneration replaces it")
    func consumesExactlyOnce() throws {
        let store = StudioWindowsSMBProfileTokenStore()
        let profileID = UUID()
        let first = try store.regenerate(profileID: profileID)

        let consumed = try store.consume(profileID: profileID)
        #expect(consumed.state == .consumed)
        #expect(!store.isReady(for: profileID))
        #expect(throws: StudioWindowsSMBProfileTokenError.self) {
            try store.consume(profileID: profileID)
        }

        let replacement = try store.regenerate(profileID: profileID)
        #expect(replacement.state == .ready)
        #expect(replacement.fingerprint != first.fingerprint)
        #expect(store.isReady(for: profileID))
    }

    @Test("closing the app drops every token presentation and capability")
    func dropsAllTokens() throws {
        let store = StudioWindowsSMBProfileTokenStore()
        let profileID = UUID()
        _ = try store.regenerate(profileID: profileID)

        store.dropAll()

        #expect(store.presentation(for: profileID) == nil)
        #expect(!store.isReady(for: profileID))
    }

    private func image(family: StudioImageFamily) -> StudioBootImage {
        StudioBootImage(
            id: UUID(),
            name: family.rawValue,
            release: "test",
            family: family,
            architecture: "x86_64",
            sizeBytes: 1,
            readiness: .ready,
            secureBoot: false,
            checksum: String(repeating: "a", count: 64),
            importedAt: Date(),
            sourceFilename: "test.iso"
        )
    }

    private func profile(
        imageID: UUID,
        mode: PXECore.WindowsSMBProfileMode
    ) -> StudioBootProfile {
        StudioBootProfile(
            id: UUID(),
            name: "Profile",
            subtitle: "Test",
            imageID: imageID,
            isEnabled: true,
            isDefault: false,
            timeoutSeconds: 8,
            firmware: "uefiX64",
            windowsSMBMode: mode
        )
    }
}
