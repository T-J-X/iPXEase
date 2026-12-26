import Foundation
import Testing
@testable import PXEServiceKit

@Suite("Trusted Local Test Boot guardian protocol")
struct LocalTestGuardianProtocolTests {
    private let nonce = UUID()
    private var owner: LocalTestClientProcessIdentity {
        .init(processIdentifier: 100, parentProcessIdentifier: 99, effectiveUserIdentifier: 501,
            startTimeSeconds: 10, startTimeMicroseconds: 20, executablePath: "/fixture/IPXease")
    }
    private var line: String { "READY\t1\t\(nonce.uuidString)\t101\t100\t501\t11\t30\t102\t101\t501\t11\t40" }
    @Test("the registered gate retains exact microsecond birth and parent chain")
    func readyKeepsBirth() throws {
        let result = try LocalTestGuardianProtocol.ready(line, nonce: nonce, owner: owner, executablePath: "/fixture/supervisor")
        #expect(result.guardian.startTimeMicroseconds == 30)
        #expect(result.gatedChild.startTimeMicroseconds == 40)
        try LocalTestGuardianProtocol.executed("EXECUTED\t1\t\(nonce.uuidString)\t102", ready: result)
        #expect(throws: ServiceError.self) {
            try LocalTestGuardianProtocol.executed("EXECUTED\t1\t\(UUID().uuidString)\t102", ready: result)
        }
    }
    @Test("foreign, malformed and oversized responses cannot nominate a child", arguments: [0, 1, 2, 3])
    func rejectsInvalid(_ variant: Int) {
        let value: String
        switch variant {
        case 0: value = line.replacingOccurrences(of: nonce.uuidString, with: UUID().uuidString)
        case 1: value = line.replacingOccurrences(of: "\t102\t101\t", with: "\t102\t999\t")
        case 2: value = line + "\nEXECUTED\t1"
        default: value = String(repeating: "x", count: 513)
        }
        #expect(throws: ServiceError.self) {
            _ = try LocalTestGuardianProtocol.ready(value, nonce: nonce, owner: owner, executablePath: "/fixture/supervisor")
        }
    }
}
