import Darwin
import Foundation
import IPXeaseLocalTestSupervisorCore
import XCTest

final class LocalTestGuardianExecutionMetadataTests: XCTestCase {
    func testSameInodeChmodCannotReuseTheEarlierVerifiedBytes() throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("IPXeaseGuardianModeFixture-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("never-executed-fixture")
        try Data("same bytes".utf8).write(to: path)
        XCTAssertEqual(chmod(path.path, 0o700), 0)
        let fd = open(path.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        XCTAssertGreaterThanOrEqual(fd, 0)
        guard fd >= 0 else { return }
        defer { close(fd) }
        var before = stat(), after = stat()
        XCTAssertEqual(fstat(fd, &before), 0)
        var same = before
        XCTAssertTrue(ipx_guardian_file_identity_equal(&before, &same))
        XCTAssertEqual(chmod(path.path, 0o755), 0)
        XCTAssertEqual(fstat(fd, &after), 0)
        XCTAssertEqual(before.st_ino, after.st_ino)
        XCTAssertEqual(before.st_size, after.st_size)
        XCTAssertFalse(ipx_guardian_file_identity_equal(&before, &after))
        XCTAssertEqual(chmod(path.path, 0o4700), 0)
        XCTAssertEqual(fstat(fd, &after), 0)
        var sameSetid = after
        XCTAssertFalse(ipx_guardian_file_identity_equal(&after, &sameSetid))
        XCTAssertFalse(ipx_guardian_file_identity_equal(&before, &after))
    }

    func testOwnerGroupAndChangeTimeArePartOfTheExecutionReceipt() {
        var before = stat()
        before.st_mode = mode_t(S_IFREG) | 0o700
        before.st_nlink = 1
        before.st_ino = 7
        before.st_dev = 8
        before.st_size = 9
        before.st_uid = 501
        before.st_gid = 20
        before.st_ctimespec.tv_sec = 10
        var same = before
        XCTAssertTrue(ipx_guardian_file_identity_equal(&before, &same))
        var changed = before
        changed.st_uid += 1
        XCTAssertFalse(ipx_guardian_file_identity_equal(&before, &changed))
        changed = before; changed.st_gid += 1
        XCTAssertFalse(ipx_guardian_file_identity_equal(&before, &changed))
        changed = before; changed.st_ctimespec.tv_nsec += 1
        XCTAssertFalse(ipx_guardian_file_identity_equal(&before, &changed))
    }
}
