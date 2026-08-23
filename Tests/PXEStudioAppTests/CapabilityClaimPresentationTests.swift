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

    @Test("in-process image presentation retains exact recipe and advisory Gemma provenance")
    func inProcessPresentationRetainsRecipeAndAssessment() throws {
        let assessment = GemmaAssessmentSummary(
            suggestedProfile: "ubuntu-casper",
            suggestedRecipeID: "org.pxestudio.ubuntu.lts",
            bootFramework: .casper,
            deploymentStyle: .serverInstaller,
            confidence: 0.96,
            requiresUserReview: false,
            modelIdentity: "0123456789abcdef"
        )
        let image = BootImage(
            displayName: "Ubuntu 24.04.4",
            sourceFilename: "ubuntu-24.04.4-desktop-amd64.iso",
            sha256: String(repeating: "d", count: 64),
            byteCount: 4_294_967_296,
            operatingSystem: OperatingSystemDescriptor(
                family: .ubuntu,
                name: "Ubuntu",
                release: "24.04.4",
                architecture: .x86_64
            ),
            recipeID: "org.pxestudio.ubuntu.lts",
            status: .ready,
            relativeISOPath: try ManagedRelativePath("images/ubuntu-24.04.4.iso"),
            supportedFirmware: [.uefiX64],
            assessment: assessment
        )

        let presented = StudioSnapshotPresentation.adaptImage(image)

        #expect(presented.recipeID == image.recipeID)
        #expect(presented.assessment == assessment)
        #expect(
            StudioProfileEditorPolicy.automatedInstallRecommendation(for: presented)?
                .isExactSignedMatch == true
        )
    }

    @Test("unqualified Ubuntu and Windows are demoted and Secure Boot metadata is never presented as verified")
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
                edition: "Enterprise LTSC",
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
        let referencedID = UUID()
        let referenced = BootImage(
            id: referencedID,
            displayName: "Unrecognised ISO",
            sourceFilename: "cachyos-desktop-linux-260628.iso",
            sha256: String(repeating: "c", count: 64),
            byteCount: 1,
            operatingSystem: OperatingSystemDescriptor(
                family: .custom,
                name: "Unrecognised ISO",
                architecture: .unknown
            ),
            status: .actionRequired,
            relativeISOPath: nil
        )

        let presented = ProductionStudioService().adapt(ServiceSnapshot(images: [windows, linux, referenced]))
        let presentedWindows = try #require(presented.images.first { $0.id == windowsID })
        let presentedLinux = try #require(presented.images.first { $0.id == linuxID })
        let presentedReferenced = try #require(presented.images.first { $0.id == referencedID })

        #expect(presentedWindows.readiness == .ready)
        #expect(presentedWindows.sourceFilename == "windows11.iso")
        #expect(presentedWindows.edition == "Enterprise LTSC")
        #expect(!presentedWindows.isReferencedOnly)
        #expect(presentedWindows.qualificationNote?.contains("Windows") == true)
        #expect(!presentedWindows.secureBoot)
        #expect(!presentedWindows.firmwareModes.contains("Secure Boot"))
        #expect(presentedLinux.readiness == .ready)
        #expect(presentedLinux.qualificationNote?.contains("Q0/Q1") == true)
        #expect(!presentedLinux.secureBoot)
        #expect(!presentedLinux.firmwareModes.contains("Secure Boot"))
        #expect(presentedReferenced.readiness == .actionRequired)
        #expect(presentedReferenced.sourceFilename == "cachyos-desktop-linux-260628.iso")
        #expect(presentedReferenced.isReferencedOnly)
    }

    @Test("pure client-menu projection blocks a Ready Windows snapshot")
    func pureMenuProjectionBlocksReadyWindows() {
        let imageID = UUID()
        let profileID = UUID()
        let windows = StudioBootImage(
            id: imageID,
            name: "Windows 11",
            release: "26H2",
            family: .windows,
            architecture: "x86_64",
            sizeBytes: 1,
            readiness: .ready,
            secureBoot: false,
            firmwareModes: ["UEFI"],
            supportedFirmware: [.uefiX64],
            checksum: String(repeating: "a", count: 64),
            importedAt: Date(),
            sourceFilename: "windows11.iso"
        )
        let profile = StudioBootProfile(
            id: profileID,
            name: "Windows 11",
            subtitle: "26H2",
            imageID: imageID,
            isEnabled: true,
            isDefault: true,
            timeoutSeconds: 8,
            firmware: "uefiX64"
        )

        let projection = StudioBootMenuPresentation.projection(
            profiles: [profile],
            images: [windows]
        )

        #expect(projection.entries.isEmpty)
        #expect(projection.effectiveDefaultProfileID == nil)
        #expect(projection.unavailableReason(for: profileID)?.contains("Q2") == true)
    }

    @Test("pure client-menu projection blocks a stale Ready derivative snapshot")
    func pureMenuProjectionBlocksReadyDerivative() {
        let imageID = UUID()
        let profileID = UUID()
        let derivative = StudioBootImage(
            id: imageID,
            name: "CachyOS",
            release: "rolling",
            family: .arch,
            architecture: "x86_64",
            sizeBytes: 1,
            readiness: .ready,
            secureBoot: false,
            firmwareModes: ["UEFI"],
            supportedFirmware: [.uefiX64],
            checksum: String(repeating: "d", count: 64),
            importedAt: Date(),
            sourceFilename: "cachyos.iso"
        )
        let profile = StudioBootProfile(
            id: profileID,
            name: "CachyOS",
            subtitle: "rolling",
            imageID: imageID,
            isEnabled: true,
            isDefault: true,
            timeoutSeconds: 8,
            firmware: "uefiX64"
        )

        let projection = StudioBootMenuPresentation.projection(
            profiles: [profile],
            images: [derivative]
        )

        #expect(projection.entries.isEmpty)
        #expect(projection.effectiveDefaultProfileID == nil)
        #expect(projection.unavailableReason(for: profileID)?.contains("qualification") == true)
    }
}
