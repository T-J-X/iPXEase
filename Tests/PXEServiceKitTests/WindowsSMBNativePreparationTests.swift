import Foundation
import Testing
@testable import PXEServiceKit

@_silgen_name("mbr_uid_to_uuid")
private func testMbrUIDToUUID(
    _ userID: uid_t,
    _ generatedUUID: UnsafeMutablePointer<UInt8>
) -> Int32

@Suite("Native Windows SMB preparation")
struct WindowsSMBNativePreparationTests {
    @Test("preparation stages survive their non-secret service-code round trip")
    func preparationStageRoundTrip() throws {
        for stage in WindowsSMBPreparationStage.allCases {
            let expected = WindowsSMBPreparationFailure(stage: stage)
            let decoded = try #require(
                WindowsSMBPreparationFailure(serviceErrorCode: expected.serviceErrorCode)
            )
            #expect(decoded == expected)
            #expect(decoded.localizedDescription.contains(stage.displayName))
        }
        #expect(WindowsSMBPreparationFailure(serviceErrorCode: "provider.failure") == nil)
    }

    @Test("UUID ACL lifecycle does not require a resolvable account name")
    func uuidACLLifecycle() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "PXEase-WindowsSMBACL-\(UUID().uuidString)",
            isDirectory: true
        ).standardizedFileURL.resolvingSymlinksInPath()
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: root) }

        var rawUUID = UUID().uuid
        let membershipStatus = withUnsafeMutableBytes(of: &rawUUID) { bytes in
            testMbrUIDToUUID(
                getuid(),
                bytes.bindMemory(to: UInt8.self).baseAddress!
            )
        }
        #expect(membershipStatus == 0)
        let identity = MacOSWindowsSMBRoleAccountIdentity(
            principal: "_pxesmb_nonexistent_\(UUID().uuidString.lowercased())",
            userID: getuid(),
            generatedUUID: UUID(uuid: rawUUID)
        )
        let grants = [MacOSWindowsSMBACLGrant(directory: root, access: .readDirectory)]
        let manager = MacOSWindowsSMBSessionACL()

        try manager.install(identity: identity, grants: grants)
        try manager.install(identity: identity, grants: grants)
        try manager.remove(identity: identity, grants: grants)
        try manager.remove(identity: identity, grants: grants)
    }
}
