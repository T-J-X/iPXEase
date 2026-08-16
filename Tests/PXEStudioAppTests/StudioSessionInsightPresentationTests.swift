import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Gemma session insight presentation")
struct StudioSessionInsightPresentationTests {
    @Test("boot stages map to human titles")
    func bootStageTitles() {
        #expect(StudioSessionInsightPresentation.stageTitle(.dhcp) == "DHCP")
        #expect(StudioSessionInsightPresentation.stageTitle(.tftp) == "TFTP")
        #expect(StudioSessionInsightPresentation.stageTitle(.http) == "HTTP")
        #expect(StudioSessionInsightPresentation.stageTitle(.ipxeScript) == "iPXE script")
        #expect(StudioSessionInsightPresentation.stageTitle(.kernelFetch) == "Kernel fetch")
        #expect(StudioSessionInsightPresentation.stageTitle(.initrdFetch) == "Initrd fetch")
        #expect(StudioSessionInsightPresentation.stageTitle(.kernelHandoff) == "Kernel handoff")
        #expect(StudioSessionInsightPresentation.stageTitle(.initramfs) == "Initramfs")
        #expect(StudioSessionInsightPresentation.stageTitle(.rootfsDiscovery) == "Rootfs discovery")
        #expect(StudioSessionInsightPresentation.stageTitle(.installerStage) == "Installer stage")
        #expect(StudioSessionInsightPresentation.stageTitle(.postInstallReboot) == "Post-install reboot")
        #expect(StudioSessionInsightPresentation.stageTitle(.unknown) == "Unknown stage")
    }

    @Test("remediation titles carry the ranked confidence")
    func remediationTitles() {
        let remediation = GemmaRankedRemediation(
            action: .switchTransportToHTTP,
            confidence: 0.9
        )
        #expect(
            StudioSessionInsightPresentation.remediationTitle(remediation)
                == "Switch network transport from TFTP to high-throughput HTTP. · 90%"
        )
        let nomodeset = GemmaRankedRemediation(
            action: .addNomodesetKernelArg,
            confidence: 0.75
        )
        #expect(
            StudioSessionInsightPresentation.remediationTitle(nomodeset)
                == "Add 'nomodeset' kernel argument to prevent early DRM display lockups. · 75%"
        )
    }
}
