import Foundation
import Testing

@Suite("Distribution and packaging script contracts", .serialized)
struct DistributionScriptContractTests {

    private var repositoryRoot: URL {
#if SWIFT_PACKAGE
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
#else
        Bundle(for: DistributionToolingBundleAnchor.self)
            .resourceURL!
            .appendingPathComponent("ReleaseToolingFixtures")
#endif
    }

    // MARK: - Script Syntax Contracts

    @Test("existing production distribution scripts parse as valid zsh")
    func coreDistributionScriptsParse() throws {
        let coreScripts = [
            "Scripts/distribution-config.zsh",
            "Scripts/build-app.sh",
            "Scripts/build-installer.sh",
            "Scripts/build-local-helper-installer.sh",
            "Scripts/generate-appcast.sh",
            "Scripts/notarize-installer.sh",
            "Scripts/release-security.sh",
            "Scripts/uninstall.sh",
            "Scripts/product-migration.zsh",
            "Scripts/installed-product.zsh",
            "Scripts/launch-latest-debug.command",
            "Scripts/launch-installed-pxease.command",
        ]

        for relativePath in coreScripts {
            let scriptURL = repositoryRoot.appendingPathComponent(relativePath)
            #expect(FileManager.default.fileExists(atPath: scriptURL.path), "Script must exist: \(relativePath)")

            let result = try run(
                executable: URL(fileURLWithPath: "/bin/zsh"),
                arguments: ["-n", scriptURL.path]
            )
            #expect(result.status == 0, "Script \(relativePath) failed syntax validation: \(result.output)")
        }
    }

    @Test("new distribution scripts pass zsh syntax check and are executable")
    func newDistributionScriptsSyntaxContract() throws {
        let plannedScripts = [
            "Scripts/build-dmg.sh",
            "Scripts/generate-homebrew-cask.sh",
            "Scripts/setup-sparkle-keys.sh",
            "Scripts/publish-update.sh",
        ]

        for relativePath in plannedScripts {
            let scriptURL = repositoryRoot.appendingPathComponent(relativePath)
            #expect(FileManager.default.fileExists(atPath: scriptURL.path), "Script must exist: \(relativePath)")

            let result = try run(
                executable: URL(fileURLWithPath: "/bin/zsh"),
                arguments: ["-n", scriptURL.path]
            )
            #expect(result.status == 0, "Script \(relativePath) syntax error: \(result.output)")

            let isExecutable = FileManager.default.isExecutableFile(atPath: scriptURL.path)
            #expect(isExecutable, "Script \(relativePath) must be marked executable (+x)")
        }
    }

    // MARK: - Script Security & Trap Disciplines

    @Test("release packaging scripts declare exit traps and fail-closed options")
    func releaseScriptTrapAndSafetyDisciplines() throws {
        let securityCriticalScripts = [
            "Scripts/build-app.sh",
            "Scripts/build-installer.sh",
            "Scripts/build-local-helper-installer.sh",
            "Scripts/generate-appcast.sh",
            "Scripts/build-dmg.sh",
            "Scripts/generate-homebrew-cask.sh",
            "Scripts/setup-sparkle-keys.sh",
            "Scripts/publish-update.sh",
        ]

        for relativePath in securityCriticalScripts {
            let scriptURL = repositoryRoot.appendingPathComponent(relativePath)
            let source = try String(contentsOf: scriptURL, encoding: .utf8)

            let hasSafeOptions = source.contains("set -e") || source.contains("set -eu") || source.contains("setopt errexit")
            #expect(hasSafeOptions, "Script \(relativePath) must enable errexit (set -e)")

            let hasTrap = source.contains("trap ") && (source.contains("EXIT") || source.contains("INT"))
            #expect(hasTrap, "Script \(relativePath) must declare cleanup trap on EXIT/INT")
        }
    }

    // MARK: - Feature 7: Dual-Mode DMG Builder

