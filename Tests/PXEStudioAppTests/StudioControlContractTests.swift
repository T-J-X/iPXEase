import Foundation
import Testing
@testable import PXEStudioApp

struct StudioControlContractTests {
    @Test("static control identifiers describe their exact surface and operation")
    func staticIdentifiers() {
        #expect(StudioControlID.Shell.alertOK == "shell.alert.ok")
        #expect(StudioControlID.Activity.search == "activity.search")
        #expect(StudioControlID.Deployments.search == "deployments.search")
        #expect(StudioControlID.Images.organizeSelection == "images.organizeSelection")
        #expect(StudioControlID.Images.profileDraft == "images.profileDraft")
        #expect(StudioControlID.Images.locationPreparation == "images.locations.prepare")
        #expect(StudioControlID.ImageLocations.prepareStart == "images.locations.prepare.start")
        #expect(StudioControlID.ImageLocations.prepareCancel == "images.locations.prepare.cancel")
    }

    @Test("dynamic context-action identifiers retain immutable lowercase identity")
    func dynamicIdentifiers() {
        let id = UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!

        #expect(
            StudioControlID.Activity.event("copy", id: id)
                == "activity.event.aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee.copy"
        )
        #expect(
            StudioControlID.Activity.event("copyFullReport", id: id)
                == "activity.event.aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee.copyFullReport"
        )
        #expect(
            StudioControlID.Dynamic.session("openDiagnostics", id: id)
                == "deployments.client.openDiagnostics.aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
        )
        #expect(
            StudioControlID.Diagnostics.contextCopy("helper")
                == "diagnostics.contextCopy.helper"
        )
    }
}
