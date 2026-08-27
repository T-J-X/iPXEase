import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Qualification capture launch contract")
struct QualificationCaptureLaunchTests {
    @Test("capture arguments parse into the exact bounded request")
    func parsesBoundedCaptureArguments() throws {
        let imageID = UUID()
        let profileID = UUID()
        let approvalFile = "/private/tmp/pxe-qualification/phase0-preflight.ready"
        let request = try #require(QualificationCaptureLaunchRequest.parse(arguments: [
            "PXE Studio",
            "-PXEaseQualificationCapture",
            imageID.uuidString,
            "seabios",
            "en7",
            "192.168.68.107",
            "9091",
            "120",
            profileID.uuidString,
            "stabilization=60",
            "phase0-ready-file=\(approvalFile)"
        ]))
        #expect(request.imageID == imageID)
        #expect(request.profileID == profileID)
        #expect(request.firmware == .legacyBIOS)
        #expect(request.configuration.interfaceName == "en7")
        #expect(request.configuration.address == "192.168.68.107")
        #expect(request.configuration.httpPort == 9091)
        #expect(request.durationSeconds == 120)
        #expect(request.startupStabilizationSeconds == 60)
        #expect(request.outerPreflightApprovalFile?.path == approvalFile)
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
        #expect(QualificationCaptureLaunchRequest.parse(arguments: base + ["14401"]) == nil)
        #expect(QualificationCaptureLaunchRequest.parse(arguments: base + ["14400"]) != nil)
        #expect(QualificationCaptureLaunchRequest.parse(
            arguments: base + ["14400", "stabilization=121"]
        ) == nil)
        #expect(QualificationCaptureLaunchRequest.parse(
            arguments: base + ["14400", "phase0-ready-file=relative/phase0-preflight.ready"]
        ) == nil)
        #expect(QualificationCaptureLaunchRequest.parse(
            arguments: base + ["14400", "phase0-ready-file=/private/tmp/wrong-name.ready"]
        ) == nil)
        #expect(QualificationCaptureLaunchRequest.parse(
            arguments: base + [
                "14400",
                "phase0-ready-file=/private/tmp/one/phase0-preflight.ready",
                "phase0-ready-file=/private/tmp/two/phase0-preflight.ready",
            ]
        ) == nil)
        #expect(QualificationCaptureLaunchRequest.parse(arguments: Array(base.dropLast(1))) == nil)
        #expect(QualificationCaptureLaunchRequest.parse(arguments: ["PXE Studio"]) == nil)
    }

    @Test("capture marker requests the main qualification window")
    func captureMarkerRequestsMainWindow() {
        let arguments = [
            "PXE Studio",
            "-PXEaseQualificationCapture",
            UUID().uuidString,
            "seabios",
            "en7",
            "192.168.68.107",
            "9090",
            "120"
        ]

        #expect(QualificationCaptureLaunchPolicy.shouldOpenMainWindow(arguments: arguments))
        #expect(!QualificationCaptureLaunchPolicy.shouldOpenMainWindow(arguments: ["PXE Studio"]))
    }
}
