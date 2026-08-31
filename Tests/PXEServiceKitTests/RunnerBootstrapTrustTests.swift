import CryptoKit
import Darwin
import Foundation
import Testing
@testable import PXEServiceKit

@_silgen_name("mbr_uid_to_uuid")
private func runnerBootstrapTestMbrUIDToUUID(
    _ userID: uid_t,
    _ generatedUUID: UnsafeMutablePointer<UInt8>
) -> Int32

@Suite("Runner bootstrap trust", .serialized)
struct RunnerBootstrapTrustTests {
    private struct Fixture {
        let root: URL
        let stateRoot: URL
        let binaryURL: URL
        let manifestURL: URL
    }

    @Test("narrow dnsmasq projection ignores absent or malformed unrelated components")
    func narrowProjectionIgnoresUnrelatedComponents() throws {
        let digest = String(repeating: "a", count: 64)
        let manifests = [
            """
            {
              "schemaVersion": 2,
              "components": {
                "dnsmasq": {
                  "version": "2.93",
                  "binaryPath": "dnsmasq",
                  "binarySHA256": "\(digest)"
                }
              }
            }
            """,
            """
            {
              "schemaVersion": 2,
              "components": {
                "dnsmasq": {
                  "version": "2.93",
                  "binaryPath": "dnsmasq",
                  "binarySHA256": "\(digest)"
                },
                "ipxe": "malformed and deliberately unrelated",
                "wimboot": 42,
                "windowsSMBCredentialBootstrap": null,
                "secureBoot": [false]
              }
            }
            """,
        ]

        for manifest in manifests {
            let projection = try RunnerDNSMasqManifestProjection.decode(
                Data(manifest.utf8)
            )
            #expect(projection.schemaVersion == 2)
            #expect(projection.dnsmasq.version == "2.93")
            #expect(projection.dnsmasq.binaryPath == "dnsmasq")
            #expect(projection.dnsmasq.binarySHA256 == digest)
        }
    }

