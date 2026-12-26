import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

/// Explicit, read-only inspection of operator-supplied mounted media. Normal
/// repository checks skip this test; synthetic tests never stand in for it.
@Suite("Opt-in Windows mounted-media inspection")
struct WindowsMountedMediaSmokeTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["IPXEASE_WINDOWS_MEDIA_ROOT"] != nil))
    func inspectSelectedMountedMedia() throws {
        let environment = ProcessInfo.processInfo.environment
        let path = try #require(environment["IPXEASE_WINDOWS_MEDIA_ROOT"])
        let digest = try #require(environment["IPXEASE_WINDOWS_ISO_SHA256"])
        let sizeText = try #require(environment["IPXEASE_WINDOWS_ISO_BYTES"])
        let size = try #require(Int64(sizeText))
        let expectedVersion = try #require(environment["IPXEASE_WINDOWS_EXPECTED_VERSION"])
        let inspection = try WindowsMediaInspector.inspect(
            mountedAt: URL(fileURLWithPath: path, isDirectory: true),
            isoSHA256: digest,
            isoByteCount: size
        )
        let metadata = inspection.descriptor.metadata
        #expect("\(metadata.build).\(metadata.servicingBuild)" == expectedVersion)
        #expect(inspection.bootWIM.bootImage?.architecture == .x86_64)
        #expect(!metadata.editions.isEmpty)
        #expect(metadata.inspectedSource?.isoSHA256 == digest)
        #expect(metadata.inspectedSource?.isoByteCount == size)
        // This records inspected facts, not a boot/install or Secure Boot pass.
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = try encoder.encode(metadata)
        print("IPXEASE_MOUNTED_WINDOWS_INSPECTION " + String(decoding: json, as: UTF8.self))
    }
}
