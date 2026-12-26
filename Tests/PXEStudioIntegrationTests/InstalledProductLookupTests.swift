import Darwin
import Foundation
import Testing

@Suite("Installed product compatibility lookup", .serialized)
struct InstalledProductLookupTests {
    @Test("modern path is preferred; an exact registered legacy helper selects its peer")
    func choosesAuthenticatedPeer() throws {
        let modern = try lookupFixture()
        #expect(modern.status == 0, Comment(rawValue: modern.output))
        #expect(modern.output.contains("selected:\(modern.modernPath)"))
        let legacy = try lookupFixture(job: "legacy", pair: "legacy")
        #expect(legacy.status == 0, Comment(rawValue: legacy.output))
        #expect(legacy.output.contains("selected:\(legacy.legacyPath)"))
        let previousOnly = try lookupFixture(modernExists: false, pair: "legacy")
        #expect(previousOnly.status == 0, Comment(rawValue: previousOnly.output))
        #expect(previousOnly.output.contains("selected:\(previousOnly.legacyPath)"))
    }

    @Test("invalid modern metadata cannot fall back to an unrelated previous app")
    func refusesInvalidModernBundle() throws {
        let result = try lookupFixture(modernIdentifier: "dev.other.app")
        #expect(result.status == 65, Comment(rawValue: result.output))
        #expect(!result.output.contains("selected:"))
    }

    @Test("lookalike helper paths and unavailable launchd observations fail closed", arguments: ["foreign", "query-error"])
    func refusesUntrustedJob(job: String) throws {
        let result = try lookupFixture(job: job)
        #expect(result.status == 65, Comment(rawValue: result.output))
        #expect(!result.output.contains("selected:"))
    }

    @Test("private lookup requires both exact architecture hashes", arguments: ["wrong-app", "wrong-helper", "missing-architecture", "extra-architecture"])
    func refusesInvalidPair(pair: String) throws {
        let result = try lookupFixture(pair: pair)
        #expect(result.status == 65, Comment(rawValue: result.output))
        #expect(!result.output.contains("selected:"))
    }

    @Test("public lookup accepts a matching Developer ID team and rejects a different helper team")
    func validatesDistributionTeam() throws {
        let sameTeam = try lookupFixture(pair: "none")
        #expect(sameTeam.status == 0, Comment(rawValue: sameTeam.output))
        let otherTeam = try lookupFixture(pair: "none", helperTeam: "OTHER12345")
        #expect(otherTeam.status == 65, Comment(rawValue: otherTeam.output))
        #expect(!otherTeam.output.contains("selected:"))
    }

    @Test("standard Applications root:admin775 is accepted without weakening bundle checks")
    func applicationsParentPolicy() throws {
        let standard = try lookupFixture(parentMode: "775")
        #expect(standard.status == 0, Comment(rawValue: standard.output))
        for fixture in [
            (mode: "777", owner: "root", group: "80"),
            (mode: "775", owner: "operator", group: "80"),
            (mode: "775", owner: "root", group: "20"),
        ] {
            let rejected = try lookupFixture(parentMode: fixture.mode, parentOwner: fixture.owner, parentGroup: fixture.group)
            #expect(rejected.status == 65, Comment(rawValue: rejected.output))
            #expect(!rejected.output.contains("selected:"))
        }
    }

    @Test("mutable framework ACLs and signature failures prevent launch selection")
    func rejectsMutableOrUnsignedBundle() throws {
        let acl = try lookupFixture(mutableBundleACL: true)
        #expect(acl.status == 65, Comment(rawValue: acl.output))
        let signature = try lookupFixture(signatureStatus: 37)
        #expect(signature.status == 65, Comment(rawValue: signature.output))
        #expect(!signature.output.contains("selected:"))
    }

    @Test("internal framework links work; external and dangling links prevent peer selection")
    func validatesSealedLinks() throws {
        let internalLink = try lookupFixture(bundleLink: "internal")
        #expect(internalLink.status == 0, Comment(rawValue: internalLink.output))
        for link in ["external", "dangling"] {
            let result = try lookupFixture(bundleLink: link)
            #expect(result.status == 65, Comment(rawValue: result.output))
            #expect(!result.output.contains("selected:"))
        }
    }

