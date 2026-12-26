import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Fresh unissued SMB verification credential")
struct WindowsSMBFreshVerificationCredentialTests {
    @Test("the exact freshly provisioned unissued admission can be verified repeatedly")
    func unchangedSession() throws {
        let fixture = try Fixture()
        for _ in 0..<3 {
            try fixture.binding.validate(
                admission: fixture.admission,
                record: fixture.record,
                retainedRoleIdentity: fixture.role,
                observedRoleIdentity: fixture.role,
                hasRetainedGrants: true,
                now: fixture.now
            )
        }
    }

    @Test("probation cannot reauthorize changed or issued session material", arguments: [
        "password", "token", "claimedKey", "principal", "share", "server", "client",
        "lifetime", "expired", "admission", "retainedRole", "observedRole", "grants",
    ])
    func changedSessionIsTerminal(mutation: String) throws {
        let fixture = try Fixture()
        var record = fixture.record
        var admission = fixture.admission
        var retained: MacOSWindowsSMBRoleAccountIdentity? = fixture.role
        var observed: MacOSWindowsSMBRoleAccountIdentity? = fixture.role
        var now = fixture.now
        var hasGrants = true
        switch mutation {
        case "password": record.password = String(repeating: "b", count: 64)
        case "token": record.token = Data(repeating: 1, count: 32)
        case "claimedKey": record.claimedClientPublicKey = Data(repeating: 1, count: 32)
        case "principal": record = fixture.makeRecord(principal: "another")
        case "share": record = fixture.makeRecord(shareName: "PXEStudio-other")
        case "server": record = fixture.makeRecord(serverAddress: "192.168.68.108")
        case "client": record = fixture.makeRecord(clientBinding: "112233445566")
        case "lifetime": record = fixture.makeRecord(expiresAt: fixture.admission.expiresAt.addingTimeInterval(1))
        case "expired": now = fixture.admission.expiresAt
        case "admission":
            admission = try WindowsSMBSessionAdmission(
                sessionID: fixture.admission.sessionID,
                shareName: fixture.admission.shareName,
                principal: fixture.admission.principal,
                clientBinding: fixture.admission.clientBinding,
                credentialReference: UUID(),
                expiresAt: fixture.admission.expiresAt
            )
        case "retainedRole": retained = nil
        case "observedRole":
            observed = MacOSWindowsSMBRoleAccountIdentity(
                principal: fixture.role.principal, userID: fixture.role.userID, generatedUUID: UUID()
            )
        case "grants": hasGrants = false
        default: throw ServiceError.invalidConfiguration("Unexpected credential-test mutation.")
        }
        #expect(throws: WindowsSMBSessionAdmissionFailure.providerUnavailable) {
            try fixture.binding.validate(
                admission: admission,
                record: record,
                retainedRoleIdentity: retained,
                observedRoleIdentity: observed,
                hasRetainedGrants: hasGrants,
                now: now
            )
        }
    }

    private struct Fixture {
        let now = Date(timeIntervalSince1970: 1_000)
        let admission: WindowsSMBSessionAdmission
        let role: MacOSWindowsSMBRoleAccountIdentity

        init() throws {
            let sessionID = UUID()
            admission = try WindowsSMBSessionAdmission(
                sessionID: sessionID,
                shareName: "PXEStudio-\(sessionID.uuidString.replacingOccurrences(of: "-", with: "").lowercased())",
                principal: "_pxesmbworker",
                clientBinding: "aabbccddeeff",
                credentialReference: UUID(),
                expiresAt: now.addingTimeInterval(300)
            )
            role = MacOSWindowsSMBRoleAccountIdentity(
                principal: "_pxesmbworker", userID: 450, generatedUUID: UUID()
            )
        }

        var binding: WindowsSMBFreshVerificationCredentialBinding {
            WindowsSMBFreshVerificationCredentialBinding(
                admission: admission,
                serverAddress: "192.168.68.107",
                password: String(repeating: "a", count: 64),
                roleIdentity: role
            )
        }

        var record: WindowsSMBCredentialVault.Record { makeRecord() }

        func makeRecord(
            principal: String? = nil,
            shareName: String? = nil,
            serverAddress: String? = nil,
            clientBinding: String? = nil,
            expiresAt: Date? = nil
        ) -> WindowsSMBCredentialVault.Record {
            WindowsSMBCredentialVault.Record(
                principal: principal ?? admission.principal,
                password: String(repeating: "a", count: 64),
                serverAddress: serverAddress ?? "192.168.68.107",
                shareName: shareName ?? admission.shareName,
                clientBinding: clientBinding ?? admission.clientBinding,
                expiresAt: expiresAt ?? admission.expiresAt,
                token: nil,
                claimedClientPublicKey: nil
            )
        }
    }
}