    @Test("build-dmg.sh supports help, enforces release credentials, rejects missing pkg, and builds valid UDZO DMG")
    func dmgBuilderContracts() throws {
        let scriptURL = repositoryRoot.appendingPathComponent("Scripts/build-dmg.sh")

        // TC-T1-F07-01: --help
        let helpResult = try run(executable: scriptURL, arguments: ["--help"])
        #expect(helpResult.status == 0)
        #expect(helpResult.output.contains("--mode"))
        #expect(helpResult.output.contains("--pkg"))
        #expect(helpResult.output.contains("--output-dir"))

        // TC-T1-F07-05: Release mode rejection without Developer ID / TEAM_ID
        var cleanEnv = ProcessInfo.processInfo.environment
        cleanEnv.removeValue(forKey: "TEAM_ID")
        cleanEnv.removeValue(forKey: "SIGN_IDENTITY")
        cleanEnv.removeValue(forKey: "DEVELOPER_ID_APPLICATION")
        let releaseFail = try run(executable: scriptURL, arguments: ["--mode", "release"], environment: cleanEnv)
        #expect(releaseFail.status != 0)
        #expect(releaseFail.output.contains("Developer ID") || releaseFail.output.contains("TEAM_ID"))

        // TC-T2-F07-01: Non-existent input pkg path
        let missingPkg = try run(executable: scriptURL, arguments: ["--mode", "local", "--pkg", "/tmp/does-not-exist-\(UUID().uuidString).pkg"])
        #expect(missingPkg.status == 66)

        // TC-T1-F07-02, TC-T1-F07-03, TC-T1-F07-04, TC-T2-F07-02: Build DMG from path with spaces and inspect UDZO & mounted contents
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ipxease-dmg-test-\(UUID().uuidString)")
        let spaceDir = tempDir.appendingPathComponent("Test Space")
        let outDir = tempDir.appendingPathComponent("Output")
        try FileManager.default.createDirectory(at: spaceDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dummyPkg = spaceDir.appendingPathComponent("IPXease-1.0.0 (Beta).pkg")
        try Data("dummy-pkg-payload".utf8).write(to: dummyPkg)

        let buildResult = try run(
            executable: scriptURL,
            arguments: ["--mode", "local", "--pkg", dummyPkg.path, "--output-dir", outDir.path]
        )
        #expect(buildResult.status == 0, "DMG build failed: \(buildResult.output)")

        let dmgFiles = try FileManager.default.contentsOfDirectory(at: outDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "dmg" }
        let dmgURL = try #require(dmgFiles.first)
        let shaURL = URL(fileURLWithPath: dmgURL.path + ".sha256")
        #expect(FileManager.default.fileExists(atPath: shaURL.path))

        // Verify UDZO format
        let infoResult = try run(
            executable: URL(fileURLWithPath: "/usr/bin/hdiutil"),
            arguments: ["imageinfo", dmgURL.path]
        )
        #expect(infoResult.status == 0)
        #expect(infoResult.output.contains("Format: UDZO"))

        // Mount and inspect volume contents
        let mountPoint = tempDir.appendingPathComponent("mnt")
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let attachResult = try run(
            executable: URL(fileURLWithPath: "/usr/bin/hdiutil"),
            arguments: ["attach", "-nobrowse", "-readonly", "-mountpoint", mountPoint.path, dmgURL.path]
        )
        #expect(attachResult.status == 0, "Failed to mount DMG: \(attachResult.output)")
        defer {
            _ = try? run(executable: URL(fileURLWithPath: "/usr/bin/hdiutil"), arguments: ["detach", mountPoint.path, "-force"])
        }

        let mountedItems = try FileManager.default.contentsOfDirectory(atPath: mountPoint.path)
        #expect(mountedItems.contains("README.txt"))
        #expect(mountedItems.contains("Uninstall IPXease.command"))
        let uninstaller = mountPoint.appendingPathComponent("Uninstall IPXease.command")
        let reviewed = try Data(contentsOf: repositoryRoot.appendingPathComponent("Scripts/uninstall.sh"))
        #expect(try Data(contentsOf: uninstaller) == reviewed)
        #expect(FileManager.default.isExecutableFile(atPath: uninstaller.path))
        let pkgName = try #require(mountedItems.first { $0.hasPrefix("IPXease-") && $0.hasSuffix(".pkg") })
        let mountedPackage = try Data(contentsOf: mountPoint.appendingPathComponent(pkgName))
        #expect(mountedPackage == Data("dummy-pkg-payload".utf8))
        #expect(!mountedItems.contains("expanded"))
    }

    // MARK: - Feature 8: Production Homebrew Cask Pipeline

    private var distributionMetadata: [String: String] {
        [
            "PATH": "/usr/bin:/bin",
            "SPARKLE_FEED_URL": "https://updates.example.invalid/appcast.xml",
            "DOWNLOAD_URL_PREFIX": "https://downloads.example.invalid/releases/1/",
            "CASK_HOMEPAGE_URL": "https://example.invalid/",
        ]
    }

    @Test("Cask verification cannot reuse an old digest, omit the DMG or accept mismatched metadata")
    func caskRejectsInvalidArtifacts() throws {
        let script = repositoryRoot.appendingPathComponent("Scripts/generate-homebrew-cask.sh")
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let output = root.appendingPathComponent("ipxease.rb")
        let oldCask = Data("  sha256 \"\(String(repeating: "a", count: 64))\"\n".utf8)
        try oldCask.write(to: output)
        let dmg = root.appendingPathComponent("IPXease-1.0.0-142.dmg")
        try Data("dummy-dmg".utf8).write(to: dmg)
        let args = ["--output", output.path, "--version", "1.0.0", "--build", "142"]
        for invalid in [
            [], ["--sha256", ""], ["--sha256", String(repeating: "z", count: 64)],
            ["--sha256", String(repeating: "0", count: 64)],
            ["--sha256", String(repeating: "a", count: 64), "--verify"],
            ["--version", "1.0.0#{bad}", "--dmg-path", dmg.path],
            ["--build", "../142", "--dmg-path", dmg.path],
        ] {
            let result = try run(executable: script, arguments: args + invalid, environment: distributionMetadata)
            #expect(result.status == 64, "Unexpected response for \(invalid): \(result.output)")
        }
        let mismatch = try run(
            executable: script,
            arguments: args + ["--verify", "--dmg-path", dmg.path, "--sha256", String(repeating: "b", count: 64)],
            environment: distributionMetadata
        )
        #expect(mismatch.status == 65)
        #expect(mismatch.output.contains("SHA-256 mismatch"))
        #expect(try Data(contentsOf: output) == oldCask)
    }

    @Test("Generated Homebrew Cask passes Ruby syntax checks and uses explicit release metadata")
    func homebrewCaskContract() throws {
        // Generator CLI checks (F08 T1 & T2)
        let genScript = repositoryRoot.appendingPathComponent("Scripts/generate-homebrew-cask.sh")
        let helpRes = try run(executable: genScript, arguments: ["--help"])
        #expect(helpRes.status == 0)
        #expect(helpRes.output.contains("--version"))
        #expect(helpRes.output.contains("--sha256"))
        #expect(helpRes.output.contains("--verify"))

        let tempDir = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let tempCask = tempDir.appendingPathComponent("ipxease.rb")
        let dmg = tempDir.appendingPathComponent("IPXease-1.0.0-rc.1-142.dmg")
        try Data("dummy-dmg".utf8).write(to: dmg)
        let validSha = "c82f9d964d652829240cea1e535764c7863508189d3b680a3a71094b57dec735"
        let generated = try run(
            executable: genScript,
            arguments: ["--version", "1.0.0-rc.1", "--build", "142", "--dmg-path", dmg.path,
                        "--sha256", validSha, "--output", tempCask.path, "--verify"],
            environment: distributionMetadata
        )
        try #require(generated.status == 0, "Cask generation failed: \(generated.output)")
        let generatedText = try String(contentsOf: tempCask, encoding: .utf8)
        #expect(generatedText.contains("version \"1.0.0-rc.1,142\""))
        #expect(generatedText.contains("sha256 \"\(validSha)\""))
        #expect(generatedText.contains("https://downloads.example.invalid/releases/1/IPXease-"))
        #expect(generatedText.contains("https://updates.example.invalid/appcast.xml"))
        #expect(generatedText.contains("https://example.invalid/"))
        #expect(!generatedText.contains("local-helper.component"))
        #expect(!generatedText.contains("peer-pair.plist"))
        #expect(!generatedText.contains("Application Support"))
        let result = try run(
            executable: URL(fileURLWithPath: "/usr/bin/ruby"),
            arguments: ["-c", tempCask.path]
        )
        #expect(result.status == 0, "Cask Ruby syntax error: \(result.output)")
        #expect(result.output.contains("Syntax OK"))

        #expect(generatedText.contains("cask \"ipxease\""))
        #expect(generatedText.contains("pkg \"IPXease-#{version.csv.first}-#{version.csv.second}.pkg\""))
        #expect(generatedText.contains("strategy :sparkle"))
        #expect(generatedText.contains("depends_on macos: \">= :tahoe\""))
        #expect(generatedText.contains("uninstall"))
        #expect(generatedText.contains("dev.pxestudio.daemon"))
        #expect(generatedText.contains("zap trash:"))
    }

    // MARK: - Feature 9: Sparkle 2 Key Bootstrap & Feed Wiring

    @Test("Sparkle setup cannot initialize implicitly or replace a pinned key when the private key is missing")
    func keySetupRejectsImplicitWrites() throws {
        let script = repositoryRoot.appendingPathComponent("Scripts/setup-sparkle-keys.sh")
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let yml = root.appendingPathComponent("project.yml")
        let project = """
        PXE_STUDIO_SPARKLE_FEED_URL: ""
        PXE_STUDIO_SPARKLE_PUBLIC_ED_KEY: "\(Data(repeating: 1, count: 32).base64EncodedString())"
        """
        try project.write(to: yml, atomically: true, encoding: .utf8)
        let key = root.appendingPathComponent("missing.key")
        let args = ["--project-yml", yml.path, "--key-file", key.path, "--no-xcodegen"]
        var env = distributionMetadata
        env["HOME"] = root.path
        for (action, status) in [([], 64), (["--check", "--force"], 64), (["--check"], 65), (["--check-or-init"], 65)] {
            let result = try run(executable: script, arguments: args + action, environment: env)
            #expect(result.status == status)
        }
        #expect(!FileManager.default.fileExists(atPath: key.path))
        #expect(try String(contentsOf: yml, encoding: .utf8) == project)
    }

    @Test("setup-sparkle-keys.sh enforces 0600 permissions, protects existing keys, rejects corrupted keys, and configures project.yml")
    func sparkleKeySetupContracts() throws {
        let scriptURL = repositoryRoot.appendingPathComponent("Scripts/setup-sparkle-keys.sh")
        let helpRes = try run(executable: scriptURL, arguments: ["--help"])
        #expect(helpRes.status == 0)
        #expect(helpRes.output.contains("--check-or-init"))

        let tempDir = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tempKey = tempDir.appendingPathComponent("sparkle_ed25519_private.key")
        let tempProjectYml = tempDir.appendingPathComponent("project.yml")
        try """
        settings:
          base:
            PXE_STUDIO_SPARKLE_FEED_URL: ""
            PXE_STUDIO_SPARKLE_PUBLIC_ED_KEY: ""
        """.write(to: tempProjectYml, atomically: true, encoding: .utf8)

        let setup = ["--check-or-init", "--project-yml", tempProjectYml.path, "--no-xcodegen",
                     "--feed-url", "https://updates.example.invalid/appcast.xml"]

        // Generate fresh key
        let genRes = try run(
            executable: scriptURL,
            arguments: setup + ["--key-file", tempKey.path]
        )
        #expect(genRes.status == 0, "Key generation failed: \(genRes.output)")

        // Check 0600 permissions
        let attrs = try FileManager.default.attributesOfItem(atPath: tempKey.path)
        let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
        #expect(perms == 0o600)

        // Preserve existing key when re-run without --force
        let firstKeyContent = try String(contentsOf: tempKey, encoding: .utf8)
        let secondRes = try run(
            executable: scriptURL,
            arguments: setup + ["--key-file", tempKey.path]
        )
        #expect(secondRes.status == 0)
        let secondKeyContent = try String(contentsOf: tempKey, encoding: .utf8)
        #expect(firstKeyContent == secondKeyContent)

        // Reject truncated/corrupted key when run without --force
        let badKey = tempDir.appendingPathComponent("corrupted.key")
        try Data("short-key".utf8).write(to: badKey)
        let badRes = try run(
            executable: scriptURL,
            arguments: setup + ["--key-file", badKey.path]
        )
        #expect(badRes.status != 0)

        let configured = try String(contentsOf: tempProjectYml, encoding: .utf8)
        #expect(configured.contains("PXE_STUDIO_SPARKLE_FEED_URL: \"https://updates.example.invalid/appcast.xml\""))
        let check = try run(
            executable: scriptURL,
            arguments: ["--check", "--key-file", tempKey.path, "--project-yml", tempProjectYml.path],
            environment: ["HOME": tempDir.path, "PATH": "/usr/bin:/bin"]
        )
        #expect(check.status == 0)
        let publicKey = check.output.trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(Data(base64Encoded: publicKey)?.count == 32)
        #expect(configured.contains("PXE_STUDIO_SPARKLE_PUBLIC_ED_KEY: \"\(publicKey)\""))
        let badImport = try run(
            executable: scriptURL,
            arguments: ["--import", badKey.path, "--force", "--key-file", tempKey.path,
                        "--project-yml", tempProjectYml.path, "--feed-url", "https://updates.example.invalid/appcast.xml"]
        )
        #expect(badImport.status == 65)
        #expect(try String(contentsOf: tempProjectYml, encoding: .utf8) == configured)
        #expect(try String(contentsOf: tempKey, encoding: .utf8) == firstKeyContent)
    }

    // MARK: - Feature 10: Unified One-Command Release Publisher

    @Test("Local and release dry runs only describe a plan, even beside a retired distribution directory")
    func publisherDryRunContracts() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let script = try copyPublisher(to: root)
        let retired = root.appendingPathComponent("retired")
        try FileManager.default.createDirectory(at: retired, withIntermediateDirectories: true)
        let yml = root.appendingPathComponent("project.yml")
        let original = try Data(contentsOf: yml)
        var env = distributionMetadata
        env["HOME"] = root.path
        env["WEBSITE_DIR"] = retired.path
        env["PATH"] = root.path // no git, gh, SwiftPM or build tools
        let help = try run(executable: script, arguments: ["--help"], environment: env)
        #expect(help.status == 0)
        #expect(help.output.contains("--mode"))
        #expect(help.output.contains("--dry-run"))
        #expect(help.output.contains("--publish-github"))
        #expect(!help.output.contains("--mirror-website"))

        let local = try run(executable: script, arguments: ["--dry-run"], environment: env)
        #expect(local.status == 0 && local.output.contains("[dry-run]"))
        #expect(local.output.contains("1.2.3 (45)"))
        let defaults = ["--mode", "release", "--dry-run"]
        #expect(try run(executable: script, arguments: defaults, environment: env).status == 64)
        env["MARKETING_VERSION"] = "1.2.5"
        #expect(try run(executable: script, arguments: defaults, environment: env).status == 64)
        env["BUILD_NUMBER"] = "47"
        let supplied = try run(executable: script, arguments: defaults, environment: env)
        #expect(supplied.status == 0 && supplied.output.contains("1.2.5 (47)"))
        let release = ["--mode", "release", "--version", "1.2.4", "--build", "46", "--dry-run"]
        let staged = try run(executable: script, arguments: release, environment: env)
        #expect(staged.status == 0 && staged.output.contains("1.2.4 (46)"))
        let remote = release + ["--publish-github"]
        #expect(try run(executable: script, arguments: remote, environment: env).status == 64)
        env["GITHUB_RELEASE_REPOSITORY"] = "fixture/repository"
        env["SPARKLE_FEED_URL"] = "https://github.com/fixture/repository/releases/latest/download/appcast.xml"
        env["DOWNLOAD_URL_PREFIX"] = "https://github.com/fixture/repository/releases/download/v1.2.4/"
        let published = try run(executable: script, arguments: remote, environment: env)
        #expect(published.status == 0 && published.output.contains("Would publish v1.2.4 to fixture/repository"))
        #expect(try Data(contentsOf: yml) == original)
        let entries = try FileManager.default.subpathsOfDirectory(atPath: root.path).sorted()
        #expect(entries == ["Scripts", "Scripts/distribution-config.zsh", "Scripts/publish-update.sh", "project.yml", "retired"])
    }