    @Test("narrow dnsmasq projection rejects unknown and malformed dnsmasq fields")
    func narrowProjectionRejectsMalformedDNSMasq() {
        let digest = String(repeating: "a", count: 64)
        let invalidManifests = [
            """
            {"schemaVersion":2,"components":{"dnsmasq":{
              "version":"2.93","binaryPath":"dnsmasq",
              "binarySHA256":"\(digest)","unexpectedAuthority":true}}}
            """,
            """
            {"schemaVersion":2,"components":{"dnsmasq":{
              "version":"2.93","binaryPath":"dnsmasq","binarySHA256":7}}}
            """,
            """
            {"schemaVersion":2,"components":{"dnsmasq":{
              "version":"2.93","binaryPath":"dnsmasq","binarySHA256":"ABC"}}}
            """,
            """
            {"schemaVersion":2,"components":{"dnsmasq":{
              "version":"2.94","binaryPath":"dnsmasq",
              "binarySHA256":"\(digest)"}}}
            """,
        ]

        for manifest in invalidManifests {
            #expect(throws: ServiceError.self) {
                try RunnerDNSMasqManifestProjection.decode(Data(manifest.utf8))
            }
        }
    }

    @Test("co-tampered manifest and executable cannot replace independent seal authority")
    func coTamperedManifestAndExecutableAreRejected() async throws {
        let original = Data("trusted dnsmasq bytes".utf8)
        let fixture = try makeFixture(binary: original)
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let expectedSeal = try resourceSeal(at: fixture.root)

        let malicious = Data("co-tampered dnsmasq bytes".utf8)
        try malicious.write(to: fixture.binaryURL)
        guard chmod(fixture.binaryURL.path, mode_t(0o755)) == 0 else {
            throw POSIXError(.EACCES)
        }
        try writeManifest(
            at: fixture.manifestURL,
            binaryDigest: sha256(malicious)
        )

        let verifier = RunnerBundleResourceSealVerifier.testOnly { root in
            guard try resourceSeal(at: root) == expectedSeal else {
                throw ServiceError.invalidConfiguration(
                    "The injected independent resource seal rejected co-tampering."
                )
            }
        }
        let locator = testLocator(fixture: fixture, verifier: verifier)
        await #expect(throws: ServiceError.self) {
            _ = try await locator.installValidatedDNSMasq(in: fixture.stateRoot)
        }
        #expect(!FileManager.default.fileExists(
            atPath: fixture.stateRoot.appendingPathComponent("Executables").path
        ))
    }

    @Test("source replacement after no-follow open is rejected and never installed")
    func sourceReplacementAfterOpenIsRejected() async throws {
        let original = Data("retained original dnsmasq bytes".utf8)
        let replacement = Data("replacement dnsmasq bytes".utf8)
        let fixture = try makeFixture(binary: original)
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let retainedURL = fixture.root.appendingPathComponent("retained-dnsmasq")

        let context = RunnerBootstrapTrustContext.testOnly(
            resourceSealVerifier: .testOnly { _ in },
            stateRoot: fixture.stateRoot,
            sourceOpenedHook: {
                try FileManager.default.moveItem(
                    at: fixture.binaryURL,
                    to: retainedURL
                )
                try replacement.write(to: fixture.binaryURL)
                guard chmod(fixture.binaryURL.path, mode_t(0o755)) == 0 else {
                    throw POSIXError(.EACCES)
                }
            }
        )
        let locator = BundledComponentLocator(
            thirdPartyRoot: fixture.root,
            runnerBootstrapTrust: context
        )

        await #expect(throws: ServiceError.self) {
            _ = try await locator.installValidatedDNSMasq(in: fixture.stateRoot)
        }
        let executableDirectory = fixture.stateRoot.appendingPathComponent(
            "Executables",
            isDirectory: true
        )
        #expect(
            (try? FileManager.default.contentsOfDirectory(
                at: executableDirectory,
                includingPropertiesForKeys: nil
            ).isEmpty) != false
        )
    }

    @Test("retained bytes install once as a root-state analogue with mode 0500")
    func retainedBytesInstallAsSealedCopy() async throws {
        let original = Data("exact retained dnsmasq bytes".utf8)
        let fixture = try makeFixture(binary: original)
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let locator = testLocator(
            fixture: fixture,
            verifier: .testOnly { _ in }
        )

        let installed = try await locator.installValidatedDNSMasq(
            in: fixture.stateRoot
        )
        let second = try await locator.installValidatedDNSMasq(
            in: fixture.stateRoot
        )
        #expect(installed == second)
        #expect(installed != fixture.binaryURL)
        #expect(try Data(contentsOf: installed) == original)
        #expect(installed.lastPathComponent == "dnsmasq-\(sha256(original))")

        var metadata = stat()
        #expect(lstat(installed.path, &metadata) == 0)
        #expect(metadata.st_mode & S_IFMT == S_IFREG)
        #expect(metadata.st_mode & mode_t(0o7777) == mode_t(0o500))
        #expect(metadata.st_uid == geteuid())
        #expect(metadata.st_gid == getegid())
        #expect(metadata.st_nlink == 1)
        try rejectExtendedAccessControlList(at: installed)
    }

    @Test("runner state with an extended ACL fails closed before installation")
    func runnerStateACLIsRejected() async throws {
        let fixture = try makeFixture(binary: Data("dnsmasq".utf8))
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        try addReadACL(to: fixture.stateRoot)
        let locator = testLocator(
            fixture: fixture,
            verifier: .testOnly { _ in }
        )

        await #expect(throws: ServiceError.self) {
            _ = try await locator.installValidatedDNSMasq(in: fixture.stateRoot)
        }
    }

    @Test("an ALLOW ACL on a traversed runner ancestor fails closed")
    func runnerAncestorAllowACLIsRejected() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "pxe-runner-ancestor-acl-\(UUID().uuidString)",
            isDirectory: true
        )
        let ancestor = root.appendingPathComponent("Ancestor", isDirectory: true)
        let leaf = ancestor.appendingPathComponent("Leaf", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(
            at: leaf,
            withIntermediateDirectories: true
        )
        guard chmod(root.path, mode_t(0o700)) == 0,
              chmod(ancestor.path, mode_t(0o700)) == 0,
              chmod(leaf.path, mode_t(0o700)) == 0 else {
            throw POSIXError(.EACCES)
        }
        try addReadACL(to: ancestor)

        #expect(throws: ServiceError.self) {
            let descriptor = try RunnerSecureFilesystem.openProcessOwnedDirectory(
                at: leaf
            )
            Darwin.close(descriptor)
        }
    }

    @Test("an installed runner executable with an extended ACL fails closed")
    func installedExecutableACLIsRejected() async throws {
        let fixture = try makeFixture(binary: Data("dnsmasq".utf8))
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let locator = testLocator(
            fixture: fixture,
            verifier: .testOnly { _ in }
        )
        let installed = try await locator.installValidatedDNSMasq(
            in: fixture.stateRoot
        )
        try addReadACL(to: installed)

        await #expect(throws: ServiceError.self) {
            _ = try await locator.installValidatedDNSMasq(in: fixture.stateRoot)
        }
    }

    private func testLocator(
        fixture: Fixture,
        verifier: RunnerBundleResourceSealVerifier
    ) -> BundledComponentLocator {
        BundledComponentLocator(
            thirdPartyRoot: fixture.root,
            runnerBootstrapTrust: .testOnly(
                resourceSealVerifier: verifier,
                stateRoot: fixture.stateRoot
            )
        )
    }

    private func makeFixture(binary: Data) throws -> Fixture {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "pxe-runner-bootstrap-\(UUID().uuidString)",
                isDirectory: true
            )
        let stateRoot = root.appendingPathComponent("Runner", isDirectory: true)
        try FileManager.default.createDirectory(
            at: stateRoot,
            withIntermediateDirectories: true
        )
        guard chmod(root.path, mode_t(0o755)) == 0,
              chmod(stateRoot.path, mode_t(0o700)) == 0 else {
            throw POSIXError(.EACCES)
        }
        let binaryURL = root.appendingPathComponent("dnsmasq")
        try binary.write(to: binaryURL)
        guard chmod(binaryURL.path, mode_t(0o755)) == 0 else {
            throw POSIXError(.EACCES)
        }
        let manifestURL = root.appendingPathComponent("manifest.json")
        try writeManifest(at: manifestURL, binaryDigest: sha256(binary))
        return Fixture(
            root: root,
            stateRoot: stateRoot,
            binaryURL: binaryURL,
            manifestURL: manifestURL
        )
    }

    private func writeManifest(at url: URL, binaryDigest: String) throws {
        let value: [String: Any] = [
            "schemaVersion": 2,
            "components": [
                "dnsmasq": [
                    "version": "2.93",
                    "binaryPath": "dnsmasq",
                    "binarySHA256": binaryDigest,
                    "architectures": ["arm64", "x86_64"],
                    "sourceSHA256": String(repeating: "b", count: 64),
                    "sourceURL": "https://example.invalid/dnsmasq-2.93.tar.gz",
                    "features": ["DHCP"],
                    "disabledFeatures": ["DNSSEC"],
                ],
                "ipxe": "unrelated runner metadata",
            ],
        ]
        let data = try JSONSerialization.data(
            withJSONObject: value,
            options: [.sortedKeys]
        )
        try data.write(to: url)
        guard chmod(url.path, mode_t(0o644)) == 0 else {
            throw POSIXError(.EACCES)
        }
    }

    private func resourceSeal(at root: URL) throws -> String {
        var data = try Data(contentsOf: root.appendingPathComponent("manifest.json"))
        data.append(try Data(contentsOf: root.appendingPathComponent("dnsmasq")))
        return sha256(data)
    }

    private func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func addReadACL(to url: URL) throws {
        var generatedUUID: uuid_t = (
            0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0
        )
        let status = withUnsafeMutableBytes(of: &generatedUUID) { bytes in
            runnerBootstrapTestMbrUIDToUUID(
                geteuid(),
                bytes.baseAddress!.assumingMemoryBound(to: UInt8.self)
            )
        }
        guard status == 0 else { throw POSIXError(.EACCES) }

        var accessControlList: acl_t? = acl_init(1)
        defer {
            if let accessControlList {
                _ = acl_free(UnsafeMutableRawPointer(accessControlList))
            }
        }
        var entry: acl_entry_t?
        guard accessControlList != nil,
              acl_create_entry(&accessControlList, &entry) == 0,
              let entry,
              acl_set_tag_type(entry, ACL_EXTENDED_ALLOW) == 0,
              withUnsafePointer(to: &generatedUUID, {
                  acl_set_qualifier(entry, $0)
              }) == 0 else {
            throw POSIXError(.EACCES)
        }
        var permissions: acl_permset_t?
        guard acl_get_permset(entry, &permissions) == 0,
              let permissions,
              acl_clear_perms(permissions) == 0,
              acl_add_perm(permissions, ACL_READ_DATA) == 0,
              acl_set_permset(entry, permissions) == 0,
              let accessControlList,
              acl_valid(accessControlList) == 0,
              acl_set_file(url.path, ACL_TYPE_EXTENDED, accessControlList) == 0 else {
            throw POSIXError(.EACCES)
        }
    }
}

