import Foundation
import OpenDirectory
import PXECore
import Testing
@testable import PXEServiceKit

@_silgen_name("mbr_uid_to_uuid")
private func testMbrUIDToUUID(
    _ userID: uid_t,
    _ generatedUUID: UnsafeMutablePointer<UInt8>
) -> Int32

@Suite("Native Windows SMB preparation")
struct WindowsSMBNativePreparationTests {
    private let verificationWorkerExecutable = URL(
        fileURLWithPath: "/Applications/PXE Studio.app/Contents/Library/LaunchServices/PXEStudioDaemon"
    )

    private func unmountRequest(
        from invocation: SMBVerificationCommandInvocation
    ) throws -> WindowsSMBVerificationUnmountRequest {
        #expect(invocation.executablePath == "/bin/launchctl")
        #expect(invocation.arguments.count == 11)
        #expect(Array(invocation.arguments.prefix(10)) == [
            "asuser", "501",
            "/usr/bin/sudo", "-n", "-H", "-u", "#501", "--",
            verificationWorkerExecutable.path,
            "--windows-smb-verification-unmount",
        ])
        guard invocation.arguments.count == 11,
              let data = Data(base64Encoded: invocation.arguments[10]) else {
            throw ServiceError.invalidConfiguration("Invalid test unmount invocation")
        }
        return try JSONDecoder().decode(
            WindowsSMBVerificationUnmountRequest.self,
            from: data
        )
    }

    @Test("ARP client binding restores macOS-suppressed zeroes")
    func arpClientBindingRestoresSuppressedZeroes() {
        let output = "? (192.168.68.114) at 52:54:0:60:7:54 on en7 ifscope [ethernet]"

        #expect(
            WindowsSMBARPClientBinding.canonicalBindings(in: output)
                == Set(["525400600754"])
        )
    }

    @Test("ARP client binding accepts canonical octets and rejects malformed tokens")
    func arpClientBindingRemainsFailClosed() {
        let output = """
        ? (192.168.68.114) at 52:54:00:60:07:54 on en7
        malformed 52:54:00:60:07 52:54:00:60:07:54:99 52:54:gg:60:07:54
        """

        #expect(
            WindowsSMBARPClientBinding.canonicalBindings(in: output)
                == Set(["525400600754"])
        )
    }

    @Test("native smbd lease starts, proves, and restores an initially disabled service")
    func nativeServiceLeaseRestoresDisabledState() async throws {
        let runner = SMBServiceCommandRunner(loaded: false, disabled: true)
        let probe = SMBServicePortProbe(isReady: true)
        let controller = MacOSSMBServiceController(
            runner: runner,
            portProbe: probe,
            effectiveUserID: 0,
            readinessAttempts: 1,
            readinessDelay: .zero
        )
        let sessionID = UUID()

        try await controller.acquire(
            sessionID: sessionID,
            serverAddress: try IPv4Address("192.168.68.107"),
            persistInitialSnapshot: { _ in }
        )
        #expect(await controller.activeLeaseCount() == 1)
        #expect(await runner.isLoaded)
        #expect(!(await runner.isDisabled))
        #expect(await probe.addresses == ["127.0.0.1", "192.168.68.107"])

        try await controller.release(sessionID: sessionID)
        #expect(await controller.activeLeaseCount() == 0)
        #expect(!(await runner.isLoaded))
        #expect(await runner.isDisabled)
        let commands = await runner.launchctlArguments
        #expect(commands.contains(["enable", "system/com.apple.smbd"]))
        #expect(commands.contains([
            "bootstrap", "system", "/System/Library/LaunchDaemons/com.apple.smbd.plist",
        ]))
        #expect(commands.contains(["kickstart", "-k", "system/com.apple.smbd"]))
        #expect(commands.contains(["bootout", "system/com.apple.smbd"]))
        #expect(commands.contains(["disable", "system/com.apple.smbd"]))
    }

    @Test("native smbd leases are reference counted")
    func nativeServiceLeasesAreReferenceCounted() async throws {
        let runner = SMBServiceCommandRunner(loaded: false, disabled: true)
        let controller = MacOSSMBServiceController(
            runner: runner,
            portProbe: SMBServicePortProbe(isReady: true),
            effectiveUserID: 0,
            readinessAttempts: 1,
            readinessDelay: .zero
        )
        let first = UUID()
        let second = UUID()
        let address = try IPv4Address("192.168.68.107")

        try await controller.acquire(
            sessionID: first,
            serverAddress: address,
            persistInitialSnapshot: { _ in }
        )
        try await controller.acquire(
            sessionID: second,
            serverAddress: address,
            persistInitialSnapshot: { _ in }
        )
        try await controller.release(sessionID: first)
        #expect(await runner.isLoaded)
        #expect(await controller.activeLeaseCount() == 1)

        try await controller.release(sessionID: second)
        #expect(!(await runner.isLoaded))
        #expect(await runner.isDisabled)
        #expect(await controller.activeLeaseCount() == 0)
        #expect(await runner.commandCount(named: "bootstrap") == 1)
        #expect(await runner.commandCount(named: "bootout") == 1)
    }

    @Test("native smbd readiness failure restores launchd state")
    func nativeServiceReadinessFailureRestoresState() async throws {
        let runner = SMBServiceCommandRunner(loaded: false, disabled: true)
        let controller = MacOSSMBServiceController(
            runner: runner,
            portProbe: SMBServicePortProbe(isReady: false),
            effectiveUserID: 0,
            readinessAttempts: 1,
            readinessDelay: .zero
        )

        do {
            try await controller.acquire(
                sessionID: UUID(),
                serverAddress: try IPv4Address("192.168.68.107"),
                persistInitialSnapshot: { _ in }
            )
            Issue.record("Expected native SMB readiness to fail")
        } catch let failure as WindowsSMBPreparationFailure {
            #expect(failure.stage == .smbServiceReadiness)
        }
        #expect(!(await runner.isLoaded))
        #expect(await runner.isDisabled)
        #expect(await controller.activeLeaseCount() == 0)
    }

    @Test("native smbd initial state is journaled before the first mutation")
    func nativeServiceSnapshotPrecedesMutation() async throws {
        let ordering = SMBServiceOrderingRecorder()
        let runner = SMBServiceCommandRunner(
            loaded: false,
            disabled: true,
            ordering: ordering
        )
        let controller = MacOSSMBServiceController(
            runner: runner,
            portProbe: SMBServicePortProbe(isReady: true),
            effectiveUserID: 0,
            readinessAttempts: 1,
            readinessDelay: .zero
        )
        let sessionID = UUID()

        try await controller.acquire(
            sessionID: sessionID,
            serverAddress: try IPv4Address("192.168.68.107"),
            persistInitialSnapshot: { snapshot in
                #expect(snapshot == .init(wasLoaded: false, disabledState: .disabled))
                ordering.append("journal")
            }
        )

        #expect(ordering.values.first == "journal")
        #expect(ordering.values.dropFirst().allSatisfy { $0.hasPrefix("mutation:") })
        try await controller.release(sessionID: sessionID)
    }

    @Test("a journal failure prevents every native smbd mutation")
    func nativeServiceJournalFailurePreventsMutation() async throws {
        let ordering = SMBServiceOrderingRecorder()
        let runner = SMBServiceCommandRunner(
            loaded: false,
            disabled: true,
            ordering: ordering
        )
        let controller = MacOSSMBServiceController(
            runner: runner,
            portProbe: SMBServicePortProbe(isReady: true),
            effectiveUserID: 0,
            readinessAttempts: 1,
            readinessDelay: .zero
        )

        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await controller.acquire(
                sessionID: UUID(),
                serverAddress: try IPv4Address("192.168.68.107"),
                persistInitialSnapshot: { _ in
                    throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
                }
            )
        }

        #expect(ordering.values.isEmpty)
        #expect(!(await runner.isLoaded))
        #expect(await runner.isDisabled)
    }

    @Test("orphan reconciliation restores an exact PXEase-started smbd snapshot")
    func orphanedNativeServiceStateIsRestored() async throws {
        let runner = SMBServiceCommandRunner(loaded: true, disabled: false)
        let controller = MacOSSMBServiceController(
            runner: runner,
            portProbe: SMBServicePortProbe(isReady: true),
            effectiveUserID: 0,
            readinessAttempts: 1,
            readinessDelay: .zero
        )

        try await controller.reconcileOrphanedState(.init(
            wasLoaded: false,
            disabledState: .disabled
        ))

        #expect(!(await runner.isLoaded))
        #expect(await runner.isDisabled)
        #expect(await runner.commandCount(named: "bootout") == 1)
        #expect(await runner.commandCount(named: "disable") == 1)

        try await controller.reconcileOrphanedState(.init(
            wasLoaded: false,
            disabledState: .disabled
        ))
        #expect(await runner.commandCount(named: "bootout") == 1)
        #expect(await runner.commandCount(named: "disable") == 1)
    }

    @Test("orphan reconciliation never takes ownership of a pre-existing smbd")
    func preexistingNativeServiceMismatchFailsClosed() async throws {
        let runner = SMBServiceCommandRunner(loaded: false, disabled: false)
        let controller = MacOSSMBServiceController(
            runner: runner,
            portProbe: SMBServicePortProbe(isReady: true),
            effectiveUserID: 0,
            readinessAttempts: 1,
            readinessDelay: .zero
        )

        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await controller.reconcileOrphanedState(.init(
                wasLoaded: true,
                disabledState: .enabled
            ))
        }

        #expect(!(await runner.isLoaded))
        #expect(await runner.commandCount(named: "bootstrap") == 0)
        #expect(await runner.commandCount(named: "enable") == 0)
    }

    @Test("an existing native smbd service is observed without taking ownership")
    func existingNativeServiceIsNotStopped() async throws {
        let runner = SMBServiceCommandRunner(loaded: true, disabled: false)
        let controller = MacOSSMBServiceController(
            runner: runner,
            portProbe: SMBServicePortProbe(isReady: true),
            effectiveUserID: 0,
            readinessAttempts: 1,
            readinessDelay: .zero
        )
        let sessionID = UUID()

        try await controller.acquire(
            sessionID: sessionID,
            serverAddress: try IPv4Address("192.168.68.107"),
            persistInitialSnapshot: { _ in }
        )
        try await controller.release(sessionID: sessionID)

        #expect(await runner.isLoaded)
        #expect(!(await runner.isDisabled))
        #expect(await runner.commandCount(named: "bootstrap") == 0)
        #expect(await runner.commandCount(named: "bootout") == 0)
    }

    @Test("cleanup attempts every operation before reporting failure")
    func cleanupDoesNotShortCircuit() {
        var operations: [Int] = []
        var outcome = WindowsSMBCleanupOutcome()
        outcome.attempt { operations.append(1) }
        outcome.attempt {
            operations.append(2)
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
        outcome.attempt { operations.append(3) }

        #expect(operations == [1, 2, 3])
        #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try outcome.requireComplete()
        }
    }

    @Test("SMB verification mount installs an exact private security policy")
    func verificationMountPolicyIsExactAndPrivate() throws {
        let expected = """
        [default]
        minauth=ntlmv2
        port445=no_netbios
        protocol_vers_map=4
        signing_required=yes
        signing_alg_map=3
        signing_req_vers=4
        validate_neg_off=no
        force_sess_encrypt=yes
        force_share_encrypt=yes
        encrypt_cipher_map=15
        mc_on=no

        """
        #expect(MacOSWindowsSMBClientSecurityPolicy.canonicalText == expected)
        #expect(MacOSWindowsSMBClientSecurityPolicy.canonicalData.count == 220)
        #expect(
            MacOSWindowsSMBClientSecurityPolicy.canonicalSHA256
                == "f93462206fa1fe53870aa3b1b4672177a942a1243c430ee845ebffcd947fa18f"
        )

        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(
            "PXEStudio-SMBPolicyTests-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: scratch,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: scratch) }

        let home = try MacOSWindowsSMBClientSecurityPolicy.makeIsolatedHome(
            temporaryDirectory: scratch
        )
        let configuration = home.appendingPathComponent("Library/Preferences/nsmb.conf")
        #expect(try Data(contentsOf: configuration) == Data(expected.utf8))
        let attributes = try FileManager.default.attributesOfItem(atPath: configuration.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    }

    @Test("SMB mount security evidence rejects every weakened policy")
    func verificationMountPolicyEvidenceRemainsFailClosed() throws {
        let required = WindowsSMBVerificationMountSecurityEvidence.required
        try required.validate()
        #expect(required.protocolVersionMap == 4)
        #expect(required.signingRequired)
        #expect(required.signingRequiredVersions == 4)
        #expect(required.sessionEncryptionRequired)
        #expect(required.shareEncryptionRequired)
        #expect(required.systemConfigurationOverrideAbsent)

        let weakened = WindowsSMBVerificationMountSecurityEvidence(
            protocolVersionMap: 6,
            signingRequired: false,
            signingRequiredVersions: 0,
            sessionEncryptionRequired: false,
            shareEncryptionRequired: false,
            systemConfigurationOverrideAbsent: false,
            policySHA256: required.policySHA256
        )
        #expect(throws: WindowsSMBPreparationFailure.self) {
            try weakened.validate()
        }
    }

    @Test("SMB mount policy rejects any system configuration override")
    func verificationMountPolicyRejectsSystemOverride() throws {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(
            "PXEStudio-SMBSystemPolicyTests-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: scratch,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: scratch) }

        let absent = scratch.appendingPathComponent("absent-nsmb.conf")
        try MacOSWindowsSMBClientSecurityPolicy.validateSystemConfigurationAbsent(at: absent)

        let present = scratch.appendingPathComponent("nsmb.conf")
        try Data("[default]\nprotocol_vers_map=7\n".utf8).write(to: present)
        #expect(throws: WindowsSMBPreparationFailure.self) {
            try MacOSWindowsSMBClientSecurityPolicy.validateSystemConfigurationAbsent(
                at: present
            )
        }
    }

    @Test("signed SMB unmount worker validates identity and uses normal unmount flags")
    func verificationUnmountWorkerUsesExactNormalSyscall() throws {
        let sessionID = UUID()
        let mountPoint = WindowsSMBAppVerificationContract.verificationRoot
            .appendingPathComponent(sessionID.uuidString, isDirectory: true)
        let shareName = "PXEStudio-0123456789abcdef0123456789abcdef"
        let source = "//_pxesmbworker@192.168.68.107/\(shareName)"
        let request = try WindowsSMBVerificationUnmountRequest(
            sessionID: sessionID,
            mountPoint: mountPoint,
            expectedSource: source,
            expectedEffectiveUserID: UInt32(geteuid())
        )
        let inspection = SMBMountInspectionSequence([
            .mounted(fileSystemType: "smbfs", source: source),
            .absent,
        ])
        let recorder = SMBUnmountOperationRecorder(status: 0)

        let result = try WindowsSMBVerificationUnmountProcess.unmount(
            request: request,
            mountInspector: { _ in inspection.next() },
            unmountOperation: { path, flags in recorder.call(path: path, flags: flags) }
        )

        try result.validate(for: request)
        #expect(recorder.invocations == [
            SMBUnmountOperationInvocation(path: mountPoint.path, flags: 0),
        ])
    }

    @Test("signed SMB unmount worker refuses a changed mount before syscall")
    func verificationUnmountWorkerRejectsIdentityRaceBeforeSyscall() throws {
        let sessionID = UUID()
        let mountPoint = WindowsSMBAppVerificationContract.verificationRoot
            .appendingPathComponent(sessionID.uuidString, isDirectory: true)
        let source = "//_pxesmbworker@192.168.68.107/PXEStudio-0123456789abcdef0123456789abcdef"
        let request = try WindowsSMBVerificationUnmountRequest(
            sessionID: sessionID,
            mountPoint: mountPoint,
            expectedSource: source,
            expectedEffectiveUserID: UInt32(geteuid())
        )
        let inspection = SMBMountInspectionSequence([
            .mounted(
                fileSystemType: "smbfs",
                source: "//_pxesmbworker@192.168.68.107/PXEStudio-fedcba9876543210fedcba9876543210"
            ),
        ])
        let recorder = SMBUnmountOperationRecorder(status: 0)

        #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            _ = try WindowsSMBVerificationUnmountProcess.unmount(
                request: request,
                mountInspector: { _ in inspection.next() },
                unmountOperation: { path, flags in recorder.call(path: path, flags: flags) }
            )
        }
        #expect(recorder.invocations.isEmpty)
    }

    @Test("signed SMB unmount worker propagates a failed normal syscall")
    func verificationUnmountWorkerRejectsFailedSyscall() throws {
        let sessionID = UUID()
        let mountPoint = WindowsSMBAppVerificationContract.verificationRoot
            .appendingPathComponent(sessionID.uuidString, isDirectory: true)
        let source = "//_pxesmbworker@192.168.68.107/PXEStudio-0123456789abcdef0123456789abcdef"
        let request = try WindowsSMBVerificationUnmountRequest(
            sessionID: sessionID,
            mountPoint: mountPoint,
            expectedSource: source,
            expectedEffectiveUserID: UInt32(geteuid())
        )
        let inspection = SMBMountInspectionSequence([
            .mounted(fileSystemType: "smbfs", source: source),
        ])
        let recorder = SMBUnmountOperationRecorder(status: -1)

        #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            _ = try WindowsSMBVerificationUnmountProcess.unmount(
                request: request,
                mountInspector: { _ in inspection.next() },
                unmountOperation: { path, flags in recorder.call(path: path, flags: flags) }
            )
        }
        #expect(recorder.invocations == [
            SMBUnmountOperationInvocation(path: mountPoint.path, flags: 0),
        ])
    }

    @Test("signed SMB unmount worker requires the exact mount to disappear")
    func verificationUnmountWorkerRejectsMountedPostcondition() throws {
        let sessionID = UUID()
        let mountPoint = WindowsSMBAppVerificationContract.verificationRoot
            .appendingPathComponent(sessionID.uuidString, isDirectory: true)
        let source = "//_pxesmbworker@192.168.68.107/PXEStudio-0123456789abcdef0123456789abcdef"
        let request = try WindowsSMBVerificationUnmountRequest(
            sessionID: sessionID,
            mountPoint: mountPoint,
            expectedSource: source,
            expectedEffectiveUserID: UInt32(geteuid())
        )
        let inspection = SMBMountInspectionSequence([
            .mounted(fileSystemType: "smbfs", source: source),
            .mounted(fileSystemType: "smbfs", source: source),
        ])
        let recorder = SMBUnmountOperationRecorder(status: 0)

        #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            _ = try WindowsSMBVerificationUnmountProcess.unmount(
                request: request,
                mountInspector: { _ in inspection.next() },
                unmountOperation: { path, flags in recorder.call(path: path, flags: flags) }
            )
        }
        #expect(recorder.invocations == [
            SMBUnmountOperationInvocation(path: mountPoint.path, flags: 0),
        ])
    }

    @Test("signed SMB unmount worker is bound to its effective user")
    func verificationUnmountWorkerRejectsWrongEffectiveUser() throws {
        let sessionID = UUID()
        let mountPoint = WindowsSMBAppVerificationContract.verificationRoot
            .appendingPathComponent(sessionID.uuidString, isDirectory: true)
        let request = try WindowsSMBVerificationUnmountRequest(
            sessionID: sessionID,
            mountPoint: mountPoint,
            expectedSource: "//_pxesmbworker@192.168.68.107/PXEStudio-0123456789abcdef0123456789abcdef",
            expectedEffectiveUserID: UInt32(geteuid()) &+ 1
        )
        let recorder = SMBUnmountOperationRecorder(status: 0)

        #expect(throws: WindowsSMBSessionAdmissionFailure.requirementsRejected) {
            _ = try WindowsSMBVerificationUnmountProcess.unmount(
                request: request,
                mountInspector: { _ in .unavailable },
                unmountOperation: { path, flags in recorder.call(path: path, flags: flags) }
            )
        }
        #expect(recorder.invocations.isEmpty)
    }

    @Test("SMB unmount request cannot target outside the fixed verification root")
    func verificationUnmountRequestRejectsExternalPath() {
        #expect(throws: ServiceError.self) {
            _ = try WindowsSMBVerificationUnmountRequest(
                sessionID: UUID(),
                mountPoint: URL(fileURLWithPath: "/Volumes/Other", isDirectory: true),
                expectedSource: "//_pxesmbworker@192.168.68.107/PXEStudio-0123456789abcdef0123456789abcdef",
                expectedEffectiveUserID: 501
            )
        }
    }

    @Test("SMB direct-unmount worker inherits the mount owner's audit session")
    func verificationCommandsUseMountOwnerAuditSession() throws {
        let target = verificationWorkerExecutable
        let targetArguments = [
            "--windows-smb-verification-unmount", "encoded-request",
        ]

        let direct = try MacOSUserAuditSessionCommand(
            executable: target,
            arguments: targetArguments,
            ownerUserID: nil
        )
        #expect(direct.executable == target)
        #expect(direct.arguments == targetArguments)

        let attributed = try MacOSUserAuditSessionCommand(
            executable: target,
            arguments: targetArguments,
            ownerUserID: 501
        )
        #expect(attributed.executable.path == "/bin/launchctl")
        #expect(attributed.arguments == [
            "asuser", "501",
            "/usr/bin/sudo", "-n", "-H", "-u", "#501", "--",
            verificationWorkerExecutable.path,
        ] + targetArguments)

        #expect(throws: WindowsSMBSessionAdmissionFailure.self) {
            _ = try MacOSUserAuditSessionCommand(
                executable: target,
                arguments: targetArguments,
                ownerUserID: 0
            )
        }
    }

    @Test("SMB verification detach uses the exact kernel-reported SMB source")
    func verificationDetachUsesExactSourceIdentity() async throws {
        let runner = SMBVerificationCommandRunner()
        let shareName = "PXEStudio-0123456789abcdef0123456789abcdef"
        let source = "//_pxesmbworker@192.168.68.107/\(shareName)"
        let inspection = SMBMountInspectionSequence([
            .mounted(fileSystemType: "smbfs", source: source),
            .absent,
        ])
        let mountPoint = URL(
            fileURLWithPath: "/Users/Shared/PXEase/WindowsSMB-Verify/\(UUID().uuidString)",
            isDirectory: true
        )
        let expectation = try MacOSSMBVerificationMountSourceExpectation.active(
            principal: MacOSWindowsSMBRoleAccountStore.stablePrincipal,
            serverAddress: IPv4Address("192.168.68.107"),
            shareName: shareName
        )
        let detacher = MacOSSMBVerificationMountDetacher(
            runner: runner,
            unmountExecutableURL: verificationWorkerExecutable,
            mountInspector: { _ in inspection.next() },
            confirmationAttempts: 1,
            confirmationDelay: .zero
        )

        try await detacher.detach(
            mountPoint,
            sourceExpectation: expectation,
            ownerUserID: 501
        )

        let invocations = await runner.invocations
        #expect(invocations.count == 1)
        let invocation = try #require(invocations.first)
        let request = try unmountRequest(from: invocation)
        #expect(request.mountPoint == mountPoint)
        #expect(request.expectedSource == source)
        #expect(request.expectedEffectiveUserID == 501)
        #expect(invocation.timeout == .seconds(15))
        #expect(!invocation.arguments.contains("/sbin/umount"))
        #expect(!invocation.arguments.contains("/usr/sbin/diskutil"))
    }

    @Test("SMB verification detach never falls back to path-based Disk Arbitration")
    func verificationDetachRejectsWithoutPathFallback() async throws {
        let runner = SMBVerificationScriptedCommandRunner(outcomes: [
            .timedOut,
            .timedOut,
        ])
        let shareName = "PXEStudio-0123456789abcdef0123456789abcdef"
        let source = "//_pxesmbworker@192.168.68.107/\(shareName)"
        let inspection = SMBMountInspectionSequence([
            .mounted(fileSystemType: "smbfs", source: source),
            .mounted(fileSystemType: "smbfs", source: source),
            .mounted(fileSystemType: "smbfs", source: source),
        ])
        let mountPoint = URL(
            fileURLWithPath: "/Users/Shared/PXEase/WindowsSMB-Verify/\(UUID().uuidString)",
            isDirectory: true
        )
        let expectation = try MacOSSMBVerificationMountSourceExpectation.active(
            principal: MacOSWindowsSMBRoleAccountStore.stablePrincipal,
            serverAddress: IPv4Address("192.168.68.107"),
            shareName: shareName
        )
        let detacher = MacOSSMBVerificationMountDetacher(
            runner: runner,
            unmountExecutableURL: verificationWorkerExecutable,
            mountInspector: { _ in inspection.next() },
            confirmationAttempts: 1,
            confirmationDelay: .zero
        )

        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await detacher.detach(
                mountPoint,
                sourceExpectation: expectation,
                ownerUserID: 501
            )
        }

        let invocations = await runner.invocations
        #expect(invocations.count == 2)
        for invocation in invocations {
            let request = try unmountRequest(from: invocation)
            #expect(request.mountPoint == mountPoint)
            #expect(request.expectedSource == source)
            #expect(invocation.timeout == .seconds(15))
            #expect(!invocation.arguments.contains("/sbin/umount"))
            #expect(!invocation.arguments.contains("/usr/sbin/diskutil"))
        }
    }

    @Test("SMB verification detach retries the same exact direct syscall after a bounded block")
    func verificationDetachRetriesExactDirectSyscall() async throws {
        let shareName = "PXEStudio-0123456789abcdef0123456789abcdef"
        let source = "//_pxesmbworker@192.168.68.107/\(shareName)"
        let mountPoint = URL(
            fileURLWithPath: "/Users/Shared/PXEase/WindowsSMB-Verify/\(UUID().uuidString)",
            isDirectory: true
        )
        let successfulRequest = try WindowsSMBVerificationUnmountRequest(
            sessionID: try #require(UUID(uuidString: mountPoint.lastPathComponent)),
            mountPoint: mountPoint,
            expectedSource: source,
            expectedEffectiveUserID: 501
        )
        let successfulResult = WindowsSMBVerificationUnmountResult(
            sessionID: successfulRequest.sessionID,
            mountPoint: mountPoint,
            detachedSource: source
        )
        let runner = SMBVerificationScriptedCommandRunner(outcomes: [
            .timedOut,
            .result(CommandResult(
                status: 0,
                standardOutput: try JSONEncoder().encode(successfulResult),
                standardError: Data()
            )),
        ])
        let inspection = SMBMountInspectionSequence([
            .mounted(fileSystemType: "smbfs", source: source),
            .mounted(fileSystemType: "smbfs", source: source),
            .absent,
        ])
        let expectation = try MacOSSMBVerificationMountSourceExpectation.active(
            principal: MacOSWindowsSMBRoleAccountStore.stablePrincipal,
            serverAddress: IPv4Address("192.168.68.107"),
            shareName: shareName
        )
        let detacher = MacOSSMBVerificationMountDetacher(
            runner: runner,
            unmountExecutableURL: verificationWorkerExecutable,
            mountInspector: { _ in inspection.next() },
            confirmationAttempts: 1,
            confirmationDelay: .zero
        )

        try await detacher.detach(
            mountPoint,
            sourceExpectation: expectation,
            ownerUserID: 501
        )

        let invocations = await runner.invocations
        #expect(invocations.count == 2)
        let firstRequest = try unmountRequest(from: try #require(invocations.first))
        let finalRequest = try unmountRequest(from: try #require(invocations.last))
        #expect(firstRequest == successfulRequest)
        #expect(finalRequest == successfulRequest)
        #expect(invocations.allSatisfy { $0.timeout == .seconds(15) })
    }

    @Test("SMB verification detach never retries after the exact mount identity changes")
    func verificationDetachRetryRejectsIdentityRace() async throws {
        let runner = SMBVerificationScriptedCommandRunner(outcomes: [.timedOut])
        let shareName = "PXEStudio-0123456789abcdef0123456789abcdef"
        let source = "//_pxesmbworker@192.168.68.107/\(shareName)"
        let mountPoint = URL(
            fileURLWithPath: "/Users/Shared/PXEase/WindowsSMB-Verify/\(UUID().uuidString)",
            isDirectory: true
        )
        let inspection = SMBMountInspectionSequence([
            .mounted(fileSystemType: "smbfs", source: source),
            .mounted(
                fileSystemType: "smbfs",
                source: "//_pxesmbworker@192.168.68.107/PXEStudio-fedcba9876543210fedcba9876543210"
            ),
        ])
        let expectation = try MacOSSMBVerificationMountSourceExpectation.active(
            principal: MacOSWindowsSMBRoleAccountStore.stablePrincipal,
            serverAddress: IPv4Address("192.168.68.107"),
            shareName: shareName
        )
        let detacher = MacOSSMBVerificationMountDetacher(
            runner: runner,
            unmountExecutableURL: verificationWorkerExecutable,
            mountInspector: { _ in inspection.next() },
            confirmationAttempts: 1,
            confirmationDelay: .zero
        )

        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await detacher.detach(
                mountPoint,
                sourceExpectation: expectation,
                ownerUserID: 501
            )
        }
        #expect(await runner.invocations.count == 1)
    }

    @Test("SMB verification detach refuses a mismatched kernel source")
    func verificationDetachRejectsMismatchedSource() async throws {
        let runner = SMBVerificationCommandRunner()
        let shareName = "PXEStudio-0123456789abcdef0123456789abcdef"
        let inspection = SMBMountInspectionSequence([
            .mounted(
                fileSystemType: "smbfs",
                source: "//_pxesmbworker@192.168.68.107/PXEStudio-fedcba9876543210fedcba9876543210"
            ),
        ])
        let mountPoint = URL(
            fileURLWithPath: "/Users/Shared/PXEase/WindowsSMB-Verify/\(UUID().uuidString)",
            isDirectory: true
        )
        let expectation = try MacOSSMBVerificationMountSourceExpectation.active(
            principal: MacOSWindowsSMBRoleAccountStore.stablePrincipal,
            serverAddress: IPv4Address("192.168.68.107"),
            shareName: shareName
        )
        let detacher = MacOSSMBVerificationMountDetacher(
            runner: runner,
            unmountExecutableURL: verificationWorkerExecutable,
            mountInspector: { _ in inspection.next() },
            confirmationAttempts: 1,
            confirmationDelay: .zero
        )

        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await detacher.detach(
                mountPoint,
                sourceExpectation: expectation,
                ownerUserID: 501
            )
        }
        #expect(await runner.invocations.isEmpty)
    }

    @Test(
        "SMB verification detach refuses unavailable or non-SMB mount identity",
        arguments: [
            MacOSSMBVerificationMountObservation.unavailable,
            .mounted(
                fileSystemType: "apfs",
                source: "//_pxesmbworker@192.168.68.107/PXEStudio-0123456789abcdef0123456789abcdef"
            ),
        ]
    )
    func verificationDetachRejectsUntrustedObservation(
        _ observation: MacOSSMBVerificationMountObservation
    ) async throws {
        let runner = SMBVerificationCommandRunner()
        let shareName = "PXEStudio-0123456789abcdef0123456789abcdef"
        let inspection = SMBMountInspectionSequence([observation])
        let mountPoint = URL(
            fileURLWithPath: "/Users/Shared/PXEase/WindowsSMB-Verify/\(UUID().uuidString)",
            isDirectory: true
        )
        let expectation = try MacOSSMBVerificationMountSourceExpectation.active(
            principal: MacOSWindowsSMBRoleAccountStore.stablePrincipal,
            serverAddress: IPv4Address("192.168.68.107"),
            shareName: shareName
        )
        let detacher = MacOSSMBVerificationMountDetacher(
            runner: runner,
            unmountExecutableURL: verificationWorkerExecutable,
            mountInspector: { _ in inspection.next() },
            confirmationAttempts: 1,
            confirmationDelay: .zero
        )

        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await detacher.detach(
                mountPoint,
                sourceExpectation: expectation,
                ownerUserID: 501
            )
        }
        #expect(await runner.invocations.isEmpty)
    }

    @Test("SMB verification detach stops if mount identity changes after command")
    func verificationDetachRejectsIdentityRace() async throws {
        let runner = SMBVerificationCommandRunner()
        let shareName = "PXEStudio-0123456789abcdef0123456789abcdef"
        let source = "//_pxesmbworker@192.168.68.107/\(shareName)"
        let inspection = SMBMountInspectionSequence([
            .mounted(fileSystemType: "smbfs", source: source),
            .mounted(
                fileSystemType: "smbfs",
                source: "//_pxesmbworker@192.168.68.107/PXEStudio-fedcba9876543210fedcba9876543210"
            ),
        ])
        let mountPoint = URL(
            fileURLWithPath: "/Users/Shared/PXEase/WindowsSMB-Verify/\(UUID().uuidString)",
            isDirectory: true
        )
        let expectation = try MacOSSMBVerificationMountSourceExpectation.active(
            principal: MacOSWindowsSMBRoleAccountStore.stablePrincipal,
            serverAddress: IPv4Address("192.168.68.107"),
            shareName: shareName
        )
        let detacher = MacOSSMBVerificationMountDetacher(
            runner: runner,
            unmountExecutableURL: verificationWorkerExecutable,
            mountInspector: { _ in inspection.next() },
            confirmationAttempts: 1,
            confirmationDelay: .zero
        )

        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await detacher.detach(
                mountPoint,
                sourceExpectation: expectation,
                ownerUserID: 501
            )
        }
        let invocations = await runner.invocations
        #expect(invocations.count == 1)
        let request = try unmountRequest(from: try #require(invocations.first))
        #expect(request.mountPoint == mountPoint)
        #expect(request.expectedSource == source)
    }

    @Test("SMB recovery detach accepts only the exact durable share identity")
    func verificationRecoveryExpectationIsShareBound() async throws {
        let runner = SMBVerificationCommandRunner()
        let shareName = "PXEStudio-0123456789abcdef0123456789abcdef"
        let source = "//_pxesmbworker@192.168.68.107/\(shareName)"
        let inspection = SMBMountInspectionSequence([
            .mounted(fileSystemType: "smbfs", source: source),
            .absent,
        ])
        let mountPoint = URL(
            fileURLWithPath: "/Users/Shared/PXEase/WindowsSMB-Verify/\(UUID().uuidString)",
            isDirectory: true
        )
        let expectation = try MacOSSMBVerificationMountSourceExpectation.recovery(
            shareName: shareName
        )
        let detacher = MacOSSMBVerificationMountDetacher(
            runner: runner,
            unmountExecutableURL: verificationWorkerExecutable,
            mountInspector: { _ in inspection.next() },
            confirmationAttempts: 1,
            confirmationDelay: .zero
        )

        try await detacher.detach(
            mountPoint,
            sourceExpectation: expectation,
            ownerUserID: 501
        )
        let invocation = try #require(await runner.invocations.first)
        let request = try unmountRequest(from: invocation)
        #expect(request.mountPoint == mountPoint)
        #expect(request.expectedSource == source)
    }

    @Test("SMB recovery accepts an unmounted verification directory without issuing a command")
    func verificationRecoveryCanProveAlreadyDetached() async throws {
        let runner = SMBVerificationCommandRunner()
        let inspection = SMBMountInspectionSequence([.absent])
        let mountPoint = URL(
            fileURLWithPath: "/Users/Shared/PXEase/WindowsSMB-Verify/\(UUID().uuidString)",
            isDirectory: true
        )
        let detacher = MacOSSMBVerificationMountDetacher(
            runner: runner,
            unmountExecutableURL: verificationWorkerExecutable,
            mountInspector: { _ in inspection.next() },
            confirmationAttempts: 1,
            confirmationDelay: .zero
        )

        try detacher.requireAlreadyDetached(mountPoint)
        #expect(await runner.invocations.isEmpty)
    }

    @Test(
        "SMB recovery without a share identity refuses every exact mount or unavailable observation",
        arguments: [
            MacOSSMBVerificationMountObservation.unavailable,
            .mounted(
                fileSystemType: "smbfs",
                source: "//_pxesmbworker@192.168.68.107/PXEStudio-0123456789abcdef0123456789abcdef"
            ),
            .mounted(fileSystemType: "apfs", source: "/dev/disk3s1"),
        ]
    )
    func verificationRecoveryWithoutShareIdentityNeverUnmounts(
        _ observation: MacOSSMBVerificationMountObservation
    ) async throws {
        let runner = SMBVerificationCommandRunner()
        let inspection = SMBMountInspectionSequence([observation])
        let mountPoint = URL(
            fileURLWithPath: "/Users/Shared/PXEase/WindowsSMB-Verify/\(UUID().uuidString)",
            isDirectory: true
        )
        let detacher = MacOSSMBVerificationMountDetacher(
            runner: runner,
            unmountExecutableURL: verificationWorkerExecutable,
            mountInspector: { _ in inspection.next() },
            confirmationAttempts: 1,
            confirmationDelay: .zero
        )

        #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try detacher.requireAlreadyDetached(mountPoint)
        }
        #expect(await runner.invocations.isEmpty)
    }

    @Test("SMB direct detach budget stays inside session completion")
    func verificationDetachCommandBudgetsAreBounded() {
        #expect(MacOSSMBVerificationCommandBudget.directDetach == .seconds(15))
        #expect(MacOSSMBVerificationCommandBudget.directDetachAttempts == 2)
        #expect(.seconds(30) < Duration.seconds(45))
    }

    @Test("role-account lifecycle accepts only the fixed helper-owned identity")
    func roleAccountPrincipalIsExact() throws {
        let principal = MacOSWindowsSMBRoleAccountStore.stablePrincipal
        #expect(principal == "_pxesmbworker")
        try MacOSWindowsSMBRoleAccountStore.requireStablePrincipal(principal)
        #expect(throws: WindowsSMBSessionAdmissionFailure.requirementsRejected) {
            try MacOSWindowsSMBRoleAccountStore.requireStablePrincipal("terry")
        }
        #expect(throws: WindowsSMBSessionAdmissionFailure.requirementsRejected) {
            try MacOSWindowsSMBRoleAccountStore.requireStablePrincipal(
                "_pxesmb0123456789abcdef01234567"
            )
        }
    }

    @Test("native worker password change keeps the credential out of argv")
    func roleAccountPasswordChangeUsesStdinPrompt() {
        let arguments = MacOSWindowsSMBRoleAccountStore.passwordChangeArguments(
            for: MacOSWindowsSMBRoleAccountStore.stablePrincipal
        )
        #expect(arguments == [
            ".", "-passwd", "/Users/_pxesmbworker",
        ])
        #expect(!arguments.contains(where: { $0.count >= 64 }))
    }

    @Test("launchd disabled state parser accepts native output forms")
    func launchdDisabledStateParser() {
        #expect(MacOSSMBServiceController.parseDisabledState(
            "\"com.apple.smbd\" => disabled"
        ) == .disabled)
        #expect(MacOSSMBServiceController.parseDisabledState(
            "\"com.apple.smbd\" => false"
        ) == .enabled)
        #expect(MacOSSMBServiceController.parseDisabledState(
            "\"unrelated.service\" => disabled"
        ) == nil)
    }

    @Test("OpenDirectory create attributes are array-valued")
    func roleAccountAttributesUseOpenDirectoryCreateShape() throws {
        let generatedUUID = UUID()
        let attributes = MacOSWindowsSMBRoleAccountStore.recordAttributes(
            userID: 450,
            groupID: 499,
            generatedUUID: generatedUUID
        )

        #expect(attributes.count == 8)
        for value in attributes.values {
            let values = try #require(value as? [String])
            #expect(values.count == 1)
        }
        #expect((attributes[kODAttributeTypeUniqueID] as? [String]) == ["450"])
        #expect((attributes[kODAttributeTypePrimaryGroupID] as? [String]) == ["499"])
        #expect((attributes[kODAttributeTypeGUID] as? [String]) == [generatedUUID.uuidString])
        #expect((attributes["dsAttrTypeNative:IsHidden"] as? [String]) == ["1"])
        let auth = try #require(attributes[kODAttributeTypeAuthenticationAuthority] as? [String])
        #expect(auth.first?.contains("ShadowHash") == true)
        #expect(auth.first?.contains("SMB-NT") == true)
    }

    @Test("preparation stages survive their non-secret service-code round trip")
    func preparationStageRoundTrip() throws {
        for stage in WindowsSMBPreparationStage.allCases {
            let expected = WindowsSMBPreparationFailure(stage: stage)
            let decoded = try #require(
                WindowsSMBPreparationFailure(serviceErrorCode: expected.serviceErrorCode)
            )
            #expect(decoded == expected)
            #expect(decoded.localizedDescription.contains(stage.displayName))
        }
        #expect(WindowsSMBPreparationFailure(serviceErrorCode: "provider.failure") == nil)
    }

    @Test("UUID ACL lifecycle does not require a resolvable account name")
    func uuidACLLifecycle() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "PXEase-WindowsSMBACL-\(UUID().uuidString)",
            isDirectory: true
        ).standardizedFileURL.resolvingSymlinksInPath()
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: root) }

        var rawUUID = UUID().uuid
        let membershipStatus = withUnsafeMutableBytes(of: &rawUUID) { bytes in
            testMbrUIDToUUID(
                getuid(),
                bytes.bindMemory(to: UInt8.self).baseAddress!
            )
        }
        #expect(membershipStatus == 0)
        let identity = MacOSWindowsSMBRoleAccountIdentity(
            principal: "_pxesmb_nonexistent_\(UUID().uuidString.lowercased())",
            userID: getuid(),
            generatedUUID: UUID(uuid: rawUUID)
        )
        let dataFile = root.appendingPathComponent("install.wim")
        let formerlyExecutableFile = root.appendingPathComponent("setup.exe")
        try Data("data".utf8).write(to: dataFile)
        try Data("executable source data".utf8).write(to: formerlyExecutableFile)
        // Optical media commonly marks every file executable. The protected
        // SMB ACL deliberately classifies regular files as data-only and the
        // direct UUID ACE, rather than the owner mode, grants their read access.
        #expect(chmod(dataFile.path, mode_t(0o004)) == 0)
        #expect(chmod(formerlyExecutableFile.path, mode_t(0o005)) == 0)
        #expect(access(dataFile.path, R_OK) == -1)
        #expect(access(formerlyExecutableFile.path, R_OK) == -1)
        let grants = try MacOSWindowsSMBSessionACL.publicationGrants(at: root)
        #expect(grants.count == 3)
        #expect(grants.first?.item.path == root.path)
        #expect(grants.first?.access == .readDirectory)
        #expect(grants.contains { $0.item.path == dataFile.path && $0.access == .readFile })
        #expect(grants.contains {
            $0.item.path == formerlyExecutableFile.path && $0.access == .readFile
        })
        let manager = MacOSWindowsSMBSessionACL()

        try manager.install(identity: identity, grants: grants)
        #expect(access(dataFile.path, R_OK) == 0)
        #expect(access(formerlyExecutableFile.path, R_OK) == 0)
        #expect(access(formerlyExecutableFile.path, X_OK) == -1)
        #expect(access(dataFile.path, W_OK) == -1)
        #expect(access(formerlyExecutableFile.path, W_OK) == -1)
        try manager.install(identity: identity, grants: grants)
        try manager.remove(identity: identity, grants: grants)
        #expect(access(dataFile.path, R_OK) == -1)
        #expect(access(formerlyExecutableFile.path, R_OK) == -1)
        try manager.remove(identity: identity, grants: grants)
    }
}

