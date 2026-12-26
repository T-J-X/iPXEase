import Foundation
import Testing
@testable import PXEStudioApp

@Suite("Sparkle 2 update configuration validation", .serialized)
@MainActor
struct SparkleUpdateConfigurationE2ETests {

    private let canonicalFeedURL = "https://github.com/T-J-X/IPXease/releases/latest/download/appcast.xml"
    private let samplePublicKeyBase64 = Data(repeating: 0x42, count: 32).base64EncodedString()

    // MARK: - Valid Configuration Acceptance

    @Test("sample update settings with a valid public key length are accepted")
    func validCanonicalConfiguration() throws {
        let dictionary: [String: Any] = [
            StudioUpdateConfiguration.feedURLKey: canonicalFeedURL,
            StudioUpdateConfiguration.publicKeyKey: samplePublicKeyBase64,
            "CFBundleVersion": "13",
            StudioBuildInfo.releaseChannelKey: "Stable",
        ]

        let configuration = StudioUpdateConfiguration(infoDictionary: dictionary)

        #expect(configuration.isConfigured)
        #expect(configuration.issue == nil)
        #expect(configuration.feedURL?.absoluteString == canonicalFeedURL)
        #expect(configuration.feedHost == "github.com")
        // In Sparkle 2, "Stable" is the default un-named channel represented as nil
        #expect(configuration.channel == nil)
    }

    @Test("channel normalization treats Stable as default channel and normalizes custom channels")
    func channelNormalization() {
        for stableVariant in ["Stable", "stable", "STABLE", "  Stable  "] {
            let dictionary: [String: Any] = [
                StudioUpdateConfiguration.feedURLKey: canonicalFeedURL,
                StudioUpdateConfiguration.publicKeyKey: samplePublicKeyBase64,
                "CFBundleVersion": "13",
                StudioBuildInfo.releaseChannelKey: stableVariant,
            ]
            let configuration = StudioUpdateConfiguration(infoDictionary: dictionary)
            #expect(configuration.isConfigured)
            #expect(configuration.channel == nil)
        }

        // Custom valid channels (e.g. beta, preview) are lowercased and retained
        for customChannel in ["beta", "Beta", "preview-2", "insider_track"] {
            let dictionary: [String: Any] = [
                StudioUpdateConfiguration.feedURLKey: canonicalFeedURL,
                StudioUpdateConfiguration.publicKeyKey: samplePublicKeyBase64,
                "CFBundleVersion": "13",
                StudioBuildInfo.releaseChannelKey: customChannel,
            ]
            let configuration = StudioUpdateConfiguration(infoDictionary: dictionary)
            #expect(configuration.isConfigured)
            #expect(configuration.channel == customChannel.lowercased())
        }

        // Unsupported characters in channel name are rejected
        let invalidDictionary: [String: Any] = [
            StudioUpdateConfiguration.feedURLKey: canonicalFeedURL,
            StudioUpdateConfiguration.publicKeyKey: samplePublicKeyBase64,
            "CFBundleVersion": "13",
            StudioBuildInfo.releaseChannelKey: "beta!@#$",
        ]
        let invalidConfig = StudioUpdateConfiguration(infoDictionary: invalidDictionary)
        #expect(!invalidConfig.isConfigured)
        #expect(invalidConfig.issue?.contains("unsupported characters") == true)
    }

    // MARK: - Feed URL Security Invariants

    @Test("insecure HTTP feed URLs are strictly rejected")
    func insecureHTTPFeedRejected() {
        let dictionary: [String: Any] = [
            StudioUpdateConfiguration.feedURLKey: "http://github.com/T-J-X/IPXease/releases/latest/download/appcast.xml",
            StudioUpdateConfiguration.publicKeyKey: samplePublicKeyBase64,
            "CFBundleVersion": "13",
        ]
        let configuration = StudioUpdateConfiguration(infoDictionary: dictionary)

        #expect(!configuration.isConfigured)
        #expect(configuration.issue?.contains("HTTPS URL") == true)
        #expect(configuration.feedURL == nil)
    }

    @Test("feed URLs with user credentials are strictly rejected")
    func credentialedFeedURLRejected() {
        let dictionary: [String: Any] = [
            StudioUpdateConfiguration.feedURLKey: "https://user:secret@github.com/T-J-X/IPXease/appcast.xml",
            StudioUpdateConfiguration.publicKeyKey: samplePublicKeyBase64,
            "CFBundleVersion": "13",
        ]
        let configuration = StudioUpdateConfiguration(infoDictionary: dictionary)

        #expect(!configuration.isConfigured)
        #expect(configuration.issue?.contains("credentials") == true)
    }

