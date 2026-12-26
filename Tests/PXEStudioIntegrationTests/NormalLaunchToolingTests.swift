import Foundation
import Testing

@Suite("Normal installed application launch")
struct NormalLaunchToolingTests {
    @Test("normal run opens the current installed app once without qualification")
    func opensInstalledApp() throws {
        let result = try launchFixture()
        #expect(result.status == 0, Comment(rawValue: result.output))
        #expect(result.trace == "receipt\nopen-argc:1\nopen-app:\(result.appPath)\n")
        #expect(!result.output.contains("Installing"))
        #expect(!result.output.contains("qualification transaction"))
    }

    @Test("a missing helper receipt still opens the app and explains helper availability")
    func missingReceiptIsVisible() throws {
        let result = try launchFixture(receiptStatus: 1)
        #expect(result.status == 0, Comment(rawValue: result.output))
        #expect(result.output.contains("local-helper package receipt was not found"))
        #expect(result.output.contains("helper state may report unavailable"))
        #expect(result.trace.contains("open-argc:1"))
    }

    @Test("a missing app fails with installation guidance without waiting for input")
    func missingAppFailsWithoutOpening() throws {
        let result = try launchFixture(appExists: false)
        #expect(result.status == 1, Comment(rawValue: result.output))
        #expect(result.output.contains("macOS Installer"))
        #expect(result.output.contains("launch-latest-debug.command"))
        #expect(!result.output.contains("Press any key"))
        #expect(result.trace.isEmpty)
    }

    @Test("normal run forwards help and rejects unexpected qualification arguments")
    func handlesArgumentsWithoutOpening() throws {
        let help = try launchFixture(arguments: ["--help"])
        #expect(help.status == 0, Comment(rawValue: help.output))
        #expect(help.output.contains("No sudo is needed"))
        #expect(help.trace.isEmpty)

        let unexpected = try launchFixture(arguments: ["--capture"])
        #expect(unexpected.status == 64, Comment(rawValue: unexpected.output))
        #expect(unexpected.output.contains("takes no arguments"))
        #expect(unexpected.trace.isEmpty)
    }

    @Test("a LaunchServices failure is returned to the caller")
    func openingFailureIsNotHidden() throws {
        let result = try launchFixture(openStatus: 23)
        #expect(result.status == 23)
        #expect(result.trace.contains("open-argc:1"))
    }

    private func launchFixture(
        appExists: Bool = true,
        receiptStatus: Int = 0,
        openStatus: Int = 0,
        arguments: [String] = []
    ) throws -> (status: Int32, output: String, trace: String, appPath: String) {
#if SWIFT_PACKAGE
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
#else
        let repository = try #require(Bundle(for: NormalLaunchToolingBundleAnchor.self).resourceURL)
            .appendingPathComponent("ReleaseToolingFixtures")
#endif
        let fixture = FileManager.default.temporaryDirectory
            .appendingPathComponent("PXEase-normal-launch-\(UUID().uuidString)", isDirectory: true)
        let scripts = fixture.appendingPathComponent("Scripts", isDirectory: true)
        try FileManager.default.createDirectory(at: scripts, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: fixture) }

        let app = fixture.appendingPathComponent("IPXease.app", isDirectory: true)
        if appExists {
            try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        }
        let runner = scripts.appendingPathComponent("run.sh")
        try Data(contentsOf: repository.appendingPathComponent("Scripts/run.sh"))
            .write(to: runner, options: .atomic)
        let launcherSource = try String(
            contentsOf: repository.appendingPathComponent("Scripts/launch-installed-pxease.command"),
            encoding: .utf8
        )
        // Keep launcher behavior separate from the paired lookup policy, which
        // InstalledProductLookupTests exercises with isolated OS observations.
        // Neither suite opens a GUI or changes a real helper or installation.
        let isolatedLauncher = launcherSource
        try #"""
        ipxease_select_installed_app() {
            if [[ ! -d "$PXEASE_TEST_APP_PATH" ]]; then return 66; fi
            REPLY="$PXEASE_TEST_APP_PATH"
        }
        """#.write(to: scripts.appendingPathComponent("installed-product.zsh"), atomically: true, encoding: .utf8)
        let commandStubs = #"""
        #!/bin/zsh
        /usr/sbin/pkgutil() {
            print -r -- receipt >> "$PXEASE_TEST_TRACE"
            return "$PXEASE_TEST_RECEIPT_STATUS"
        }
        /usr/bin/open() {
            print -r -- "open-argc:$#" >> "$PXEASE_TEST_TRACE"
            print -r -- "open-app:$1" >> "$PXEASE_TEST_TRACE"
            return "$PXEASE_TEST_OPEN_STATUS"
        }
        /usr/sbin/installer() {
            print -r -- forbidden-installer >> "$PXEASE_TEST_TRACE"
            return 97
        }

        """#
        let launcher = scripts.appendingPathComponent("launch-installed-pxease.command")
        try (commandStubs + "\n" + isolatedLauncher)
            .write(to: launcher, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: launcher.path)

        let traceURL = fixture.appendingPathComponent("commands.txt")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = [runner.path] + arguments
        var environment = ProcessInfo.processInfo.environment
        environment["PXEASE_TEST_TRACE"] = traceURL.path
        environment["PXEASE_TEST_APP_PATH"] = app.path
        environment["PXEASE_TEST_RECEIPT_STATUS"] = String(receiptStatus)
        environment["PXEASE_TEST_OPEN_STATUS"] = String(openStatus)
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let outputData = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let trace = (try? String(contentsOf: traceURL, encoding: .utf8)) ?? ""
        return (
            process.terminationStatus,
            String(decoding: outputData, as: UTF8.self),
            trace,
            app.path
        )
    }
}

private final class NormalLaunchToolingBundleAnchor {}
