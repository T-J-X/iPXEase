import CryptoKit
import Foundation
import Testing
@testable import PXEServiceKit

@Suite("WinPE optional-component planning")
struct WinPEOptionalComponentTests {
    @Test("PowerShell expands to a stable dependency-first servicing order")
    func resolvesDependencies() throws {
        let powerShell = WinPEOptionalComponentID(rawValue: "WinPE-PowerShell")!
        let resolved = try WinPEOptionalComponentDependencyResolver()
            .resolve(requested: [powerShell])
            .map(\.id.rawValue)

        #expect(resolved == [
            "WinPE-WMI",
            "WinPE-NetFX",
            "WinPE-Scripting",
            "WinPE-PowerShell",
        ])
    }

    @Test("servicing plans reject a CAB whose bytes do not match its bound hash")
    func rejectsHashMismatch() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let cab = root.appendingPathComponent("WinPE-WMI.cab")
        try Data("cab fixture".utf8).write(to: cab)
        let artifact = try WinPECABArtifact(
            componentID: WinPEOptionalComponentID(rawValue: "WinPE-WMI")!,
            url: cab,
            sha256: String(repeating: "0", count: 64)
        )
        let plan = try WinPEServicingPlan(
            architecture: .amd64,
            sourceRoot: root,
            requested: [artifact.componentID],
            artifacts: [artifact]
        )

        #expect(throws: WinPEOptionalComponentError.self) {
            try plan.validateArtifacts()
        }
    }

    @Test("servicing plans accept an exact contained hash-bound CAB")
    func acceptsExactArtifact() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let bytes = Data("exact cab fixture".utf8)
        let cab = root.appendingPathComponent("WinPE-WMI.cab")
        try bytes.write(to: cab)
        let sha256 = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let artifact = try WinPECABArtifact(
            componentID: WinPEOptionalComponentID(rawValue: "WinPE-WMI")!,
            url: cab,
            sha256: sha256
        )
        let plan = try WinPEServicingPlan(
            architecture: .amd64,
            sourceRoot: root,
            requested: [artifact.componentID],
            artifacts: [artifact]
        )

        try plan.validateArtifacts()
        #expect(plan.steps.map(\.componentID) == [artifact.componentID])
    }

    @Test("native TLS pins require canonical lowercase SHA-256")
    func validatesTLSPinShape() throws {
        let valid = try NativeTLSCertificatePin(sha256: String(repeating: "a", count: 64))
        #expect(valid.sha256.count == 64)
        #expect(throws: NativeTLSTransportError.self) {
            try NativeTLSCertificatePin(sha256: String(repeating: "A", count: 64))
        }
    }
}