private struct SMBVerificationCommandInvocation: Equatable, Sendable {
    let executablePath: String
    let arguments: [String]
    let timeout: Duration
}

private struct SMBUnmountOperationInvocation: Equatable, Sendable {
    let path: String
    let flags: Int32
}

private final class SMBUnmountOperationRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private let status: Int32
    private var recordedInvocations: [SMBUnmountOperationInvocation] = []

    init(status: Int32) {
        self.status = status
    }

    func call(path: String, flags: Int32) -> Int32 {
        lock.withLock {
            recordedInvocations.append(
                SMBUnmountOperationInvocation(path: path, flags: flags)
            )
            return status
        }
    }

    var invocations: [SMBUnmountOperationInvocation] {
        lock.withLock { recordedInvocations }
    }
}

private actor SMBVerificationCommandRunner: CommandRunning {
    private(set) var invocations: [SMBVerificationCommandInvocation] = []

    func run(
        executable: URL,
        arguments: [String],
        timeout: Duration
    ) async throws -> CommandResult {
        invocations.append(SMBVerificationCommandInvocation(
            executablePath: executable.path,
            arguments: arguments,
            timeout: timeout
        ))
        guard let modeIndex = arguments.firstIndex(
            of: "--windows-smb-verification-unmount"
        ), arguments.indices.contains(modeIndex + 1),
              let requestData = Data(base64Encoded: arguments[modeIndex + 1]) else {
            throw ServiceError.invalidConfiguration(
                "Expected a signed SMB verification unmount invocation"
            )
        }
        let request = try JSONDecoder().decode(
            WindowsSMBVerificationUnmountRequest.self,
            from: requestData
        )
        let result = WindowsSMBVerificationUnmountResult(
            sessionID: request.sessionID,
            mountPoint: request.mountPoint,
            detachedSource: request.expectedSource
        )
        return CommandResult(
            status: 0,
            standardOutput: try JSONEncoder().encode(result),
            standardError: Data()
        )
    }
}

