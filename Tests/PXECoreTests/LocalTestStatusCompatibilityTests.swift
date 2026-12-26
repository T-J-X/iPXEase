import Foundation
import PXECore
import Testing

@Suite("Local Test Boot status compatibility")
struct LocalTestStatusCompatibilityTests {
    @Test("a predecessor status omitting cleanup detail remains readable")
    func predecessorStatus() throws {
        let bytes = Data(#"{"evidenceRoot":null,"running":false,"qemuPID":null,"serialTail":"retained","startedAt":null}"#.utf8)
        let status = try JSONDecoder().decode(TestClientStatus.self, from: bytes)
        #expect(status.cleanupDetail == nil)
        #expect(status.serialTail == "retained")
    }

    @Test("a stopped client can retain an actionable cleanup failure")
    func cleanupFailureRoundTrip() throws {
        let status = TestClientStatus(evidenceRoot: nil, running: false, qemuPID: nil,
            serialTail: "", startedAt: nil, cleanupDetail: "Network cleanup remains owned.")
        let decoded = try JSONDecoder().decode(TestClientStatus.self,
            from: JSONEncoder().encode(status))
        #expect(!decoded.running)
        #expect(decoded.cleanupDetail == status.cleanupDetail)
    }
}
