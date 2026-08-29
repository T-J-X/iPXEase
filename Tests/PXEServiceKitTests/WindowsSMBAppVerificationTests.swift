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

    private func makeChallenge() throws -> DaemonWindowsSMBVerificationChallenge {
        let admission = try makeAdmission()
        let challengeID = UUID()
        return try DaemonWindowsSMBVerificationChallenge(
            challengeID: challengeID,
            admission: admission,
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
