import CryptoKit
import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("App-attributed Windows SMB verification")
struct WindowsSMBAppVerificationTests {
    @Test("challenge and proof remain exactly bound across Codable")
    func challengeProofRoundTrip() throws {
        let challenge = try makeChallenge()
        let proof = try makeProof(for: challenge)
        try proof.validate(for: challenge)

        let encodedChallenge = try JSONEncoder().encode(challenge)
        let decodedChallenge = try JSONDecoder().decode(
            DaemonWindowsSMBVerificationChallenge.self,
            from: encodedChallenge
        )
        try decodedChallenge.validate()
        #expect(decodedChallenge == challenge)

        let encodedProof = try JSONEncoder().encode(proof)
        let decodedProof = try JSONDecoder().decode(
            DaemonWindowsSMBVerificationProof.self,
            from: encodedProof
        )
        try decodedProof.validate(for: decodedChallenge)
        #expect(decodedProof == proof)
    }

    @Test("proof rejects another valid challenge identity")
    func proofRejectsAnotherChallenge() throws {
        let challenge = try makeChallenge()
        let proof = try DaemonWindowsSMBVerificationProof(
            challengeID: UUID(),
            sessionID: challenge.admission.sessionID,
            readProofs: try challenge.readProbes.map {
                try DaemonWindowsSMBReadProbeProof(
                    probeID: $0.probeID,
                    relativePath: $0.relativePath,
                    byteCount: $0.byteCount,
                    sha256: String(repeating: "a", count: 64)
                )
            },
            setupSourceReadAccessErrno: 0,
            writeProbeErrno: EROFS
        )

        #expect(throws: ServiceError.self) {
            try proof.validate(for: challenge)
        }
    }

    @Test("proof rejects a mounted client without Setup source read access")
    func proofRejectsSetupSourceReadDenial() throws {
        let challenge = try makeChallenge()
        #expect(throws: ServiceError.self) {
            _ = try DaemonWindowsSMBVerificationProof(
                challengeID: challenge.challengeID,
                sessionID: challenge.admission.sessionID,
                readProofs: challenge.readProbes.map {
                    try DaemonWindowsSMBReadProbeProof(
                        probeID: $0.probeID,
                        relativePath: $0.relativePath,
                        byteCount: $0.byteCount,
                        sha256: String(repeating: "a", count: 64)
                    )
                },
                setupSourceReadAccessErrno: EACCES,
                writeProbeErrno: EROFS
            )
        }
    }

    @Test("challenge rejects paths outside the fixed verification root")
    func challengeRejectsAnotherMountRoot() throws {
        let admission = try makeAdmission()
        let probes = try makeProbes()
        #expect(throws: ServiceError.self) {
            _ = try DaemonWindowsSMBVerificationChallenge(
                challengeID: UUID(),
                admission: admission,
                serverAddress: try IPv4Address("192.168.68.107"),
                mountPoint: URL(fileURLWithPath: "/tmp/\(admission.sessionID.uuidString)"),
                readProbes: probes,
                writeProbeRelativePath: ".pxease-read-only-probe-invalid",
                expiresAt: Date().addingTimeInterval(60)
            )
        }
    }

    @Test("protected-source digests are bounded and reject symbolic links")
    func protectedSourceDigest() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "PXEase-SMB-App-Proof-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }

        let contents = Data("bounded protected Windows source".utf8)
        let file = root.appendingPathComponent("source")
        try contents.write(to: file)
        let digest = try WindowsSMBVerificationFileDigester.digest(
            at: file,
            expectedByteCount: Int64(contents.count),
            noFollow: true
        )
        #expect(digest == Data(SHA256.hash(data: contents)))

        let link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        #expect(throws: WindowsSMBVerificationFileDigestFailure.self) {
            _ = try WindowsSMBVerificationFileDigester.digest(
                at: link,
                expectedByteCount: Int64(contents.count),
                noFollow: true
            )
        }
    }

    @Test("two-phase XPC surface uses separate request kinds")
    func twoPhaseXPCSurface() throws {
        let challenge = try makeChallenge()
        let request = DaemonXPCRequest(
            payload: .prepareWindowsSMBSession(
                DaemonWindowsSMBSessionPreparePayload(
                    request: try WindowsSMBSessionAdmissionRequest(
                        sessionID: challenge.admission.sessionID,
                        shareName: challenge.admission.shareName,
                        serverAddress: try IPv4Address("192.168.68.107"),
                        clientBinding: challenge.admission.clientBinding,
                        expiresAt: challenge.admission.expiresAt
                    ),
                    sourceDirectory: URL(fileURLWithPath: "/tmp/windows-source")
                )
            )
        )
        let response = DaemonXPCResponse.success(
            for: request,
            payload: .windowsSMBSessionVerificationRequired(challenge)
        )
        try request.validate()
        try response.validate(for: request)
        #expect(request.kind == .prepareWindowsSMBSession)

        let completion = DaemonWindowsSMBSessionCompletePayload(
            admission: challenge.admission,
            proof: try makeProof(for: challenge)
        )
        let completionRequest = DaemonXPCRequest(
            payload: .completeWindowsSMBSession(completion)
        )
        try completionRequest.validate()
        #expect(completionRequest.kind == .completeWindowsSMBSession)
        #expect(RunnerSurface.supports(.completeWindowsSMBSession))
        #expect(completionRequest.kind.workClass == .mutation)
    }

    @Test("completed two-phase verification preserves qualification evidence postconditions")
    func completionEvidencePostconditions() {
        #expect(
            WindowsSMBAppVerificationContract.completedVerificationEvidenceMarkers == [
                "authenticated SMB Setup topology verified",
                "authenticated SMB Setup source read permission verified",
                "authenticated boot/BCD one-byte read verified",
                "authenticated SMB read-only write rejection verified",
            ]
        )
    }

    @Test("owner app preserves the Build 95 normal Disk Arbitration detach first")
    func ownerAppUsesBuild95NormalDetachFirst() async throws {
        let challenge = try makeChallenge()
        let source = "//_pxesmbworker@192.168.68.107/\(challenge.admission.shareName)"
        let inspection = AppAttributedMountInspectionSequence([
            .mounted(fileSystemType: "smbfs", source: source, readOnly: true),
            .absent,
        ])
        let runner = AppAttributedDetachCommandRunner(outcomes: [
            .result(CommandResult(
                status: 0,
                standardOutput: Data(),
                standardError: Data()
            )),
        ])
        let detacher = WindowsSMBAppAttributedMountDetacher(
            runner: runner,
            mountInspector: { _ in inspection.next() },
            confirmationAttempts: 1,
            confirmationDelay: .zero
        )

        try await detacher.detach(challenge)

        let invocations = await runner.invocations
        #expect(invocations == [
            AppAttributedDetachCommandInvocation(
                executablePath: "/usr/sbin/diskutil",
                arguments: ["unmount", challenge.mountPoint.path],
                timeout: .seconds(20)
            ),
        ])
    }

    @Test("owner app force-detaches only the unchanged read-only proof mount")
    func ownerAppBoundsExactReadOnlyForceFallback() async throws {
        let challenge = try makeChallenge()
        let source = "//_pxesmbworker@192.168.68.107/\(challenge.admission.shareName)"
        let inspection = AppAttributedMountInspectionSequence([
            .mounted(fileSystemType: "smbfs", source: source, readOnly: true),
            .mounted(fileSystemType: "smbfs", source: source, readOnly: true),
            .mounted(fileSystemType: "smbfs", source: source, readOnly: true),
            .absent,
        ])
        let runner = AppAttributedDetachCommandRunner(outcomes: [
            .timedOut,
            .result(CommandResult(
                status: 0,
                standardOutput: Data(),
                standardError: Data()
            )),
        ])
        let detacher = WindowsSMBAppAttributedMountDetacher(
            runner: runner,
            mountInspector: { _ in inspection.next() },
            confirmationAttempts: 1,
            confirmationDelay: .zero
        )

        try await detacher.detach(challenge)

        let invocations = await runner.invocations
        #expect(invocations.count == 2)
        #expect(invocations[0].arguments == ["unmount", challenge.mountPoint.path])
        #expect(invocations[0].timeout == .seconds(20))
        #expect(invocations[1].arguments == [
            "unmount", "force", challenge.mountPoint.path,
        ])
        #expect(invocations[1].timeout == .seconds(60))
        #expect(invocations.filter { $0.arguments.contains("force") }.count == 1)
    }

    @Test("owner app refuses a source race before its force fallback")
    func ownerAppRefusesSourceRaceBeforeForce() async throws {
        let challenge = try makeChallenge()
        let source = "//_pxesmbworker@192.168.68.107/\(challenge.admission.shareName)"
        let changedSource = "//_pxesmbworker@192.168.68.107/PXEStudio-fedcba9876543210fedcba9876543210"
        let inspection = AppAttributedMountInspectionSequence([
            .mounted(fileSystemType: "smbfs", source: source, readOnly: true),
            .mounted(fileSystemType: "smbfs", source: changedSource, readOnly: true),
        ])
        let runner = AppAttributedDetachCommandRunner(outcomes: [.timedOut])
        let detacher = WindowsSMBAppAttributedMountDetacher(
            runner: runner,
            mountInspector: { _ in inspection.next() },
            confirmationAttempts: 1,
            confirmationDelay: .zero
        )

        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await detacher.detach(challenge)
        }
        #expect(await runner.invocations.count == 1)
    }

    @Test("owner app refuses a writable verification mount without a command")
    func ownerAppRefusesWritableMount() async throws {
        let challenge = try makeChallenge()
        let source = "//_pxesmbworker@192.168.68.107/\(challenge.admission.shareName)"
        let runner = AppAttributedDetachCommandRunner(outcomes: [])
        let detacher = WindowsSMBAppAttributedMountDetacher(
            runner: runner,
            mountInspector: { _ in
                .mounted(fileSystemType: "smbfs", source: source, readOnly: false)
            },
            confirmationAttempts: 1,
            confirmationDelay: .zero
        )

        await #expect(throws: WindowsSMBSessionAdmissionFailure.cleanupIncomplete) {
            try await detacher.detach(challenge)
        }
        #expect(await runner.invocations.isEmpty)
    }

    private func makeChallenge() throws -> DaemonWindowsSMBVerificationChallenge {
        let admission = try makeAdmission()
        let challengeID = UUID()
        return try DaemonWindowsSMBVerificationChallenge(
            challengeID: challengeID,
            admission: admission,
            serverAddress: try IPv4Address("192.168.68.107"),
            mountPoint: URL(
                fileURLWithPath: "/Users/Shared/PXEase/WindowsSMB-Verify/\(admission.sessionID.uuidString)",
                isDirectory: true
            ),
            readProbes: try makeProbes(),
            writeProbeRelativePath: WindowsSMBAppVerificationContract.writeProbePath(
                challengeID: challengeID
            ),
            expiresAt: Date().addingTimeInterval(60)
        )
    }

    private func makeAdmission() throws -> WindowsSMBSessionAdmission {
        try WindowsSMBSessionAdmission(
            sessionID: UUID(),
            shareName: "PXEStudio-0123456789abcdef0123456789abcdef",
            principal: MacOSWindowsSMBRoleAccountStore.stablePrincipal,
            clientBinding: "525400600754",
            credentialReference: UUID(),
            expiresAt: Date().addingTimeInterval(600)
        )
    }

    private func makeProbes() throws -> [DaemonWindowsSMBReadProbeChallenge] {
        try [
            DaemonWindowsSMBReadProbeChallenge(
                probeID: UUID(),
                relativePath: "boot/bcd",
                byteCount: 32
            ),
            DaemonWindowsSMBReadProbeChallenge(
                probeID: UUID(),
                relativePath: "setup.exe",
                byteCount: 64
            ),
        ]
    }

    private func makeProof(
        for challenge: DaemonWindowsSMBVerificationChallenge
    ) throws -> DaemonWindowsSMBVerificationProof {
        try DaemonWindowsSMBVerificationProof(
            challengeID: challenge.challengeID,
            sessionID: challenge.admission.sessionID,
            readProofs: challenge.readProbes.map {
                try DaemonWindowsSMBReadProbeProof(
                    probeID: $0.probeID,
                    relativePath: $0.relativePath,
                    byteCount: $0.byteCount,
                    sha256: String(repeating: "a", count: 64)
                )
            },
            setupSourceReadAccessErrno: 0,
            writeProbeErrno: EROFS
        )
    }
}