private enum SMBVerificationScriptedOutcome: Sendable {
    case result(CommandResult)
    case timedOut
}

private actor SMBVerificationScriptedCommandRunner: CommandRunning {
    private(set) var invocations: [SMBVerificationCommandInvocation] = []
    private var outcomes: [SMBVerificationScriptedOutcome]

    init(outcomes: [SMBVerificationScriptedOutcome]) {
        self.outcomes = outcomes
    }

    func run(
        executable: URL,
        arguments: [String],
        timeout: Duration
    ) async throws -> CommandResult {
        invocations.append(SMBVerificationCommandInvocation(
            executablePath: executable.path,
            arguments: arguments,
            timeout: timeout
        ))
        guard !outcomes.isEmpty else {
            throw ServiceError.invalidConfiguration("Unexpected SMB verification command")
        }
        switch outcomes.removeFirst() {
        case .result(let result):
            return result
        case .timedOut:
            throw ServiceError.commandTimedOut(executable: executable.path)
        }
    }
}

private final class SMBMountInspectionSequence: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [MacOSSMBVerificationMountObservation]

    init(_ values: [MacOSSMBVerificationMountObservation]) {
        self.values = values
    }

    func next() -> MacOSSMBVerificationMountObservation {
        lock.withLock {
            guard !values.isEmpty else { return .absent }
            return values.removeFirst()
        }
    }
}

