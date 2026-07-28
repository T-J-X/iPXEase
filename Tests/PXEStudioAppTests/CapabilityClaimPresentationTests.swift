import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Unsupported capability presentation")
@MainActor
struct CapabilityClaimPresentationTests {
    @Test("Overview does not imply qualified Windows support")
    func overviewCopyStaysEvidenceBound() {
        #expect(!StudioOverviewView.offlineStatusDetail.localizedCaseInsensitiveContains("Windows"))
        #expect(StudioOverviewView.offlineStatusDetail.localizedCaseInsensitiveContains("readiness evidence"))
    }

    @Test("Windows is demoted and Secure Boot metadata is never presented as verified")
    func suppressesUnqualifiedClaims() throws {
        let windowsID = UUID()
        let linuxID = UUID()
        let windows = BootImage(
            id: windowsID,
            displayName: "Windows 11",
            sourceFilename: "windows11.iso",
            sha256: String(repeating: "a", count: 64),
            byteCount: 1,
            operatingSystem: OperatingSystemDescriptor(
                family: .windows,
                name: "Windows 11",
                release: "26H2",
                architecture: .x86_64
            ),
            status: .ready,
            relativeISOPath: try ManagedRelativePath("images/windows11.iso"),
            supportedFirmware: [.uefiX64],
            secureBootPolicy: .required
        )
        let linux = BootImage(
            id: linuxID,
            displayName: "Ubuntu",
            sourceFilename: "ubuntu.iso",
            sha256: String(repeating: "b", count: 64),
            byteCount: 1,
            operatingSystem: OperatingSystemDescriptor(
                family: .ubuntu,
                name: "Ubuntu",
                release: "26.04",
                architecture: .x86_64
            ),
            status: .ready,
            relativeISOPath: try ManagedRelativePath("images/ubuntu.iso"),
            supportedFirmware: [.legacyBIOS, .uefiX64],
            secureBootPolicy: .supported
        )

        let presented = ProductionStudioService().adapt(ServiceSnapshot(images: [windows, linux]))
        let presentedWindows = try #require(presented.images.first { $0.id == windowsID })
        let presentedLinux = try #require(presented.images.first { $0.id == linuxID })

        #expect(presentedWindows.readiness == .actionRequired)
        #expect(presentedWindows.note?.contains("Windows") == true)
        #expect(!presentedWindows.secureBoot)
        #expect(!presentedWindows.firmwareModes.contains("Secure Boot"))
        #expect(presentedLinux.readiness == .ready)
        #expect(!presentedLinux.secureBoot)
        #expect(!presentedLinux.firmwareModes.contains("Secure Boot"))
    }
}
