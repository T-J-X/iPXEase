import Foundation
import Testing
@testable import PXEStudioApp

@Suite("Studio app instance lock")
struct StudioAppInstanceLockTests {
    @Test("a second lock on the same path is rejected until the first releases it")
    func rejectsSecondInstance() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxease-instance-lock-\(UUID().uuidString)", isDirectory: true)
        let path = root.appendingPathComponent("app-instance.lock")
        defer { try? FileManager.default.removeItem(at: root) }

        do {
            let first = try StudioAppInstanceLock(path: path)
            var rejected = false
            do {
                _ = try StudioAppInstanceLock(path: path)
            } catch StudioAppInstanceLockError.alreadyRunning {
                rejected = true
            }
            #expect(rejected)
            withExtendedLifetime(first) {}
        }

        _ = try StudioAppInstanceLock(path: path)
    }
}
