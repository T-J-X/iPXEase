import Testing
@testable import PXEStudioApp

@Suite("PXEase brand identity")
struct StudioBrandTests {
    @Test("public brand metadata is stable and links to the owner")
    func metadata() {
        #expect(StudioBrand.displayName == "PXEase")
        #expect(StudioBrand.githubUsername == "T-J-X")
        #expect(StudioBrand.githubProfileURL.scheme == "https")
        #expect(StudioBrand.githubProfileURL.host == "github.com")
        #expect(StudioBrand.githubProfileURL.path == "/T-J-X")
        #expect(StudioBrand.creationYear == 2026)
    }
}
