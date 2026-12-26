import Foundation
import Testing
@testable import PXEStudioApp

@Suite("Update admission from bundle metadata")
struct StudioUpdatePolicyTests {
    private func settings(build: String = "125") -> [String: Any] {
        [
            "CFBundleVersion": build,
            "SUFeedURL": "https://updates.example.test/appcast.xml",
            "SUPublicEDKey": Data(repeating: 0x42, count: 32).base64EncodedString(),
            "PXEaseReleaseChannel": "Stable",
        ]
    }

    @Test("A retained public key cannot enable a missing or blank update feed")
    func missingOrBlankFeed() {
        for value in [nil, "", "  \n"] as [String?] {
            var info = settings()
            info["SUFeedURL"] = value
            let configuration = StudioUpdateConfiguration(infoDictionary: info)
            #expect(!configuration.isConfigured)
            #expect(configuration.feedURL == nil)
            #expect(configuration.issue != nil)
            #expect(!configuration.permitsUpgrade(to: "126"))
        }
    }

    @Test("Compare the displayed build numerically and retain all significant fields")
    func numericVersionOrdering() {
        let info = settings(build: " 125.9.0 ")
        let configuration = StudioUpdateConfiguration(infoDictionary: info)
        #expect(StudioBuildInfo(infoDictionary: info).build == "125.9.0")
        #expect(configuration.isConfigured)
        #expect(!configuration.permitsUpgrade(to: "125.9"))
        #expect(!configuration.permitsUpgrade(to: "125.009.0.0"))
        #expect(!configuration.permitsUpgrade(to: "125.8.999"))
        #expect(configuration.permitsUpgrade(to: "125.10"))
        #expect(configuration.permitsUpgrade(to: "125.9.0.1"))
    }

    @Test("An invalid component disables admission on either side", arguments: [
        "+126", "126.-0", "126.+1", "-0", "126.", "126..1", "١٢٦", "18446744073709551616"
    ])
    func invalidCurrentOrCandidateBuild(build: String) {
        let invalid = StudioUpdateConfiguration(infoDictionary: settings(build: build))
        #expect(!invalid.isConfigured)
        #expect(!invalid.permitsUpgrade(to: "127"))
        let valid = StudioUpdateConfiguration(infoDictionary: settings())
        #expect(valid.isConfigured)
        #expect(!valid.permitsUpgrade(to: build))
    }
}