private actor SMBServiceCommandRunner: CommandRunning {
    private(set) var isLoaded: Bool
    private(set) var isDisabled: Bool
    private(set) var launchctlArguments: [[String]] = []
    private let ordering: SMBServiceOrderingRecorder?

    init(
        loaded: Bool,
        disabled: Bool,
        ordering: SMBServiceOrderingRecorder? = nil
    ) {
        isLoaded = loaded
        isDisabled = disabled
        self.ordering = ordering
    }

    func run(executable: URL, arguments: [String], timeout _: Duration) async throws -> CommandResult {
        if executable.lastPathComponent == "sysadminctl" {
            return result(output: "Guest account disabled.\n")
        }
        launchctlArguments.append(arguments)
        switch arguments.first {
        case "print":
            return result(status: isLoaded ? 0 : 113)
        case "print-disabled":
            let state = isDisabled ? "disabled" : "enabled"
            return result(output: "\"com.apple.smbd\" => \(state)\n")
        case "enable":
            ordering?.append("mutation:enable")
            isDisabled = false
        case "disable":
            ordering?.append("mutation:disable")
            isDisabled = true
        case "bootstrap":
            ordering?.append("mutation:bootstrap")
            isLoaded = true
        case "bootout":
            ordering?.append("mutation:bootout")
            isLoaded = false
        case "kickstart":
            ordering?.append("mutation:kickstart")
            break
        default:
            return result(status: 64)
        }
        return result()
    }

    func commandCount(named name: String) -> Int {
        launchctlArguments.count { $0.first == name }
    }

    private func result(status: Int32 = 0, output: String = "") -> CommandResult {
        CommandResult(
            status: status,
            standardOutput: Data(output.utf8),
            standardError: Data()
        )
    }
}

private final class SMBServiceOrderingRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String] = []

    var values: [String] {
        lock.withLock { storage }
    }

    func append(_ value: String) {
        lock.withLock { storage.append(value) }
    }
}

private actor SMBServicePortProbe: WindowsSMBTCPPortProbing {
    let isReady: Bool
    private(set) var addresses: [String] = []

    init(isReady: Bool) { self.isReady = isReady }

    func canConnect(address: String, port: UInt16) async -> Bool {
        #expect(port == 445)
        addresses.append(address)
        return isReady
    }
}
