import Foundation
import Darwin
import PXECore
import Testing
@testable import PXEServiceKit

struct LocalTestClientProviderRegistrationTests {
    @Test("Unreviewed confirmation cannot create approval records")
    func forgedConfirmation() async throws {
        let root = privateRoot()
        let guardian = URL(fileURLWithPath: "/unavailable/IPXeaseLocalTestSupervisor")
        let registration = LocalTestClientProviderRegistration(configurationRoot: root, trustedGuardianURL: guardian)
        let manifestData = Data("{}".utf8)
        let review = LocalTestClientProviderReview(manifest: fixtureManifest(), reviewFingerprintSHA256: String(repeating: "a", count: 64),
            availableFirmware: [.legacyBIOS], observedAt: Date(), guardianURL: guardian,
            guardianSHA256: String(repeating: "b", count: 64), guardianCodeDirectoryHashHex: String(repeating: "c", count: 40),
            manifestData: manifestData, registrationID: UUID())
        do { _ = try await registration.confirm(review: review); Issue.record("Forged review was confirmed") }
        catch { #expect(error is LocalTestClientProviderError) }
        #expect(!FileManager.default.fileExists(atPath: root.path))
    }

    @Test("Malformed selections reject before an executable can be inspected")
    func malformedSelection() async throws {
        let inspector = ProviderVersionFixture()
        let registration = LocalTestClientProviderRegistration(configurationRoot: privateRoot(),
            trustedGuardianURL: URL(fileURLWithPath: "/unavailable/guardian"), versionInspector: inspector)
        do {
            _ = try await registration.inspect(request: .init(executableURL: URL(fileURLWithPath: "/bin/sh"), firmware: []))
            Issue.record("Invalid provider selection was accepted")
        } catch { #expect(error is LocalTestClientProviderError) }
        #expect(await inspector.invocations == 0)
    }

    @Test("Review fingerprint binds exact manifest and trusted guardian identity")
    func fingerprint() {
        let manifest = Data("reviewed provider".utf8)
        let guardian = URL(fileURLWithPath: "/app/guardian")
        let fingerprint = LocalTestClientProviderRegistration.reviewFingerprint(manifestData: manifest, guardianURL: guardian,
            guardianSHA256: String(repeating: "a", count: 64), guardianCDHash: String(repeating: "b", count: 40))
        let changed = LocalTestClientProviderRegistration.reviewFingerprint(manifestData: Data("different provider".utf8), guardianURL: guardian,
            guardianSHA256: String(repeating: "a", count: 64), guardianCDHash: String(repeating: "b", count: 40))
        let differentGuardian = LocalTestClientProviderRegistration.reviewFingerprint(manifestData: manifest, guardianURL: guardian,
            guardianSHA256: String(repeating: "c", count: 64), guardianCDHash: String(repeating: "b", count: 40))
        #expect(fingerprint != changed)
        #expect(fingerprint != differentGuardian)
    }

    @Test("Record writes are atomic and verified cleanup rejects a different digest or symlink")
    func privateRecords() throws {
        let root = privateRoot()
        let directory = try LocalTestClientProviderRecordDirectory.open(root, create: true)
        defer { directory.close(); try? FileManager.default.removeItem(at: root) }
        let first = Data("first approved configuration".utf8)
        let second = Data("second approved configuration".utf8)
        try directory.replace(name: "approved-provider.json", data: first)
        #expect(try directory.readOptional(name: "approved-provider.json") == first)
        try directory.replace(name: "approved-provider.json", data: second)
        #expect(try directory.readOptional(name: "approved-provider.json") == second)
        let generated = "provider-\(UUID().uuidString.lowercased()).json"
        try directory.writeNew(name: generated, data: first)
        #expect(throws: LocalTestClientProviderError.self) {
            try directory.removeVerified(name: generated, digest: LocalTestClientProvider.digest(second))
        }
        #expect(try directory.readOptional(name: generated) == first)
        let link = root.appendingPathComponent("external.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root.appendingPathComponent(generated))
        #expect(throws: LocalTestClientProviderError.self) { try directory.readOptional(name: "external.json") }
        #expect(throws: LocalTestClientProviderError.self) { try directory.replace(name: "../outside.json", data: first) }
        try directory.removeVerified(name: generated, digest: LocalTestClientProvider.digest(first))
        #expect(try directory.readOptional(name: generated) == nil)
        let listing = try FileManager.default.contentsOfDirectory(atPath: root.path)
        #expect(!listing.contains(where: { $0.hasPrefix("approval-") }))
    }

    @Test("Approval directory traversal and symlink roots are rejected")
    func recordDirectoryAuthority() throws {
        #expect(throws: LocalTestClientProviderError.self) {
            try LocalTestClientProviderRecordDirectory.open(URL(fileURLWithPath: "/private/tmp/unowned-provider-record"), create: true)
        }
        let root = privateRoot()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: root) }
        let link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root)
        #expect(throws: LocalTestClientProviderError.self) { try LocalTestClientProviderRecordDirectory.open(link, create: false) }
    }

    @Test("Native inspection timeout reaps its exact owned child after TERM and INT are ignored")
    func nativeVersionTimeout() async throws {
        let fixture = try makeBusyChildFixture()
        defer { try? FileManager.default.removeItem(at: fixture.deletingLastPathComponent()) }
        let inspector = LocalTestClientProviderVersionInspector(requestTimeout: .milliseconds(100), stopGrace: .milliseconds(50))
        do { _ = try await inspector.version(executableURL: fixture); Issue.record("Busy inspection unexpectedly finished") }
        catch { #expect(error is LocalTestClientProviderError) }
        let birth = await inspector.lastObservedBirth
        let retainedPID = await inspector.retainedPIDForTesting
        #expect(retainedPID == nil)
        if retainedPID != nil { try await inspector.stopOwnedChild() }
        if let birth {
            #expect(birth.executablePath == "/bin/bash")
            #expect(birth.parentProcessIdentifier == getpid())
            #expect(birth.effectiveUserIdentifier == geteuid())
            let current = try? LocalTestProcessObservation.identity(pid: birth.processIdentifier)
            #expect(current.map { $0.hasSameBirth(as: birth) } != true)
        } else { Issue.record("The fixture child birth was never observed") }
    }

    @Test("Native inspection cancellation retains admission until the exact direct child is reaped")
    func nativeVersionCancellation() async throws {
        let fixture = try makeBusyChildFixture()
        defer { try? FileManager.default.removeItem(at: fixture.deletingLastPathComponent()) }
        let inspector = LocalTestClientProviderVersionInspector(stopGrace: .milliseconds(50))
        let request = Task { try await inspector.version(executableURL: fixture) }
        let deadline = ContinuousClock.now.advanced(by: .seconds(1))
        var birth: LocalTestClientProcessIdentity?
        while birth == nil, ContinuousClock.now < deadline {
            birth = await inspector.lastObservedBirth
            if birth == nil { try? await Task.sleep(for: .milliseconds(10)) }
        }
        #expect(birth != nil)
        // A second request must not reap or replace the first request's child.
        do { _ = try await inspector.version(executableURL: fixture); Issue.record("Duplicate inspection was admitted") }
        catch { #expect(error is LocalTestClientProviderError) }
        request.cancel()
        let result = await request.result
        if case .failure(let error) = result { #expect(error is CancellationError) }
        else { Issue.record("Cancelled native inspection succeeded") }
        let retainedPID = await inspector.retainedPIDForTesting
        #expect(retainedPID == nil)
        if retainedPID != nil { try await inspector.stopOwnedChild() }
        if let birth {
            #expect(birth.executablePath == "/bin/bash")
            #expect(birth.parentProcessIdentifier == getpid())
            #expect(birth.effectiveUserIdentifier == geteuid())
            let current = try? LocalTestProcessObservation.identity(pid: birth.processIdentifier)
            #expect(current.map { $0.hasSameBirth(as: birth) } != true)
        }
    }

    private func makeBusyChildFixture() throws -> URL {
        let root = URL(fileURLWithPath: "/private/tmp").appendingPathComponent("IPXease-version-fixture-\(UUID().uuidString.lowercased())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let executable = root.appendingPathComponent("synthetic-version-child")
        // Only this disposable fixture uses a shell. Direct bash avoids the
        // macOS /bin/sh dispatcher changing the observed executable after spawn.
        // All commands are builtins, with no exec or grandchildren. The ten-second
        // fallback exceeds these tests' timeout/cancellation and signal budgets.
        // Production registration accepts a statically validated native Mach-O only.
        let bytes = Data("#!/bin/bash\ntrap '' TERM INT\nSECONDS=0\nwhile (( SECONDS < 10 )); do :; done\n".utf8)
        do {
            try bytes.write(to: executable)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
            return executable
        } catch { try? FileManager.default.removeItem(at: root); throw error }
    }

    private func privateRoot() -> URL {
        FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath()
            .appendingPathComponent("Library/Caches/IPXease-provider-record-fixture-\(UUID().uuidString.lowercased())")
    }
    private func fixtureManifest() -> LocalTestClientProviderManifest {
        .init(schemaVersion: 1, version: "11.1.2", machine: "pc-q35-11.1", networkDevice: "e1000e", hostArchitecture: "arm64",
              executable: .init(path: "/provider/qemu", byteCount: 1, sha256: String(repeating: "a", count: 64),
                                sourceURL: "https://example.invalid/fixture", license: "fixture", codeDirectoryHashHex: String(repeating: "b", count: 40),
                                linkedLibraries: [], runPaths: []), libraries: [], firmware: [])
    }
}

private actor ProviderVersionFixture: LocalTestClientProviderVersionInspecting {
    private(set) var invocations = 0
    func version(executableURL: URL) -> String { invocations += 1; return "11.1.2" }
}
