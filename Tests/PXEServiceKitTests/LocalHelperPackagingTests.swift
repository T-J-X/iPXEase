import Foundation
import Testing

@Suite("Local helper packaging contract")
struct LocalHelperPackagingTests {
    private var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    @Test("the local lane is parseable and isolated from Developer ID tooling")
    func localLaneIsExplicit() throws {
        let localBuild = try source("Scripts/build-local-helper-installer.sh")
        let localPostinstall = try source("Scripts/LocalInstaller/postinstall")
        let localLegacyPlist = try plist("Resources/Helper/dev.pxestudio.daemon.local.plist")
        let releaseBuild = try source("Scripts/build-app.sh")
        let releaseInstaller = try source("Scripts/build-installer.sh")
        let uninstall = try source("Scripts/uninstall.sh")

        for script in [
            "Scripts/build-local-helper-installer.sh",
            "Scripts/LocalInstaller/postinstall",
        ] {
            let result = try runZsh(arguments: ["-n", script])
            #expect(result == 0, Comment(rawValue: script))
        }

        #expect(localBuild.contains("CODE_SIGN_IDENTITY=-"))
        #expect(localBuild.contains("AD_HOC_CODE_SIGNING_ALLOWED=YES"))
        #expect(localBuild.contains("PXEStudioLocalAdHoc.entitlements"))
        #expect(localBuild.contains("PXEStudioDaemonLocalAdHoc.entitlements"))
        #expect(localBuild.contains("--noextattr"))
        #expect(localBuild.contains("peer-pair.plist"))
        #expect(localBuild.contains("dev.pxestudio.daemon.local.plist"))
        #expect(localBuild.contains("Library/LaunchDaemons"))
        #expect(localBuild.contains("dev.pxestudio.local-helper.component"))
        #expect(!releaseBuild.contains("PXEStudioLocalAdHoc"))
        #expect(!releaseBuild.contains("disable-library-validation"))
        #expect(!releaseInstaller.contains("local-helper"))

        #expect(localPostinstall.contains("pair_root=\"/Library/Application Support/PXEase\""))
        #expect(localPostinstall.contains("/usr/bin/codesign --verify --deep --strict"))
        #expect(localPostinstall.contains("Signature=adhoc"))
        #expect(localPostinstall.contains("TeamIdentifier=not set"))
        #expect(localPostinstall.contains("--help"))
        #expect(localPostinstall.contains("launchctl bootstrap system"))
        #expect(localPostinstall.contains("expected_legacy_program"))
        #expect(localPostinstall.contains("escaped_helper_identifier"))
        #expect(localLegacyPlist["Label"] as? String == "dev.pxestudio.daemon")
        #expect((localLegacyPlist["ProgramArguments"] as? [String]) == [
            "/Applications/PXE Studio.app/Contents/Library/LaunchServices/PXEStudioDaemon",
        ])
        #expect(uninstall.contains("local_pair_root=\"/Library/Application Support/PXEase\""))
        #expect(uninstall.contains("local_component_receipt=\"dev.pxestudio.local-helper.component\""))
        #expect(uninstall.contains("legacy_daemon_plist=\"$legacy_daemon_root/dev.pxestudio.daemon.plist\""))
        #expect(uninstall.contains("Removed: $legacy_daemon_plist"))

        let preinstall = try source("Scripts/Installer/preinstall")
        #expect(preinstall.contains("dscl . -search /Groups GroupMembership"))
        #expect(!preinstall.contains("id -G \"$service_name\""))
        #expect(preinstall.contains("dsAttrTypeNative:\" key"))
        #expect(preinstall.contains("$2 == attribute"))

        let appEntitlements = try plist("Resources/App/PXEStudioLocalAdHoc.entitlements")
        let helperEntitlements = try plist("Resources/Helper/PXEStudioDaemonLocalAdHoc.entitlements")
        #expect(appEntitlements["com.apple.security.cs.disable-library-validation"] as? Bool == true)
        #expect(helperEntitlements["com.apple.security.cs.disable-library-validation"] as? Bool == true)
    }

    private func source(_ relativePath: String) throws -> String {
        try String(contentsOf: repositoryRoot.appendingPathComponent(relativePath), encoding: .utf8)
    }

    private func plist(_ relativePath: String) throws -> [String: Any] {
        let data = try Data(contentsOf: repositoryRoot.appendingPathComponent(relativePath))
        return try #require(
            PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
        )
    }

    private func runZsh(arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = arguments
        process.currentDirectoryURL = repositoryRoot
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }
}
