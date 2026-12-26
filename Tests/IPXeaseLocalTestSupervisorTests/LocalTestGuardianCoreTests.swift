import Foundation
import IPXeaseLocalTestSupervisorCore
import XCTest

final class LocalTestGuardianCoreTests: XCTestCase {
    private let nonce = "D362A80E-17A1-44B6-9A98-87CD3810D3B9"

    func testCommandsRequireExactNonceAndCompleteGrammar() {
        XCTAssertEqual(command("EXECUTE\t\(nonce)"), IPX_GUARDIAN_COMMAND_EXECUTE)
        XCTAssertEqual(command("STOP\t\(nonce)"), IPX_GUARDIAN_COMMAND_STOP)
        for line in [
            "EXECUTE", "EXECUTE\t", "EXECUTE\t\(nonce)\textra", "EXECUTE\t\(nonce)\n",
            "EXECUTE\t\(nonce.lowercased())", "STOP\t\(UUID().uuidString)", "STOP\t\(nonce)\0",
            "EXECUTE\t\(nonce)STOP\t\(nonce)"
        ] {
            XCTAssertEqual(command(line), IPX_GUARDIAN_COMMAND_INVALID, line)
        }
    }

    func testNonceAndDigestRejectWrongLengthsOrNonHex() {
        XCTAssertTrue(nonce.withCString { ipx_guardian_nonce_valid($0) })
        for value in ["", String(nonce.dropLast()), nonce + "-", nonce.replacingOccurrences(of: "D", with: "Z")] {
            XCTAssertFalse(value.withCString { ipx_guardian_nonce_valid($0) })
        }
        XCTAssertTrue(String(repeating: "a", count: 64).withCString { ipx_guardian_digest_valid($0, 32, 32) })
        for value in [String(repeating: "a", count: 63), String(repeating: "a", count: 66), String(repeating: "g", count: 64)] {
            XCTAssertFalse(value.withCString { ipx_guardian_digest_valid($0, 32, 32) })
        }
    }

    func testIdentityRejectsPIDReuseAtMicrosecondPrecisionAndChangedParentOrUID() {
        let original = ipx_guardian_process_identity(
            pid: 421, parent_pid: 420, effective_uid: 501, birth_seconds: 80_000, birth_microseconds: 500
        )
        XCTAssertTrue(ipx_guardian_identity_equal(original, original))
        var replaced = original
        replaced.birth_microseconds += 1
        XCTAssertFalse(ipx_guardian_identity_equal(original, replaced))
        replaced = original
        replaced.parent_pid = 1
        XCTAssertFalse(ipx_guardian_identity_equal(original, replaced))
        replaced = original
        replaced.effective_uid = 0
        XCTAssertFalse(ipx_guardian_identity_equal(original, replaced))
    }

    func testFragmentedCommandsRetainFrameUntilLFAndResetSeparately() {
        var line = ipx_guardian_line()
        let bytes = Array("EXECUTE\t\(nonce)\nSTOP\t\(nonce)\n".utf8)
        var received: [ipx_guardian_command] = []
        for byte in bytes {
            let result = ipx_guardian_line_append(&line, byte)
            XCTAssertGreaterThanOrEqual(result, 0)
            if result == 1 {
                received.append(parsedFrame(&line))
                ipx_guardian_line_reset(&line)
            }
        }
        XCTAssertEqual(received, [IPX_GUARDIAN_COMMAND_EXECUTE, IPX_GUARDIAN_COMMAND_STOP])
        XCTAssertEqual(line.count, 0)
    }

    func testOversizedAndControlCharacterFramesFailWithoutResynchronizing() {
        var line = ipx_guardian_line()
        for _ in 0..<(Int(IPX_GUARDIAN_MAXIMUM_LINE) - 1) {
            XCTAssertEqual(ipx_guardian_line_append(&line, 65), 0)
        }
        XCTAssertEqual(ipx_guardian_line_append(&line, 65), -1)
        XCTAssertEqual(ipx_guardian_line_append(&line, 10), -1)
        for invalid in [UInt8(0), 13, 0x1b, 0x80, 0xff] {
            ipx_guardian_line_reset(&line)
            XCTAssertEqual(ipx_guardian_line_append(&line, invalid), -1)
            XCTAssertEqual(ipx_guardian_line_append(&line, 10), -1)
        }
    }

