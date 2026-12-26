import Foundation
import Testing
@testable import PXEStudioApp

@Suite("Windows worker export operator admission")
@MainActor
struct StudioWindowsWorkerExportAdmissionTests {
    @Test("own-code export works before helper authorization and retains the global operation lease")
    func exportIsUnprivilegedAndOwned() throws {
        let model = makeModel()
        #expect(model.windowsWorkerExportAvailability.isEnabled)
        let expected = StudioWindowsWorkerExportReceipt(directory: URL(fileURLWithPath: "/private/tmp/inert-export"), fileCount: 11, totalBytes: 100)
        let receipt = try model.exportWindowsWorker {
            #expect(model.isPerformingCommand)
            #expect(model.operations.hasActiveOperation(in: .windowsDriverSource))
            #expect(!model.windowsWorkerExportAvailability.isEnabled)
            return expected
        }
        #expect(receipt == expected)
        #expect(model.activeOperations.isEmpty && !model.isPerformingCommand)
    }

    @Test("export cancel and copy errors release admission without a helper call", arguments: [false, true])
    func cancellationAndFailureReleaseAdmission(failing: Bool) throws {
        let model = makeModel()
        if failing {
            #expect(throws: StudioWindowsWorkerExportError.self) {
                try model.exportWindowsWorker { throw StudioWindowsWorkerExportError.changedFile }
            }
        } else {
            let receipt = try model.exportWindowsWorker { nil }
            #expect(receipt == nil)
        }
        #expect(model.activeOperations.isEmpty && model.windowsWorkerExportAvailability.isEnabled)
    }

    @Test("an active physical operation prevents opening the export panel")
    func competingOperationRejectsPanel() throws {
        let model = makeModel()
        model.isPerformingCommand = true
        defer { model.isPerformingCommand = false }
        var opened = false
        #expect(throws: (any Error).self) {
            try model.exportWindowsWorker { opened = true; return nil }
        }
        #expect(!opened)
        #expect(model.activeOperations.count == 1)
    }

    private func makeModel() -> StudioAppModel {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = true
        return StudioAppModel(service: service,
            preferencesStore: VolatileStudioPreferencesStore(StudioPreferences()),
            uiTestAllowsOnboardingInLocalAdHocLane: true, interfaceDiscovery: { [] }, launchArguments: [])
    }
}
