import Foundation
import SwiftUI
import Testing
@testable import PXEStudioApp

struct StudioControlContractTests {
    @MainActor
    private final class ReviewSlot {
        var current: StudioDialogReview<Int>?
        var binding: Binding<StudioDialogReview<Int>?> {
            Binding(get: { self.current }, set: { self.current = $0 })
        }
    }

    @Test("a retired dialog cannot submit or dismiss a replacement", arguments: [false, true], [false, true])
    @MainActor
    func confirmationOwnership(sameTarget: Bool, hideFirst: Bool) throws {
        let slot = ReviewSlot()
        slot.current = .init(1)
        let first = try #require(slot.current?.presentation)
        let stale = StudioDialogReview.isPresented(slot.binding)
        var submitted: [Int] = []
        let oldConfirm = { first.finish(slot.binding) { submitted.append($0) } }
        if hideFirst { stale.wrappedValue = false }
        slot.current = .init(sameTarget ? 1 : 2)
        let replacement = try #require(slot.current?.presentation)
        let current = StudioDialogReview.isPresented(slot.binding)
        oldConfirm()
        first.finish(slot.binding)
        stale.wrappedValue = false
        #expect(submitted.isEmpty)
        #expect(!stale.wrappedValue)
        #expect(current.wrappedValue)
        replacement.finish(slot.binding) { submitted.append($0) }
        oldConfirm()
        #expect(submitted == [replacement.value])
        #expect(!current.wrappedValue)
    }

    @Test("confirm and cancel are single-use on either side of dismissal", arguments: [false, true], [false, true])
    @MainActor
    func confirmationOrder(hideFirst: Bool, cancel: Bool) throws {
        let slot = ReviewSlot()
        slot.current = .init(1)
        let review = try #require(slot.current?.presentation)
        let visible = StudioDialogReview.isPresented(slot.binding)
        var submitted: [Int] = []
        let confirm = { review.finish(slot.binding) { submitted.append($0) } }
        if hideFirst {
            visible.wrappedValue = false
            #expect(slot.current?.presentation == nil)
        }
        if cancel { review.finish(slot.binding) } else { confirm() }
        visible.wrappedValue = false
        confirm()
        #expect(submitted == (cancel ? [] : [1]))
        #expect(!visible.wrappedValue)
        #expect(slot.current == nil)
    }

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