    private func lookupFixture(
        modernExists: Bool = true,
        modernIdentifier: String = "dev.pxestudio.app",
        job: String = "none",
        pair: String = "modern",
        helperTeam: String = "ABCDE12345",
        parentMode: String = "775",
        parentOwner: String = "root",
        parentGroup: String = "80",
        mutableBundleACL: Bool = false,
        signatureStatus: Int = 0,
        bundleLink: String = "none"
    ) throws -> (status: Int32, output: String, modernPath: String, legacyPath: String) {
#if SWIFT_PACKAGE
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
#else
        let repository = try #require(Bundle(for: InstalledProductLookupBundleAnchor.self).resourceURL).appendingPathComponent("ReleaseToolingFixtures")
#endif
        let fixture = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches", isDirectory: true)
            .appendingPathComponent("IPXease-installed-lookup-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: fixture) }
        let applications = fixture.appendingPathComponent("Applications", isDirectory: true)
        let library = fixture.appendingPathComponent("Library", isDirectory: true)
        let pairRoot = library.appendingPathComponent("Application Support/PXEase", isDirectory: true)
        try FileManager.default.createDirectory(at: pairRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: applications, withIntermediateDirectories: true)
        let modern = applications.appendingPathComponent("IPXease.app", isDirectory: true)
        let previous = applications.appendingPathComponent("PXE Studio.app", isDirectory: true)
        for (app, executable, identifier) in [(modern, "IPXease", modernIdentifier), (previous, "PXE Studio", "dev.pxestudio.app")] {
            if app == modern && !modernExists { continue }
            let contents = app.appendingPathComponent("Contents", isDirectory: true)
            try FileManager.default.createDirectory(at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: contents.appendingPathComponent("Library/LaunchServices"), withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": identifier, "CFBundleExecutable": executable], format: .xml, options: 0)
                .write(to: contents.appendingPathComponent("Info.plist"))
            let binary = contents.appendingPathComponent("MacOS/\(executable)")
            try Data("fixture".utf8).write(to: binary)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
            let helper = contents.appendingPathComponent("Library/LaunchServices/PXEStudioDaemon")
            try Data("fixture".utf8).write(to: helper)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
        }
        if bundleLink != "none" {
            let frameworkRoot = modern.appendingPathComponent("Contents/Frameworks", isDirectory: true)
            try FileManager.default.createDirectory(at: frameworkRoot, withIntermediateDirectories: true)
            let outside = fixture.appendingPathComponent("outside-target")
            if bundleLink == "external" { try Data("unowned".utf8).write(to: outside) }
            let target = bundleLink == "internal" ? "../MacOS" : outside.path
            try FileManager.default.createSymbolicLink(atPath: frameworkRoot.appendingPathComponent("Current").path, withDestinationPath: target)
        }
        let appHash = String(repeating: pair == "legacy" ? "c" : "a", count: 40)
        let helperHash = String(repeating: pair == "legacy" ? "d" : "b", count: 40)
        if pair != "none" {
            var appHashes = ["arm64": appHash, "x86_64": appHash]
            var helperHashes = ["arm64": helperHash, "x86_64": helperHash]
            if pair == "wrong-app" { appHashes["arm64"] = String(repeating: "e", count: 40) }
            if pair == "wrong-helper" { helperHashes["x86_64"] = String(repeating: "e", count: 40) }
            if pair == "missing-architecture" { appHashes.removeValue(forKey: "x86_64") }
            if pair == "extra-architecture" { appHashes["armv7"] = appHash }
            try PropertyListSerialization.data(fromPropertyList: [
                "schemaVersion": 2, "applicationIdentifier": "dev.pxestudio.app", "helperIdentifier": "dev.pxestudio.daemon",
                "applicationCDHashesByArchitecture": appHashes, "helperCDHashesByArchitecture": helperHashes,
            ], format: .xml, options: 0).write(to: pairRoot.appendingPathComponent("peer-pair.plist"))
        }
        let source = try String(contentsOf: repository.appendingPathComponent("Scripts/installed-product.zsh"), encoding: .utf8)
            .replacingOccurrences(of: "/Applications", with: applications.path)
            .replacingOccurrences(of: #"local pair_root="/Library/Application Support/PXEase""#, with: "local pair_root=\"\(pairRoot.path)\"")
            .replacingOccurrences(of: "ipxease_protected_directory /Library ||", with: "ipxease_protected_directory \"\(library.path)\" ||")
            .replacingOccurrences(of: "ipxease_protected_directory '/Library/Application Support'", with: "ipxease_protected_directory \"\(library.appendingPathComponent("Application Support").path)\"")
        let stubs = #"""
        /bin/launchctl() {
            case "$IPXEASE_TEST_JOB" in
                none) print -u2 -- 'Could not find service "dev.pxestudio.daemon" in domain for system'; return 113 ;;
                query-error) print -u2 -- 'launchd query unavailable'; return 77 ;;
                legacy) print -r -- "    program = $IPXEASE_TEST_LEGACY/Contents/Library/LaunchServices/PXEStudioDaemon" ;;
                modern) print -r -- "    program = $IPXEASE_TEST_MODERN/Contents/Library/LaunchServices/PXEStudioDaemon" ;;
                foreign) print -r -- "    program = $IPXEASE_TEST_MODERN.backup/Contents/Library/LaunchServices/PXEStudioDaemon" ;;
            esac
        }
        /usr/bin/stat() {
            local target="${@[-1]}" requested="$2" owner=root mode=644
            [[ -d "$target" ]] && mode=755
            if [[ "$target" == "$IPXEASE_TEST_APPLICATIONS" ]]; then
                owner="$IPXEASE_TEST_PARENT_OWNER"; mode="$IPXEASE_TEST_PARENT_MODE"
            fi
            case "$requested" in
                %Su) print -r -- "$owner" ;;
                %u) [[ "$owner" == root ]] && print 0 || print 501 ;;
                %g) print -r -- "$IPXEASE_TEST_PARENT_GROUP" ;;
                %Lp) print -r -- "$mode" ;;
                %l) print 1 ;;
                *) return 97 ;;
            esac
        }
        /bin/ls() { print -- 'drwxr-xr-x root wheel protected'; }
        /usr/bin/find() {
            if [[ " $* " == *' -type l -print0 '* ]]; then
                command /usr/bin/find "$@"
                return
            fi
            if [[ " $* " == *' -exec '* && "$IPXEASE_TEST_MUTABLE_ACL" == 1 ]]; then
                print -- 'drwxr-xr-x root wheel framework'
                print -- ' 0: user:operator allow write,delete'
            fi
            return 0
        }
        /usr/bin/codesign() {
            if [[ "$1" == --verify ]]; then return "$IPXEASE_TEST_SIGNATURE_STATUS"; fi
            local target="${@[-1]}" identifier=dev.pxestudio.app hash=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa team=ABCDE12345
            [[ "$target" == "$IPXEASE_TEST_LEGACY"* ]] && hash=cccccccccccccccccccccccccccccccccccccccc
            if [[ "$target" == */PXEStudioDaemon ]]; then
                identifier=dev.pxestudio.daemon; hash=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb; team="$IPXEASE_TEST_HELPER_TEAM"
                [[ "$target" == "$IPXEASE_TEST_LEGACY"* ]] && hash=dddddddddddddddddddddddddddddddddddddddd
            fi
            print -r -- "Identifier=$identifier"
            print -r -- 'Authority=Developer ID Application: Fixture'
            print -r -- "TeamIdentifier=$team"
            print -r -- "CDHash=$hash"
        }
        """#
        let script = fixture.appendingPathComponent("lookup.zsh")
        try ("set -euo pipefail\ntrap '' TTOU TTIN TSTP\n" + stubs + "\n" + source + "\nipxease_select_installed_app\nprint -r -- \"selected:$REPLY\"\n")
            .write(to: script, atomically: true, encoding: .utf8)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = [script.path]
        var environment = ProcessInfo.processInfo.environment
        environment["IPXEASE_TEST_JOB"] = job
        environment["IPXEASE_TEST_MODERN"] = modern.path
        environment["IPXEASE_TEST_LEGACY"] = previous.path
        environment["IPXEASE_TEST_APPLICATIONS"] = applications.path
        environment["IPXEASE_TEST_PARENT_MODE"] = parentMode
        environment["IPXEASE_TEST_PARENT_OWNER"] = parentOwner
        environment["IPXEASE_TEST_PARENT_GROUP"] = parentGroup
        environment["IPXEASE_TEST_HELPER_TEAM"] = helperTeam
        environment["IPXEASE_TEST_MUTABLE_ACL"] = mutableBundleACL ? "1" : "0"
        environment["IPXEASE_TEST_SIGNATURE_STATUS"] = String(signatureStatus)
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let deadline = Date().addingTimeInterval(15)
        while process.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
        if process.isRunning {
            process.terminate()
            Thread.sleep(forTimeInterval: 0.05)
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), modern.path, previous.path)
    }
}

private final class InstalledProductLookupBundleAnchor {}
