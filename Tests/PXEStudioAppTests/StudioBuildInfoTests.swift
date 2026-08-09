import Testing
@testable import PXEStudioApp

@Suite("Studio build information")
struct StudioBuildInfoTests {
    @Test("version, build, and channel come from bundle metadata")
    func readsBundleMetadata() {
        let buildInfo = StudioBuildInfo(infoDictionary: [
            "CFBundleShortVersionString": "2.4.1",
            "CFBundleVersion": "87",
            StudioBuildInfo.releaseChannelKey: "Preview",
        ])

        #expect(buildInfo.version == "2.4.1")
        #expect(buildInfo.build == "87")
        #expect(buildInfo.releaseChannel == "Preview")
        #expect(buildInfo.versionAndBuild == "2.4.1 (87)")
    }

    @Test("missing metadata is reported honestly")
    func reportsMissingMetadata() {
        let buildInfo = StudioBuildInfo(infoDictionary: [
            "CFBundleShortVersionString": "  ",
            StudioBuildInfo.releaseChannelKey: "",
        ])

        #expect(buildInfo.version == "Unknown")
        #expect(buildInfo.build == "Unknown")
        #expect(buildInfo.releaseChannel == "Unspecified")
        #expect(buildInfo.versionAndBuild == "Unknown")
    }

    @Test("legacy release metadata remains readable during the brand migration")
    func readsLegacyReleaseChannel() {
        let buildInfo = StudioBuildInfo(infoDictionary: [
            StudioBuildInfo.legacyReleaseChannelKey: "Legacy Preview",
        ])

        #expect(buildInfo.releaseChannel == "Legacy Preview")
    }

    @Test("current release metadata takes precedence over the legacy key")
    func currentReleaseChannelWins() {
        let buildInfo = StudioBuildInfo(infoDictionary: [
            StudioBuildInfo.releaseChannelKey: "Current Preview",
            StudioBuildInfo.legacyReleaseChannelKey: "Legacy Preview",
        ])

        #expect(buildInfo.releaseChannel == "Current Preview")
    }
}
