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

    @Test("Update callbacks use an inclusive 30-second elapsed window independent of wall time")
    func callbackLifetime() {
        let start = ContinuousClock.now
        let admission = StudioUpdateAdmission(issuedAt: start)
        #expect(!admission.isCurrent(at: start.advanced(by: .nanoseconds(-1))))
        #expect(admission.isCurrent(at: start))
        let limit = start.advanced(by: .seconds(30))
        #expect(admission.isCurrent(at: limit))
        #expect(!admission.isCurrent(at: limit.advanced(by: .nanoseconds(1))))
    }

    @Test("A retained public key cannot enable a missing or blank update feed")
    func missingOrBlankFeed() {
        for value in [nil, "", "  \n"] as [String?] {
            var info = settings()
            info["SUFeedURL"] = value
            let configuration = StudioUpdateConfiguration(infoDictionary: info)
            #expect(!configuration.isConfigured)
            #expect(configuration.feedURL == nil)
            #expect(configuration.issue?.contains("No signed update channel") == true)
            #expect(configuration.issue?.contains("matching installer") == true)
            #expect(!configuration.permitsUpgrade(to: "126"))
        }
    }

    @Test("A malformed feed is distinct from an intentionally unconfigured build")
    func malformedFeedSetting() {
        var info = settings()
        for value in [false, 125, ["URL": "https://updates.example.test/feed"]] as [Any] {
            info[StudioUpdateConfiguration.feedURLKey] = value
            let configuration = StudioUpdateConfiguration(infoDictionary: info)
            #expect(!configuration.isConfigured)
            #expect(configuration.issue?.contains("URL string") == true)
            #expect(configuration.feedURL == nil)
            #expect(!configuration.permitsUpgrade(to: "126"))
        }
        info[StudioUpdateConfiguration.feedURLKey] = "http://updates.example.test/feed"
        let insecure = StudioUpdateConfiguration(infoDictionary: info)
        #expect(!insecure.isConfigured)
        #expect(insecure.issue?.contains("HTTPS URL") == true)
    }

    @Test("Malformed feed authorities and raw whitespace cannot select an update")
    func malformedFeedIdentity() {
        var info = settings()
        for feed in [
            "https://[]/feed", "https://%00/feed", "https://%20/feed", "https://%2F/feed",
            "https://updates.example.test:65536/feed", "https://updates.example.test:184467440737095516160/feed",
            " https://updates.example.test/feed",
            "https://updates.example.test/ leading", "https://updates.example.test/app\ncast.xml",
        ] {
            info[StudioUpdateConfiguration.feedURLKey] = feed
            let configuration = StudioUpdateConfiguration(infoDictionary: info)
            #expect(!configuration.isConfigured)
            #expect(configuration.feedURL == nil)
            #expect(configuration.issue?.contains("HTTPS URL") == true)
            #expect(!configuration.permitsUpgrade(to: "126"))
        }
        for feed in ["https://updates.example.test:8443/a%20b.xml", "https://[2001:db8::1]/feed"] {
            info[StudioUpdateConfiguration.feedURLKey] = feed
            #expect(StudioUpdateConfiguration(infoDictionary: info).feedURL?.absoluteString == feed)
        }
    }

    @Test("A missing or blank current channel falls back to the same legacy value as About")
    func legacyChannelMatchesDisplay() {
        for current in [nil, "  \n"] as [String?] {
            var info = settings()
            info[StudioBuildInfo.releaseChannelKey] = current
            info[StudioBuildInfo.legacyReleaseChannelKey] = "  Preview-2 "
            let configuration = StudioUpdateConfiguration(infoDictionary: info)
            #expect(StudioBuildInfo(infoDictionary: info).releaseChannel == "Preview-2")
            #expect(configuration.isConfigured)
            #expect(configuration.channel == "preview-2")
        }
    }

    @Test("The current channel overrides legacy metadata, including explicit Stable")
    func currentChannelHasPriority() {
        var info = settings()
        info[StudioBuildInfo.legacyReleaseChannelKey] = "Beta"
        let stable = StudioUpdateConfiguration(infoDictionary: info)
        #expect(stable.isConfigured)
        #expect(stable.channel == nil)

        info[StudioBuildInfo.releaseChannelKey] = "Canary_3"
        let custom = StudioUpdateConfiguration(infoDictionary: info)
        #expect(custom.isConfigured)
        #expect(custom.channel == "canary_3")
    }

    @Test("Invalid channel metadata cannot fall back to an eligible update")
    func invalidEffectiveChannel() {
        for current in [nil, "bad channel", "Kind"] as [String?] {
            var info = settings()
            info[StudioBuildInfo.releaseChannelKey] = current
            info[StudioBuildInfo.legacyReleaseChannelKey] = current == nil ? "bad channel" : "Stable"
            let configuration = StudioUpdateConfiguration(infoDictionary: info)
            #expect(!configuration.isConfigured)
            #expect(configuration.issue?.contains("channel") == true)
            #expect(configuration.feedHost == nil)
            #expect(!configuration.permitsUpgrade(to: "126"))
        }
    }

    @Test("A non-text effective channel cannot select legacy or default updates")
    func malformedChannelType() {
        for malformed in [false, 125, ["Preview"], ["name": "Preview"]] as [Any] {
            var info = settings()
            info[StudioBuildInfo.legacyReleaseChannelKey] = malformed
            let stable = StudioUpdateConfiguration(infoDictionary: info)
            #expect(stable.isConfigured)
            #expect(stable.channel == nil)

            for (current, legacy) in [(malformed, "Preview"), (nil, malformed), ("  ", malformed)] as [(Any?, Any)] {
                info[StudioBuildInfo.releaseChannelKey] = current
                info[StudioBuildInfo.legacyReleaseChannelKey] = legacy
                let configuration = StudioUpdateConfiguration(infoDictionary: info)
                let buildInfo = StudioBuildInfo(infoDictionary: info)
                #expect(buildInfo.releaseChannel == "Invalid")
                #expect(buildInfo.updateChannelLabel == "Invalid")
                #expect(!configuration.isConfigured)
                #expect(configuration.issue?.contains("channel") == true)
                #expect(configuration.feedURL == nil)
                #expect(!configuration.permitsUpgrade(to: "126"))
            }
        }
    }

    @Test("Missing metadata is distinct from a custom channel named Unspecified")
    func missingAndLiteralChannel() {
        var info = settings()
        info[StudioBuildInfo.releaseChannelKey] = nil
        #expect(StudioBuildInfo(infoDictionary: info).updateChannelLabel == "Stable")
        let absent = StudioUpdateConfiguration(infoDictionary: info)
        #expect(StudioBuildInfo(infoDictionary: info).releaseChannel == "Unspecified")
        #expect(absent.isConfigured)
        #expect(absent.channel == nil)

        info[StudioBuildInfo.legacyReleaseChannelKey] = "Unspecified"
        let explicit = StudioUpdateConfiguration(infoDictionary: info)
        #expect(explicit.isConfigured)
        #expect(explicit.channel == "unspecified")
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
