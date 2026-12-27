import PXECore
import Testing
@testable import PXEStudioApp

@Suite("IPXease brand identity")
struct StudioBrandTests {
    @Test("public brand metadata is stable and links to the owner")
    func metadata() {
        #expect(StudioBrand.displayName == "IPXease")
        #expect(StudioBrand.githubUsername == "T-J-X")
        #expect(StudioBrand.githubProfileURL.scheme == "https")
        #expect(StudioBrand.githubProfileURL.host == "github.com")
        #expect(StudioBrand.githubProfileURL.path == "/T-J-X")
        #expect(StudioBrand.creationYear == 2026)
    }

    @Test("Download notes preserve publisher wording and update only app-owned text")
    func downloadNotes() {
        let supplied = "Use /Volumes/PXEase Media for the iPXEase migration."
        for tier in [DownloadProviderTrustTier.communitySigned, .officialUserConfigured, .userTrusted] {
            #expect(StudioBrand.displayDownloadNotes(supplied, from: tier) == supplied)
        }
        let local = UserTrustedDownloadSourceInstallRequest.artifactReleaseNotes
        #expect(StudioBrand.displayDownloadNotes(local, from: .userTrusted).hasPrefix("IPXease will accept"))
        let builtIn = "PXEase keeps this image Action Required."
        #expect(StudioBrand.displayDownloadNotes(builtIn, from: .officialBuiltIn)
            == "IPXease keeps this image Action Required.")
        #expect(StudioBrand.displayDownloadNotes("iPXEase text", from: .officialBuiltIn) == "iPXEase text")
    }
}
