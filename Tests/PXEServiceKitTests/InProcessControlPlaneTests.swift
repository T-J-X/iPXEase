import Foundation
import Testing
@testable import PXEServiceKit
import PXECore

@Suite("In-process control plane entry", .serialized)
struct InProcessControlPlaneTests {
    private func makeRuntime() async throws -> DaemonServiceRuntime {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-inprocess-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let runtime = DaemonServiceRuntime(baseRoot: root)
        await runtime.disableSensitiveReadAuthorizationForTesting()
        return runtime
    }

    @Test("snapshot request round-trips through the in-process entry")
    func snapshotRoundTripsInProcess() async throws {
        let runtime = try await makeRuntime()
        let request = DaemonXPCRequest(
            commandID: UUID(),
            correlationID: UUID(),
            issuedAt: Date(),
            deadline: Date().addingTimeInterval(60),
            payload: .snapshot(PXECore.SnapshotRequest())
        )
        let response = try await runtime.executeInProcess(request)
        let payload = try response.successPayload(for: request)
        guard case .snapshot(let snapshot) = payload else {
            Issue.record("expected a snapshot payload")
            return
        }
        #expect(snapshot.state == .stopped)
        #expect(snapshot.images.isEmpty)
    }

    @Test("in-process entry throws the decoded business error")
    func businessFailureThrowsDTO() async throws {
        let runtime = try await makeRuntime()
        // start() with no interface configuration is rejected by validation.
        let request = DaemonXPCRequest(
            commandID: UUID(),
            correlationID: UUID(),
            issuedAt: Date(),
            deadline: Date().addingTimeInterval(60),
            payload: .start(DaemonStartPayload(
                interfaceName: "",
                address: "",
                httpPort: 9090,
                proxyModeOnly: true
            ))
        )
        do {
            _ = try await runtime.executeInProcess(request)
            Issue.record("expected the in-process entry to throw")
        } catch let error as PXECore.ServiceErrorDTO {
            #expect(!error.code.isEmpty)
        }
    }

    @Test("in-process entry maps validation failures to the transport DTO")
    func invalidRequestIsRejected() async throws {
        let runtime = try await makeRuntime()
        let request = DaemonXPCRequest(
            commandID: UUID(),
            correlationID: UUID(),
            issuedAt: Date(),
            // Deadline in the past fails validation.
            deadline: Date().addingTimeInterval(-10),
            payload: .snapshot(PXECore.SnapshotRequest())
        )
        do {
            _ = try await runtime.executeInProcess(request)
            Issue.record("expected validation to reject the stale deadline")
        } catch {
            // The stale deadline is rejected either request-side (mapped DTO
            // code invalidDeadline) or response-side (the response contract
            // check throws deadlineExceeded before payload inspection).
            #expect(
                (error as? PXECore.ServiceErrorDTO)?.code == "invalidDeadline"
                    || error is DaemonXPCContractError
            )
        }
    }
}