private struct AppAttributedDetachCommandInvocation: Equatable, Sendable {
    let executablePath: String
    let arguments: [String]
    let timeout: Duration
}

private enum AppAttributedDetachCommandOutcome: Sendable {
    case result(CommandResult)
    case timedOut
}

private actor AppAttributedDetachCommandRunner: CommandRunning {
    private(set) var invocations: [AppAttributedDetachCommandInvocation] = []
    private var outcomes: [AppAttributedDetachCommandOutcome]

    init(outcomes: [AppAttributedDetachCommandOutcome]) {
        self.outcomes = outcomes
    }

    func run(
        executable: URL,
        arguments: [String],
        timeout: Duration
    ) async throws -> CommandResult {
        invocations.append(AppAttributedDetachCommandInvocation(
            executablePath: executable.path,
            arguments: arguments,
            timeout: timeout
        ))
        guard !outcomes.isEmpty else {
            throw ServiceError.invalidConfiguration(
                "Unexpected app-attributed detach command"
            )
        }
        switch outcomes.removeFirst() {
        case .result(let result):
            return result
        case .timedOut:
            throw ServiceError.commandTimedOut(executable: executable.path)
        }
    }
}

private final class AppAttributedMountInspectionSequence: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [WindowsSMBAppAttributedMountObservation]

    init(_ values: [WindowsSMBAppAttributedMountObservation]) {
        self.values = values
    }

    func next() -> WindowsSMBAppAttributedMountObservation {
        lock.withLock {
            guard !values.isEmpty else { return .unavailable }
            return values.removeFirst()
        }
    }
}
