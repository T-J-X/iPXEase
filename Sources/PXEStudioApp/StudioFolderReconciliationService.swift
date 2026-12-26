import Foundation
import PXECore

/// An optional capability on the current app-hosted control plane. Old service
/// facades remain explicitly unavailable instead of adding a hidden XPC lane.
@MainActor
protocol StudioFolderReconciliationServicing: AnyObject {
    func startFolderObservation() async throws
    func reloadCommittedFolderSources() async throws
    func suspendFolderObservation() async
    func stopFolderObservation() async
    func folderObservationStatuses() async -> [FolderSourceReconciliationStatus]
    func refreshFolderSource(sourceID: UUID, revision: UInt64, oneTime: FolderOneTimeAuthorization?) async throws -> FolderReconciliationRequestReceipt
    func cancelFolderSource(sourceID: UUID, revision: UInt64, generationID: UUID) async -> Bool
    func folderObservationPage(sourceID: UUID, revision: UInt64, cursor: FolderObservationPageCursor?, query: String, limit: Int) async throws -> FolderObservationPage
}