    @Test("feed URLs with query parameters or fragments are strictly rejected")
    func queryAndFragmentFeedURLsRejected() {
        let withQuery: [String: Any] = [
            StudioUpdateConfiguration.feedURLKey: "https://github.com/T-J-X/IPXease/appcast.xml?build=13",
            StudioUpdateConfiguration.publicKeyKey: samplePublicKeyBase64,
            "CFBundleVersion": "13",
        ]
        let withFragment: [String: Any] = [
            StudioUpdateConfiguration.feedURLKey: "https://github.com/T-J-X/IPXease/appcast.xml#latest",
            StudioUpdateConfiguration.publicKeyKey: samplePublicKeyBase64,
            "CFBundleVersion": "13",
        ]

        #expect(!StudioUpdateConfiguration(infoDictionary: withQuery).isConfigured)
        #expect(!StudioUpdateConfiguration(infoDictionary: withFragment).isConfigured)
    }

    // MARK: - Public Key Security Invariants

    @Test("public key must be valid base64 of exactly 32 bytes")
    func publicKeyLengthValidation() {
        // 16 bytes is too short
        let shortKey = Data(repeating: 0x42, count: 16).base64EncodedString()
        let shortDict: [String: Any] = [
            StudioUpdateConfiguration.feedURLKey: canonicalFeedURL,
            StudioUpdateConfiguration.publicKeyKey: shortKey,
            "CFBundleVersion": "13",
        ]
        #expect(!StudioUpdateConfiguration(infoDictionary: shortDict).isConfigured)

        // 64 bytes is too long (must be 32-byte Ed25519 public key)
        let longKey = Data(repeating: 0x42, count: 64).base64EncodedString()
        let longDict: [String: Any] = [
            StudioUpdateConfiguration.feedURLKey: canonicalFeedURL,
            StudioUpdateConfiguration.publicKeyKey: longKey,
            "CFBundleVersion": "13",
        ]
        #expect(!StudioUpdateConfiguration(infoDictionary: longDict).isConfigured)

        // Invalid base64 string
        let nonBase64Dict: [String: Any] = [
            StudioUpdateConfiguration.feedURLKey: canonicalFeedURL,
            StudioUpdateConfiguration.publicKeyKey: "not-a-base64-string!@#$%",
            "CFBundleVersion": "13",
        ]
        #expect(!StudioUpdateConfiguration(infoDictionary: nonBase64Dict).isConfigured)
    }

    // MARK: - Version & Upgrade Admission Policy

    @Test("CFBundleVersion requires unsigned decimal fields", arguments: [
        "unversioned-dev-build", "+13", "13.-0", "13.+1"
    ])
    func nonNumericBundleVersionRejected(version: String) {
        let dictionary: [String: Any] = [
            StudioUpdateConfiguration.feedURLKey: canonicalFeedURL,
            StudioUpdateConfiguration.publicKeyKey: samplePublicKeyBase64,
            "CFBundleVersion": version,
        ]
        let configuration = StudioUpdateConfiguration(infoDictionary: dictionary)

        #expect(!configuration.isConfigured)
        #expect(configuration.issue?.contains("monotonic numeric version") == true)
    }

    @Test("strictly newer monotonic builds are admitted while older or equal builds are rejected")
    func monotonicUpgradeAdmissionPolicy() {
        let dictionary: [String: Any] = [
            StudioUpdateConfiguration.feedURLKey: canonicalFeedURL,
            StudioUpdateConfiguration.publicKeyKey: samplePublicKeyBase64,
            "CFBundleVersion": "13",
            StudioBuildInfo.releaseChannelKey: "Stable",
        ]
        let configuration = StudioUpdateConfiguration(infoDictionary: dictionary)
        #expect(configuration.isConfigured)

        // Newer builds admitted
        #expect(configuration.permitsUpgrade(to: "14"))
        #expect(configuration.permitsUpgrade(to: "13.1"))
        #expect(configuration.permitsUpgrade(to: "13.0.1"))
        #expect(configuration.permitsUpgrade(to: "100"))

        // Equal or older builds rejected
        #expect(!configuration.permitsUpgrade(to: "13"))
        #expect(!configuration.permitsUpgrade(to: "13.0.0"))
        #expect(!configuration.permitsUpgrade(to: "12"))
        #expect(!configuration.permitsUpgrade(to: "12.99.99"))
        #expect(!configuration.permitsUpgrade(to: "1"))

        // Malformed candidates rejected safely
        #expect(!configuration.permitsUpgrade(to: "beta-release"))
        #expect(!configuration.permitsUpgrade(to: ""))
        #expect(!configuration.permitsUpgrade(to: "-5"))
        #expect(!configuration.permitsUpgrade(to: "+14"))
        #expect(!configuration.permitsUpgrade(to: "14.-0"))
        #expect(!configuration.permitsUpgrade(to: "14.+1"))
    }
}