    func testCancellationAndOwnerLossWinOverExecuteInSamePass() {
        for (ownerAlive, controlOpen) in [(false, true), (true, false), (false, false)] {
            var admission = state()
            XCTAssertFalse(ipx_guardian_admit(&admission, IPX_GUARDIAN_COMMAND_EXECUTE, ownerAlive, controlOpen, 100))
            XCTAssertTrue(admission.stopping)
            XCTAssertFalse(admission.execution_requested)
            XCTAssertFalse(ipx_guardian_admit(&admission, IPX_GUARDIAN_COMMAND_EXECUTE, true, true, 101))
        }
    }

    func testStopDominatesExecuteWithinOneReadPassAndDuplicatesReject() {
        XCTAssertEqual(ipx_guardian_merge_command(IPX_GUARDIAN_COMMAND_EXECUTE, IPX_GUARDIAN_COMMAND_STOP), IPX_GUARDIAN_COMMAND_STOP)
        XCTAssertEqual(ipx_guardian_merge_command(IPX_GUARDIAN_COMMAND_STOP, IPX_GUARDIAN_COMMAND_EXECUTE), IPX_GUARDIAN_COMMAND_STOP)
        XCTAssertEqual(ipx_guardian_merge_command(IPX_GUARDIAN_COMMAND_EXECUTE, IPX_GUARDIAN_COMMAND_EXECUTE), IPX_GUARDIAN_COMMAND_INVALID)
        XCTAssertEqual(ipx_guardian_merge_command(IPX_GUARDIAN_COMMAND_INVALID, IPX_GUARDIAN_COMMAND_STOP), IPX_GUARDIAN_COMMAND_INVALID)
    }

    func testStopAndInvalidCommandsPermanentlyRevokeExecution() {
        for command in [IPX_GUARDIAN_COMMAND_STOP, IPX_GUARDIAN_COMMAND_INVALID] {
            var admission = state()
            XCTAssertFalse(ipx_guardian_admit(&admission, command, true, true, 100))
            XCTAssertTrue(admission.stopping)
            XCTAssertFalse(ipx_guardian_admit(&admission, IPX_GUARDIAN_COMMAND_EXECUTE, true, true, 101))
        }
    }

    func testGateDeadlineCannotBeExtendedByWaitingOrLateExecute() {
        var admission = state()
        XCTAssertFalse(ipx_guardian_admit(&admission, IPX_GUARDIAN_COMMAND_NONE, true, true, 999))
        XCTAssertFalse(admission.stopping)
        XCTAssertFalse(ipx_guardian_admit(&admission, IPX_GUARDIAN_COMMAND_EXECUTE, true, true, 1_000))
        XCTAssertTrue(admission.stopping)
    }

    func testExecutionOccursOnceAndHardDeadlineRemainsImmutable() {
        var admission = state()
        XCTAssertTrue(ipx_guardian_admit(&admission, IPX_GUARDIAN_COMMAND_EXECUTE, true, true, 100))
        XCTAssertFalse(ipx_guardian_admit(&admission, IPX_GUARDIAN_COMMAND_EXECUTE, true, true, 101))
        XCTAssertFalse(ipx_guardian_admit(&admission, IPX_GUARDIAN_COMMAND_NONE, true, true, 1_001))
        XCTAssertFalse(admission.stopping)
        XCTAssertEqual(admission.hard_deadline_milliseconds, 5_000)
        XCTAssertFalse(ipx_guardian_admit(&admission, IPX_GUARDIAN_COMMAND_NONE, true, true, 5_000))
        XCTAssertTrue(admission.stopping)
    }

    private func state() -> ipx_guardian_admission {
        .init(execution_requested: false, stopping: false, gate_deadline_milliseconds: 1_000, hard_deadline_milliseconds: 5_000)
    }
    private func command(_ value: String) -> ipx_guardian_command {
        value.withCString { bytes in nonce.withCString { ipx_guardian_parse_command(bytes, value.utf8.count, $0) } }
    }
    private func parsedFrame(_ line: inout ipx_guardian_line) -> ipx_guardian_command {
        let count = line.count
        return withUnsafePointer(to: &line.bytes) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: Int(IPX_GUARDIAN_MAXIMUM_LINE)) { bytes in
                nonce.withCString { ipx_guardian_parse_command(bytes, count, $0) }
            }
        }
    }
}
