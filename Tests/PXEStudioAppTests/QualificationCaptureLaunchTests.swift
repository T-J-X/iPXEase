import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Qualification capture launch contract")
struct QualificationCaptureLaunchTests {
    @Test("capture arguments parse into the exact bounded request")
    func parsesBoundedCaptureArguments() throws {
        let imageID = UUID()
        let request = try #require(QualificationCaptureLaunchRequest.parse(arguments: [
            "PXE Studio",
            "-PXEaseQualificationCapture",
            imageID.uuidString,
            "uefi",
            "en7",
            "192.168.68.107",
            "9091",
            "120"
        ]))
        #expect(request.imageID == imageID)
        #expect(request.firmware == .uefiX64)
        #expect(request.configuration.interfaceName == "en7")
        #expect(request.configuration.address == "192.168.68.107")
        #expect(request.configuration.httpPort == 9091)
        #expect(request.durationSeconds == 120)
    }

    @Test("malformed or unbounded capture arguments fail closed")
    func rejectsMalformedCaptureArguments() {
        let base = [
            "PXE Studio",
            "-PXEaseQualificationCapture",
            UUID().uuidString,
            "bios",
            "en7",
            "192.168.68.107",
            "9091"
        ]
        #expect(QualificationCaptureLaunchRequest.parse(arguments: base + ["4"]) == nil)
        #expect(QualificationCaptureLaunchRequest.parse(arguments: base + ["901"]) == nil)
        #expect(QualificationCaptureLaunchRequest.parse(arguments: Array(base.dropLast(1))) == nil)
        #expect(QualificationCaptureLaunchRequest.parse(arguments: ["PXE Studio"]) == nil)
    }
}