private actor RunnerStartupTrace {
    private var events: [String] = []

    func record(_ event: String) {
        events.append(event)
    }

    func snapshot() -> [String] {
        events
    }
}

@Suite("Runner startup orchestration")
struct RunnerStartupOrchestrationTests {
    private struct InjectedFailure: Error {}

    @Test("either cleanup failure still invokes the other and blocks validation and admission")
    func cleanupFailuresAreIndependentAndFailClosed() async {
        for failingStep in ["smb", "dnsmasq"] {
            let trace = RunnerStartupTrace()
            await #expect(throws: ServiceError.self) {
                _ = try await RunnerStartupOrchestrator.start(
                    recoverProtectedSMB: {
                        await trace.record("smb")
                        if failingStep == "smb" { throw InjectedFailure() }
                    },
                    recoverProxyDHCP: {
                        await trace.record("dnsmasq")
                        if failingStep == "dnsmasq" { throw InjectedFailure() }
                        return "recovered"
                    },
                    validateBundle: { state in
                        await trace.record("validate:\(state)")
                        return "validated"
                    },
                    openAdmission: { _, _ in
                        await trace.record("listener")
                        return true
                    }
                )
            }
            #expect(await trace.snapshot() == ["smb", "dnsmasq"])
        }
    }

    @Test("bundle validation follows both cleanups and validation failure never opens admission")
    func validationOrderingAndAdmissionGate() async {
        let trace = RunnerStartupTrace()
        await #expect(throws: InjectedFailure.self) {
            _ = try await RunnerStartupOrchestrator.start(
                recoverProtectedSMB: {
                    await trace.record("smb")
                },
                recoverProxyDHCP: {
                    await trace.record("dnsmasq")
                    return "recovered"
                },
                validateBundle: { _ in
                    await trace.record("validate")
                    throw InjectedFailure()
                },
                openAdmission: { _, _ in
                    await trace.record("listener")
                    return true
                }
            )
        }
        #expect(await trace.snapshot() == ["smb", "dnsmasq", "validate"])
    }
}
