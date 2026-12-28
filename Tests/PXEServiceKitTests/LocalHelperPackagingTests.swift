import Foundation
import Testing

@Suite("Local helper packaging contract")
struct LocalHelperPackagingTests {
    private var repositoryRoot: URL {
#if SWIFT_PACKAGE
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
#else
        Bundle(for: LocalHelperPackagingBundleAnchor.self)
            .resourceURL!
            .appendingPathComponent("SourceFixtures", isDirectory: true)
#endif
    }

    @Test("the local lane is parseable and isolated from Developer ID tooling")
    func localLaneIsExplicit() throws {
        let localBuild = try source("Scripts/build-local-helper-installer.sh")
        let localPostinstall = try source("Scripts/LocalInstaller/postinstall")
        let localComponents = try plistArray("Scripts/LocalInstaller/components.plist")
        let project = try source("project.yml")
        let localLegacyPlist = try plist("Resources/Helper/dev.pxestudio.daemon.local.plist")
        let releaseBuild = try source("Scripts/build-app.sh")
        let releaseInstaller = try source("Scripts/build-installer.sh")
        let uninstall = try source("Scripts/uninstall.sh")

        for script in [
            "Scripts/build-local-helper-installer.sh",
            "Scripts/LocalInstaller/postinstall",
            "Scripts/uninstall.sh",
        ] {
            let result = try runZsh(arguments: ["-n", script])
            #expect(result == 0, Comment(rawValue: script))
        }
        #expect(
            try runZsh(arguments: [
                "Scripts/build-local-helper-installer.sh", "unexpected-output-path",
            ]) == 64
        )

        #expect(localBuild.contains("CODE_SIGN_IDENTITY=-"))
        #expect(localBuild.contains("AD_HOC_CODE_SIGNING_ALLOWED=YES"))
        #expect(localBuild.contains("PXEStudioLocalAdHoc.entitlements"))
        #expect(localBuild.contains("PXEStudioDaemonLocalAdHoc.entitlements"))
        #expect(localBuild.contains("--noextattr"))
        #expect(localBuild.contains("peer-pair.plist"))
        #expect(localBuild.contains("applicationCDHashesByArchitecture.arm64"))
        #expect(localBuild.contains("applicationCDHashesByArchitecture.x86_64"))
        #expect(localBuild.contains("helperCDHashesByArchitecture.arm64"))
        #expect(localBuild.contains("helperCDHashesByArchitecture.x86_64"))
        #expect(localBuild.contains("--all-architectures"))
        #expect(localBuild.contains("--component-plist"))
        #expect(localBuild.contains("dev.pxestudio.daemon.local.plist"))
        #expect(localBuild.contains("Library/LaunchDaemons"))
        #expect(localBuild.contains("dev.pxestudio.local-helper.component"))
        #expect(localBuild.contains("MARKETING_VERSION=\"$marketing_version\" CURRENT_PROJECT_VERSION=\"$build_number\""))
        #expect(localBuild.contains("archived_marketing_version="))
        #expect(localBuild.contains("archived_build_number="))
        #expect(localBuild.contains("The local app identity does not match the requested package version."))
        #expect(localBuild.contains("This lane accepts no positional arguments"))
        #expect(localBuild.contains("set OUTPUT_ROOT for a custom destination"))
        #expect(localBuild.contains("git -C \"$project_root\" diff --quiet HEAD"))
        #expect(localBuild.contains("xcodegen changed the tracked project"))
        #expect(localBuild.contains("/usr/bin/xcode-select -p"))
        #expect(localBuild.contains("mktemp -d /private/tmp/pxease-local-helper.XXXXXX"))
        #expect(localBuild.contains("staging_identity="))
        #expect(localBuild.contains(#"-n "$staging_identity" && -d "$staging_root" && ! -L "$staging_root""#))
        #expect(localBuild.contains(#"-n "$package_publish_identity" && -d "$package_publish_root""#))
        #expect(localBuild.contains("Refusing to remove unverified local-helper staging path"))
        #expect(localBuild.contains("Refusing to remove unverified package publication staging"))
        #expect(!localBuild.contains("STAGING_ROOT"))
        #expect(!localBuild.contains("$output_root/.local-helper-build"))
        #expect(!localBuild.contains("DEVELOPER_DIR:-/Applications/Xcode-beta.app"))
        #expect(!releaseBuild.contains("PXEStudioLocalAdHoc"))
        #expect(releaseBuild.contains("/usr/bin/xcode-select -p"))
        #expect(!releaseBuild.contains("/Applications/Xcode-beta.app/Contents/Developer"))
        #expect(!releaseBuild.contains("disable-library-validation"))
        #expect(!releaseInstaller.contains("local-helper"))