    @Test("Publisher blocks local publication, retired flags, invalid metadata and ambiguous release destinations")
    func publisherRefusesUnsafeInputs() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let script = try copyPublisher(to: root)
        var env = ["HOME": root.path, "PATH": root.path]
        for args in [
            ["--mode", "local", "--publish-github"], ["--dry-run", "--publish-github"],
            ["--mirror-website"], ["--website-dir", root.path], ["--mode", "release", "--dry-run"],
            ["--dry-run", "--version", "../1.2.3"], ["--dry-run", "--build", "0"],
        ] {
            let result = try run(executable: script, arguments: args, environment: env)
            #expect(result.status == 64, "Unexpected response for \(args): \(result.output)")
        }
        env.merge(distributionMetadata) { existing, _ in existing }
        env["GITHUB_RELEASE_REPOSITORY"] = "fixture/repository"
        let release = ["--mode", "release", "--version", "1.0.0", "--build", "47", "--dry-run"]
        #expect(try run(executable: script, arguments: release + ["--publish-github"], environment: env).status == 64)
        env["SPARKLE_FEED_URL"] = "https://untrusted:do-not-print@example.invalid/appcast.xml"
        let invalid = try run(executable: script, arguments: release, environment: env)
        #expect(invalid.status == 64)
        #expect(!invalid.output.contains("do-not-print"))
    }

    @Test("A failed paired installer build cannot fall back to stale packages or synthesize an app")
    func localInstallerFailureStopsPublisher() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let script = try copyPublisher(to: root)
        let builder = "Scripts/build-dmg.sh"
        try FileManager.default.copyItem(at: repositoryRoot.appendingPathComponent(builder), to: root.appendingPathComponent(builder))
        let helper = root.appendingPathComponent("Scripts/build-local-helper-installer.sh")
        try """
        #!/bin/zsh
        echo "$MARKETING_VERSION/$BUILD_NUMBER"
        exit 85
        """.write(to: helper, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)
        let stale = root.appendingPathComponent("dist/installers/IPXease-1.2.3-45-old.pkg")
        try FileManager.default.createDirectory(at: stale.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("old".utf8).write(to: stale)
        let result = try run(
            executable: script, arguments: ["--mode", "local", "--version", "1.2.4", "--build", "46"],
            environment: ["HOME": root.path, "PATH": root.path]
        )
        #expect(result.status == 85 && result.output.contains("1.2.4/46"))
        #expect(try Data(contentsOf: stale) == Data("old".utf8))
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("dist/IPXease.app").path))
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("dist/releases").path))
    }

    // MARK: - Helpers

    private func temporaryDirectory() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("IPXease test \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func copyPublisher(to root: URL) throws -> URL {
        let scripts = root.appendingPathComponent("Scripts")
        try FileManager.default.createDirectory(at: scripts, withIntermediateDirectories: true)
        for name in ["publish-update.sh", "distribution-config.zsh"] {
            try FileManager.default.copyItem(
                at: repositoryRoot.appendingPathComponent("Scripts/\(name)"),
                to: scripts.appendingPathComponent(name)
            )
        }
        try "MARKETING_VERSION: 1.2.3\nCURRENT_PROJECT_VERSION: 45\n"
            .write(to: root.appendingPathComponent("project.yml"), atomically: true, encoding: .utf8)
        return scripts.appendingPathComponent("publish-update.sh")
    }

    private func run(
        executable: URL,
        arguments: [String],
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws -> (status: Int32, output: String) {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe
        process.environment = environment
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}

private final class DistributionToolingBundleAnchor: NSObject {}
