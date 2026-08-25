import Foundation
import PXECore
import Testing

@Suite("Windows SMB wire contract")
struct WindowsSMBWireContractTests {
    @Test("keeps the broker route and associated data stable")
    func stableRequestIdentity() {
        let sessionID = UUID(uuidString: "C0B6B013-1CB5-4B3F-805D-65DBEB2FB65C")!
        #expect(
            WindowsSMBWireContract.brokerRoute(for: sessionID)
                == "/v1/windows-smb-handoff/C0B6B013-1CB5-4B3F-805D-65DBEB2FB65C"
        )
        #expect(
            String(
                data: WindowsSMBWireContract.associatedData(
                    sessionID: sessionID,
                    clientBinding: "525400600735",
                    serverAddress: "192.168.68.107",
                    shareName: "PXEStudio-abc"
                ),
                encoding: .utf8
            )
            == "PXEase-Windows-SMB-v1\nC0B6B013-1CB5-4B3F-805D-65DBEB2FB65C\n525400600735\n192.168.68.107\nPXEStudio-abc"
        )
        #expect(
            WindowsSMBWireContract.unc(
                serverAddress: "192.168.68.107",
                shareName: "PXEStudio-abc"
            ) == "\\\\192.168.68.107\\PXEStudio-abc"
        )
    }

    @Test("round trips the versioned length-prefixed credential payload")
    func credentialPayloadRoundTrip() throws {
        let encoded = try WindowsSMBWireContract.encodeCredentialPayload(
            principal: "_pxesmbworker",
            password: "example-password",
            unc: "\\\\192.168.68.107\\PXEStudio-abc"
        )
        #expect(encoded.first == WindowsSMBWireContract.protocolVersion)
        #expect(
            try WindowsSMBWireContract.decodeCredentialPayload(encoded)
                == .init(
                    principal: "_pxesmbworker",
                    password: "example-password",
                    unc: "\\\\192.168.68.107\\PXEStudio-abc"
                )
        )
    }

    @Test("rejects malformed or unsafe payloads")
    func rejectsMalformedPayloads() throws {
        #expect(throws: WindowsSMBWireContract.ContractError.self) {
            try WindowsSMBWireContract.encodeCredentialPayload(
                principal: "_pxesmbworker",
                password: "bad\npassword",
                unc: "\\\\192.168.68.107\\PXEStudio-abc"
            )
        }
        #expect(throws: WindowsSMBWireContract.ContractError.self) {
            try WindowsSMBWireContract.encodeCredentialPayload(
                principal: "worker with spaces",
                password: "example-password",
                unc: "\\\\192.168.68.107\\PXEStudio-abc"
            )
        }
        #expect(throws: WindowsSMBWireContract.ContractError.self) {
            try WindowsSMBWireContract.encodeCredentialPayload(
                principal: "_pxesmbworker",
                password: "example-password",
                unc: "not-a-UNC"
            )
        }
        #expect(throws: WindowsSMBWireContract.ContractError.self) {
            try WindowsSMBWireContract.decodeCredentialPayload(Data([2, 0, 1, 65]))
        }
    }
}