        let payloadWritableStep = try #require(
            localBuild.range(of: "/usr/bin/find -P \"$payload_root\" ! -type l -exec /bin/chmod u+rwX {} +")
        )
        let packageBuildStep = try #require(localBuild.range(of: "/usr/bin/pkgbuild --root \"$payload_root\""))
        #expect(payloadWritableStep.lowerBound < packageBuildStep.lowerBound)
        #expect(localBuild.contains("--ownership recommended"))
        #expect(localBuild.contains("pkgbuild_raw_log=\"$output_root/pkgbuild-${timestamp}.raw.log\""))
        #expect(localBuild.contains("known_pkgbuild_permission_lines"))
        #expect(localBuild.contains("unexpected_pkgbuild_permission_lines"))
        #expect(localBuild.contains("pkgbuild: classified $known_pkgbuild_permission_lines non-fatal BOM AppleDouble com.apple.provenance write diagnostics"))
        #expect(localBuild.contains("pkgbuild emitted an unexpected permission diagnostic"))
        #expect(!localBuild.contains("/usr/bin/pkgbuild --root \"$payload_root\" --install-location / --ownership preserve"))

        let embeddedWritableStep = try #require(
            project.range(of: "/bin/chmod u+rwX \"$helper_dir\" \"$helper_dir/PXEStudioDaemon\" \"$helper_dir/PXEHTTPServer\"")
        )
        let embeddedAdHocSigning = try #require(
            project.range(of: "/usr/bin/codesign --force --sign - --timestamp=none --identifier dev.pxestudio.daemon")
        )
        #expect(embeddedWritableStep.lowerBound < embeddedAdHocSigning.lowerBound)
        #expect(!project.contains(
            "/usr/bin/codesign --force --sign - --timestamp=none --options runtime --identifier dev.pxestudio.daemon"
        ))

        #expect(localPostinstall.contains("pair_root=\"/Library/Application Support/PXEase\""))
        #expect(localPostinstall.contains("/usr/bin/codesign --verify --deep --strict"))
        #expect(localPostinstall.contains("Signature=adhoc"))
        #expect(localPostinstall.contains("TeamIdentifier=not set"))
        #expect(localPostinstall.contains("helper-help"))
        #expect(localPostinstall.contains("launchctl bootstrap system"))
        #expect(localPostinstall.contains("cleanup_after_postbootstrap_failure"))
        #expect(localPostinstall.contains("launch_mutation_attempted=true"))
        #expect(localPostinstall.contains("expected_legacy_program"))
        #expect(localPostinstall.contains("escaped_helper_identifier"))
        #expect(localPostinstall.contains("ProgramArguments.2"))
        #expect(localPostinstall.contains("validate_cdhash_dictionary_shape"))
        #expect(localPostinstall.contains("application_requirement="))
        #expect(localPostinstall.contains("helper_requirement="))
        #expect(localPostinstall.contains("--all-architectures -R="))
        #expect(localComponents.count == 1)
        let localAppComponent = try #require(localComponents.first as? [String: Any])
        #expect(localAppComponent["RootRelativeBundlePath"] as? String == "Applications/IPXease.app")
        #expect(localAppComponent["BundleIsRelocatable"] as? Bool == false)
        #expect(localAppComponent["BundleIsVersionChecked"] as? Bool == false)
        #expect(localAppComponent["BundleHasStrictIdentifier"] as? Bool == true)
        #expect(localAppComponent["BundleOverwriteAction"] as? String == "upgrade")
        #expect(localLegacyPlist["Label"] as? String == "dev.pxestudio.daemon")
        #expect((localLegacyPlist["ProgramArguments"] as? [String]) == [
            "/Applications/IPXease.app/Contents/Library/LaunchServices/PXEStudioDaemon",
            "--runner-only",
        ])
        #expect(uninstall.contains("local_pair_root=\"/Library/Application Support/PXEase\""))
        #expect(uninstall.contains("local_component_receipt=\"dev.pxestudio.local-helper.component\""))
        #expect(uninstall.contains("legacy_daemon_plist=\"$legacy_daemon_root/dev.pxestudio.daemon.plist\""))
        #expect(uninstall.contains("Removed: $legacy_daemon_plist"))

        let launchArgumentPreflight = try #require(
            uninstall.range(of: "plutil -extract ProgramArguments.1 raw")
        )
        let uninstallMutation = try #require(
            uninstall.range(of: "/bin/rm -rf -- \"$app_path\"")
        )
        let launchArgumentContract = uninstall[
            launchArgumentPreflight.lowerBound..<uninstallMutation.lowerBound
        ]
        #expect(launchArgumentContract.contains("\"--runner-only\""))
        #expect(launchArgumentContract.contains("ProgramArguments.2"))

        let preinstall = try source("Scripts/Installer/preinstall")
        #expect(preinstall.contains("dscl . -search /Groups GroupMembership"))
        #expect(!preinstall.contains("id -G \"$service_name\""))
        #expect(preinstall.contains("dsAttrTypeNative:\" key"))
        #expect(preinstall.contains("$2 == attribute"))
        #expect(preinstall.contains("require_offline_and_quiesce_runner"))
        #expect(preinstall.contains("launchctl bootout system"))
        #expect(preinstall.contains("Stop or repair IPXease before installation"))

        let appEntitlements = try plist("Resources/App/PXEStudioLocalAdHoc.entitlements")
        let helperEntitlements = try plist("Resources/Helper/PXEStudioDaemonLocalAdHoc.entitlements")
        #expect(appEntitlements["com.apple.security.cs.disable-library-validation"] as? Bool == true)
        #expect(helperEntitlements["com.apple.security.cs.disable-library-validation"] as? Bool == true)

        let pairValidation = try #require(localPostinstall.range(of: "application_arm64_hash=\""))
        let bootstrapMutation = try #require(localPostinstall.range(of: "launch_mutation_attempted=true"))
        #expect(pairValidation.lowerBound < bootstrapMutation.lowerBound)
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

    private func plistArray(_ relativePath: String) throws -> [Any] {
        let data = try Data(contentsOf: repositoryRoot.appendingPathComponent(relativePath))
        return try #require(
            PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [Any]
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

private final class LocalHelperPackagingBundleAnchor: NSObject {}
