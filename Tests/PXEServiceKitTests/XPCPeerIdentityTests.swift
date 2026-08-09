import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Bounded local XPC peer identity")
struct XPCPeerIdentityTests {
    private let applicationHash = String(repeating: "a", count: 40)
    private let helperHash = String(repeating: "b", count: 40)

    private func pair() -> XPCPeerPairManifest {
        XPCPeerPairManifest(
            applicationIdentifier: XPCPeerIdentityContract.applicationIdentifier,
            applicationCDHash: applicationHash,
            helperIdentifier: XPCPeerIdentityContract.helperIdentifier,
            helperCDHash: helperHash
        )
    }

    @Test("local requirement binds the exact ad-hoc peer and rejects identity drift")
    func exactLocalPairing() throws {
        let application = XPCStaticCodeIdentity(
            identifier: XPCPeerIdentityContract.applicationIdentifier,
            teamIdentifier: nil,
            cdHash: applicationHash,
            signatureFlags: 0x0002
        )
        let helper = XPCStaticCodeIdentity(
            identifier: XPCPeerIdentityContract.helperIdentifier,
            teamIdentifier: nil,
            cdHash: helperHash,
            signatureFlags: 0x0002
        )

        let requirement = try XPCPeerIdentityContract.localRequirement(
            current: application,
            peerRole: .helper,
            inspectedPeer: helper,
            pair: pair()
        )
        #expect(requirement == "cdhash H\"\(helperHash)\"")

        let wrongHash = XPCStaticCodeIdentity(
            identifier: helper.identifier,
            teamIdentifier: nil,
            cdHash: String(repeating: "c", count: 40),
            signatureFlags: helper.signatureFlags
        )
        #expect(throws: ServiceError.self) {
            _ = try XPCPeerIdentityContract.localRequirement(
                current: application,
                peerRole: .helper,
                inspectedPeer: wrongHash,
                pair: pair()
            )
        }

        let teamSigned = XPCStaticCodeIdentity(
            identifier: helper.identifier,
            teamIdentifier: "TEAMIDENT1",
            cdHash: helperHash,
            signatureFlags: 0
        )
        #expect(throws: ServiceError.self) {
            _ = try XPCPeerIdentityContract.localRequirement(
                current: application,
                peerRole: .helper,
                inspectedPeer: teamSigned,
                pair: pair()
            )
        }
    }

    @Test("linker-only, unsigned, missing-peer, and malformed pair states fail closed")
    func unsafeLocalStatesFailClosed() throws {
        let application = XPCStaticCodeIdentity(
            identifier: XPCPeerIdentityContract.applicationIdentifier,
            teamIdentifier: nil,
            cdHash: applicationHash,
            signatureFlags: 0x0002
        )
        let helper = XPCStaticCodeIdentity(
            identifier: XPCPeerIdentityContract.helperIdentifier,
            teamIdentifier: nil,
            cdHash: helperHash,
            signatureFlags: 0x0002
        )

        #expect(throws: ServiceError.self) {
            _ = try XPCPeerIdentityContract.localRequirement(
                current: application,
                peerRole: .helper,
                inspectedPeer: nil,
                pair: pair()
            )
        }

        let linkerSigned = XPCStaticCodeIdentity(
            identifier: helper.identifier,
            teamIdentifier: nil,
            cdHash: helperHash,
            signatureFlags: 0x20000
        )
        #expect(throws: ServiceError.self) {
            _ = try XPCPeerIdentityContract.localRequirement(
                current: application,
                peerRole: .helper,
                inspectedPeer: linkerSigned,
                pair: pair()
            )
        }

        var malformed = pair()
        malformed.applicationCDHash = malformed.applicationCDHash.uppercased()
        #expect(throws: ServiceError.self) {
            try malformed.validate()
        }
    }

    @Test("protected pair loader requires an owner-controlled directory and regular file")
    func protectedPairLoader() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxease-peer-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        let manifestURL = root.appendingPathComponent("peer-pair.plist")
        let data = try PropertyListEncoder().encode(pair())
        try data.write(to: manifestURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: manifestURL.path)

        let loaded = try XPCProtectedPairLoader.load(from: manifestURL, trustedOwner: geteuid())
        #expect(loaded == pair())

        try FileManager.default.setAttributes([.posixPermissions: 0o602], ofItemAtPath: manifestURL.path)
        #expect(throws: ServiceError.self) {
            _ = try XPCProtectedPairLoader.load(from: manifestURL, trustedOwner: geteuid())
        }
    }
}
