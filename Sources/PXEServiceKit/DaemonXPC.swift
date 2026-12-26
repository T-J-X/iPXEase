import Foundation
import PXECore
import Security
import os

public enum DaemonXPCRequestKind: String, Codable, Sendable, CaseIterable {
    case snapshot
    case listServiceEvents
    case listLibrarySources
    case listRecipePacks
    case listDownloads
    case listImageLocations
    case listCatalogMetadata
    case mutateCatalogMetadata
    case bulkMutateImageMetadata
    case claimManagementOwner
    case start
    case stop
    case heartbeat
    case importImage
    case attachImageLocation
    case reconcileLibrarySourceObservation
    case prepareReferencedImage
    case detachImageLocation
    case setPrimaryImageLocation
    case preflightImageRemoval
    case removeImage
    case upsertLibrarySource
    case removeLibrarySource
    case commitLibrarySourceScan
    case pruneLibrarySourceDerivedCache
    case installRecipePack
    case activateRecipePack
    case rollbackRecipePack
    case removeRecipePack
    case installUserTrustedDownloadSource
    case removeUserTrustedDownloadSource
    case createDownloadJob
    case controlDownloadJob
    case listQualificationAuthority
    case acceptQualificationEvidence
    case revokeQualificationEvidence
    case acceptQualificationCampaign
    case revokeQualificationCampaign
    case localTestClientBridgeCapabilities
    case prepareLocalTestClientBridge
    case registerLocalTestClientBridge
    case revokeLocalTestClientBridge
    case localTestClientBridgeStatus
    case launchTestClient
    case stopTestClient
    case testClientStatus
    case diagnostics
    case migrateDataRoot
    case installMiniTFTPPayload
    case clearMiniTFTPPayload
    case prepareWindowsSMBSession
    case completeWindowsSMBSession
    case revokeWindowsSMBSession
}

public enum DaemonXPCContractError: Error, LocalizedError, Sendable, Equatable {
    case unsupportedVersion(Int)
    case invalidDeadline
    case deadlineExceeded
    case correlationMismatch
    case commandMismatch
    case kindMismatch
    case embeddedCommandMismatch
    case sourceLeaseRequired

    public var errorDescription: String? {
        switch self {
        case .unsupportedVersion(let version): "Unsupported XPC protocol version \(version)."
        case .invalidDeadline: "The XPC request deadline is invalid or exceeds the bounded horizon."
        case .deadlineExceeded: "The XPC request deadline has expired."
        case .correlationMismatch: "The XPC response correlation ID does not match the request."
        case .commandMismatch: "The XPC response command ID does not match the request."
        case .kindMismatch: "The XPC response payload kind does not match the request."
        case .embeddedCommandMismatch: "The typed XPC response command ID does not match its envelope."
        case .sourceLeaseRequired: "The current descriptor mutation lane requires a source lease."
        }
    }
}

private enum DaemonXPCValidationConstraints {
    static let maximumInterfaceNameLength = 32
    static let maximumImportFilenameLength = 255
    static let maximumReasonLength = 256
    static let maximumPreferredDisplayNameLength = 120

    static func isInterfaceASCII(_ byte: UInt8) -> Bool {
        (byte >= 48 && byte <= 57) ||
            (byte >= 65 && byte <= 90) ||
            (byte >= 97 && byte <= 122) ||
            byte == 46 || byte == 95 || byte == 45
    }

    static func validateInterface(_ value: String, field: String) throws {
        let utf8 = Array(value.utf8)
        guard !utf8.isEmpty, utf8.count <= maximumInterfaceNameLength else {
            throw ServiceError.invalidConfiguration("The proposed \(field) is invalid.")
        }
        guard (utf8[0] >= 48 && utf8[0] <= 57) ||
              (utf8[0] >= 65 && utf8[0] <= 90) ||
              (utf8[0] >= 97 && utf8[0] <= 122) else {
            throw ServiceError.invalidConfiguration("The proposed \(field) must begin with an alphanumeric character.")
        }
        guard utf8.allSatisfy(isInterfaceASCII(_:)) else {
            throw ServiceError.invalidConfiguration("The proposed \(field) contains invalid characters.")
        }
    }

    static func validateIPv4Address(_ value: String, field: String) throws {
        guard !value.isEmpty else { throw ServiceError.invalidConfiguration("The proposed \(field) is invalid.") }
        do {
            _ = try PXECore.IPv4Address(value)
        } catch {
            throw ServiceError.invalidConfiguration("The proposed \(field) is invalid.")
        }
    }

    static func validatePort(_ value: Int, field: String) throws {
        guard (1...65_535).contains(value) else {
            throw ServiceError.invalidConfiguration("The proposed \(field) is invalid.")
        }
    }

    static func validateISOFilename(_ value: String) throws {
        let safeValue = URL(fileURLWithPath: value).lastPathComponent
        guard !safeValue.isEmpty,
              safeValue == value,
              safeValue.utf8.count <= maximumImportFilenameLength,
              safeValue.lowercased().hasSuffix(".iso") else {
            throw ServiceError.invalidConfiguration("The selected file does not have a safe .iso filename.")
        }
    }
}

private extension PXECore.ManagementOwnerClaim {
    private static let expectedAuthorizationExternalFormLength = MemoryLayout<AuthorizationExternalForm>.size

    func validate() throws {
        if requestsInteractiveAuthorization {
            guard authorizationExternalForm.isEmpty else {
                throw ServiceError.invalidConfiguration(
                    "An interactive management-owner claim must not carry an external authorization proof."
                )
            }
        } else {
            guard authorizationExternalForm.count == Self.expectedAuthorizationExternalFormLength else {
                throw ServiceError.invalidConfiguration(
                    "The management owner claim authorization proof has an invalid size. " +
                    "Expected \(Self.expectedAuthorizationExternalFormLength) bytes, got \(authorizationExternalForm.count)."
                )
            }
        }
    }
}

public struct DaemonStopPayload: Codable, Sendable, Equatable {
    public var reason: String
    public var gracePeriod: TimeInterval
    public var holdForMaintenance: Bool

    public init(
        reason: String,
        gracePeriod: TimeInterval = 10,
        holdForMaintenance: Bool = false
    ) {
        self.reason = reason
        self.gracePeriod = max(gracePeriod, 0)
        self.holdForMaintenance = holdForMaintenance
    }
}

public struct DaemonHeartbeatPayload: Codable, Sendable, Equatable {
    public var processIdentifier: Int32
    public init(processIdentifier: Int32) { self.processIdentifier = processIdentifier }
}

public struct DaemonTestClientLaunchPayload: Codable, Sendable, Equatable {
    public var interfaceName: String
    public var firmware: PXECore.FirmwareMode
    public var captureImageID: UUID?
    public var captureDurationSeconds: Int
    public var diskMegabytes: Int
    public var displayCocoa: Bool
    public var timeoutSeconds: Int

    public init(
        interfaceName: String,
        firmware: PXECore.FirmwareMode,
        captureImageID: UUID?,
        captureDurationSeconds: Int = 14400,
        diskMegabytes: Int = 0,
        displayCocoa: Bool = true,
        timeoutSeconds: Int = 14400
    ) {
        self.interfaceName = interfaceName
        self.firmware = firmware
        self.captureImageID = captureImageID
        self.captureDurationSeconds = captureDurationSeconds
        self.diskMegabytes = diskMegabytes
        self.displayCocoa = displayCocoa
        self.timeoutSeconds = timeoutSeconds
    }
}

public struct DaemonTestClientStopPayload: Codable, Sendable, Equatable {
    public var evidenceRoot: String?
    public init(evidenceRoot: String? = nil) { self.evidenceRoot = evidenceRoot }
}

public struct DaemonTestClientStatusRequest: Codable, Sendable, Equatable {
    public var evidenceRoot: String?
    public init(evidenceRoot: String? = nil) { self.evidenceRoot = evidenceRoot }
}

public struct DaemonQualificationEvidenceAcceptPayload: Codable, Sendable, Equatable {
    public var record: PXECore.QualificationEvidenceRecord

    public init(record: PXECore.QualificationEvidenceRecord) {
        self.record = record
    }
}

public struct DaemonQualificationAuthorityListRequest: Codable, Sendable, Equatable {
    public init() {}
}

public struct DaemonQualificationEvidenceRevokePayload: Codable, Sendable, Equatable {
    public var id: UUID
    public var reason: String

    public init(id: UUID, reason: String) {
        self.id = id
        self.reason = reason
    }
}

public struct DaemonQualificationCampaignAcceptPayload: Codable, Sendable, Equatable {
    public var campaign: PXECore.QualificationCampaignRecord

    public init(campaign: PXECore.QualificationCampaignRecord) {
        self.campaign = campaign
    }
}

public struct DaemonQualificationCampaignRevokePayload: Codable, Sendable, Equatable {
    public var id: UUID
    public var reason: String

    public init(id: UUID, reason: String) {
        self.id = id
        self.reason = reason
    }
}

public enum DaemonXPCRequestPayload: Codable, Sendable, Equatable {
    case snapshot(PXECore.SnapshotRequest)
    case listServiceEvents(PXECore.ServiceEventListingRequest)
    case listLibrarySources(PXECore.LibrarySourceListingRequest)
    case listRecipePacks(PXECore.RecipePackListingRequest)
    case listDownloads(PXECore.DownloadListingRequest)
    case listImageLocations(PXECore.ImageLocationListingRequest)
    case listCatalogMetadata(PXECore.CatalogMetadataListingRequest)
    case mutateCatalogMetadata(PXECore.CatalogMetadataMutationRequest)
    case bulkMutateImageMetadata(PXECore.ImageMetadataBulkRequest)
    case claimManagementOwner(PXECore.ManagementOwnerClaim)
    case start(DaemonStartPayload)
    case stop(DaemonStopPayload)
    case heartbeat(DaemonHeartbeatPayload)
    case importImage(DaemonImportPayload)
    case attachImageLocation(PXECore.ImageLocationAttachmentRequest)
    case reconcileLibrarySourceObservation(PXECore.LibrarySourceObservationReconciliationRequest)
    case prepareReferencedImage(PXECore.ReferencedImagePreparationRequest)
    case detachImageLocation(PXECore.ImageLocationDetachmentRequest)
    case setPrimaryImageLocation(PXECore.ImageLocationPrimarySelectionRequest)
    case preflightImageRemoval(PXECore.ImageRemovalPreflightRequest)
    case removeImage(PXECore.ImageRemovalExecutionRequest)
    case upsertLibrarySource(PXECore.LibrarySourceUpsertRequest)
    case removeLibrarySource(PXECore.LibrarySourceRemovalRequest)
    case commitLibrarySourceScan(PXECore.LibrarySourceScanCommitRequest)
    case pruneLibrarySourceDerivedCache(PXECore.LibrarySourceDerivedCachePruneRequest)
    case installRecipePack(PXECore.RecipePackInstallRequest)
    case activateRecipePack(PXECore.RecipePackActivationRequest)
    case rollbackRecipePack(PXECore.RecipePackRollbackRequest)
    case removeRecipePack(PXECore.RecipePackRemovalRequest)
    case installUserTrustedDownloadSource(PXECore.UserTrustedDownloadSourceInstallRequest)
    case removeUserTrustedDownloadSource(PXECore.UserTrustedDownloadSourceRemovalRequest)
    case createDownloadJob(PXECore.DownloadJobCreationRequest)
    case controlDownloadJob(PXECore.DownloadJobControlRequest)
    case listQualificationAuthority(DaemonQualificationAuthorityListRequest)
    case acceptQualificationEvidence(DaemonQualificationEvidenceAcceptPayload)
    case revokeQualificationEvidence(DaemonQualificationEvidenceRevokePayload)
    case acceptQualificationCampaign(DaemonQualificationCampaignAcceptPayload)
    case revokeQualificationCampaign(DaemonQualificationCampaignRevokePayload)
    case localTestClientBridgeCapabilities(LocalTestClientBridgeCapabilitiesRequest)
    case prepareLocalTestClientBridge(LocalTestClientBridgePrepareRequest)
    case registerLocalTestClientBridge(LocalTestClientBridgeRegisterRequest)
    case revokeLocalTestClientBridge(LocalTestClientBridgeReference)
    case localTestClientBridgeStatus(LocalTestClientBridgeReference)
    case launchTestClient(DaemonTestClientLaunchPayload)
    case stopTestClient(DaemonTestClientStopPayload)
    case testClientStatus(DaemonTestClientStatusRequest)
    case diagnostics(DaemonDiagnosticPayload)
    case migrateDataRoot(DaemonDataRootMigrationPayload)
    case installMiniTFTPPayload(DaemonMiniTFTPPayloadInstall)
    case clearMiniTFTPPayload
    case prepareWindowsSMBSession(DaemonWindowsSMBSessionPreparePayload)
    case completeWindowsSMBSession(DaemonWindowsSMBSessionCompletePayload)
    case revokeWindowsSMBSession(DaemonWindowsSMBSessionRevokePayload)

    public var kind: DaemonXPCRequestKind {
        switch self {
        case .snapshot: .snapshot
        case .listServiceEvents: .listServiceEvents
        case .listLibrarySources: .listLibrarySources
        case .listRecipePacks: .listRecipePacks
        case .listDownloads: .listDownloads
        case .listImageLocations: .listImageLocations
        case .listCatalogMetadata: .listCatalogMetadata
        case .mutateCatalogMetadata: .mutateCatalogMetadata
        case .bulkMutateImageMetadata: .bulkMutateImageMetadata
        case .claimManagementOwner: .claimManagementOwner
        case .start: .start
        case .stop: .stop
        case .heartbeat: .heartbeat
        case .importImage: .importImage
        case .attachImageLocation: .attachImageLocation
        case .reconcileLibrarySourceObservation: .reconcileLibrarySourceObservation
        case .prepareReferencedImage: .prepareReferencedImage
        case .detachImageLocation: .detachImageLocation
        case .setPrimaryImageLocation: .setPrimaryImageLocation
        case .preflightImageRemoval: .preflightImageRemoval
        case .removeImage: .removeImage
        case .upsertLibrarySource: .upsertLibrarySource
        case .removeLibrarySource: .removeLibrarySource
        case .commitLibrarySourceScan: .commitLibrarySourceScan
        case .pruneLibrarySourceDerivedCache: .pruneLibrarySourceDerivedCache
        case .installRecipePack: .installRecipePack
        case .activateRecipePack: .activateRecipePack
        case .rollbackRecipePack: .rollbackRecipePack
        case .removeRecipePack: .removeRecipePack
        case .installUserTrustedDownloadSource: .installUserTrustedDownloadSource
        case .removeUserTrustedDownloadSource: .removeUserTrustedDownloadSource
        case .createDownloadJob: .createDownloadJob
        case .controlDownloadJob: .controlDownloadJob
        case .listQualificationAuthority: .listQualificationAuthority
        case .acceptQualificationEvidence: .acceptQualificationEvidence
        case .revokeQualificationEvidence: .revokeQualificationEvidence
        case .acceptQualificationCampaign: .acceptQualificationCampaign
        case .revokeQualificationCampaign: .revokeQualificationCampaign
        case .localTestClientBridgeCapabilities: .localTestClientBridgeCapabilities
        case .prepareLocalTestClientBridge: .prepareLocalTestClientBridge
        case .registerLocalTestClientBridge: .registerLocalTestClientBridge
        case .revokeLocalTestClientBridge: .revokeLocalTestClientBridge
        case .localTestClientBridgeStatus: .localTestClientBridgeStatus
        case .launchTestClient: .launchTestClient
        case .stopTestClient: .stopTestClient
        case .testClientStatus: .testClientStatus
        case .diagnostics: .diagnostics
        case .migrateDataRoot: .migrateDataRoot
        case .installMiniTFTPPayload: .installMiniTFTPPayload
        case .clearMiniTFTPPayload: .clearMiniTFTPPayload
        case .prepareWindowsSMBSession: .prepareWindowsSMBSession
        case .completeWindowsSMBSession: .completeWindowsSMBSession
        case .revokeWindowsSMBSession: .revokeWindowsSMBSession
        }
    }

    fileprivate var defaultTimeout: TimeInterval {
        switch self {
        case .importImage, .attachImageLocation, .reconcileLibrarySourceObservation,
             .prepareReferencedImage: 7_200
        case .start(let payload):
            payload.qualificationCapture == nil ? 300 : 600
        case .stop: 300
        case .launchTestClient: 300
        case .installRecipePack: 120
        case .installMiniTFTPPayload: 120
        case .prepareWindowsSMBSession: 600
        case .completeWindowsSMBSession: 120
        case .diagnostics: 120
        default: 30
        }
    }
}

public enum DaemonXPCResponsePayload: Codable, Sendable, Equatable {
    case snapshot(PXECore.ServiceSnapshot)
    case serviceEventsListed(PXECore.ServiceEventPage)
    case librarySourcesListed(PXECore.LibrarySourceListing)
    case recipePacksListed(PXECore.RecipePackListing)
    case downloadsListed(PXECore.DownloadListing)
    case imageLocationsListed(PXECore.ImageLocationDisclosureListing)
    case catalogMetadataListed(PXECore.CatalogMetadataPage)
    case catalogMetadataMutated(PXECore.CatalogMetadataMutationReceipt)
    case imageMetadataBulkMutated(PXECore.ImageMetadataBulkResult)
    case managementOwnerClaimed(PXECore.ServiceSnapshot)
    case serverStarted(PXECore.ServiceSnapshot)
    case serverStopped(PXECore.ServiceSnapshot)
    case heartbeatAccepted(PXECore.ServiceSnapshot)
    case imageImported(PXECore.ServiceSnapshot)
    case imageLocationAttached(PXECore.ImageLocationMutationResult)
    case librarySourceObservationReconciled(PXECore.LibrarySourceObservationReconciliationResult)
    case referencedImagePrepared(PXECore.ReferencedImagePreparationResult)
    case imageLocationDetached(PXECore.ImageLocationMutationResult)
    case primaryImageLocationSet(PXECore.ImageLocationMutationResult)
    case imageRemovalPrepared(PXECore.ImageRemovalPreflightResponse)
    case imageRemoved(PXECore.ImageRemovalResponse)
    case librarySourceUpserted(PXECore.LibrarySourceListing)
    case librarySourceRemoved(PXECore.LibrarySourceListing)
    case librarySourceScanCommitted(PXECore.LibrarySourceListing)
    case librarySourceDerivedCachePruned(PXECore.LibrarySourceDerivedCachePruneResult)
    case recipePackInstalled(PXECore.RecipePackMutationResult)
    case recipePackActivated(PXECore.RecipePackMutationResult)
    case recipePackRolledBack(PXECore.RecipePackMutationResult)
    case recipePackRemoved(PXECore.RecipePackMutationResult)
    case userTrustedDownloadSourceInstalled(PXECore.DownloadSourceMutationResult)
    case userTrustedDownloadSourceRemoved(PXECore.DownloadSourceMutationResult)
    case downloadJobCreated(PXECore.DownloadJobMutationResult)
    case downloadJobControlled(PXECore.DownloadJobMutationResult)
    case qualificationAuthorityListed(PXECore.QualificationAuthoritySnapshot)
    case qualificationEvidenceAccepted(PXECore.QualificationEvidenceRecord)
    case qualificationEvidenceRevoked(PXECore.QualificationEvidenceRecord)
    case qualificationCampaignAccepted(PXECore.QualificationCampaignRecord)
    case qualificationCampaignRevoked(PXECore.QualificationCampaignRecord)
    case localTestClientBridgeCapabilities(LocalTestClientBridgeCapabilities)
    case localTestClientBridgePrepared(LocalTestClientBridgeGrant)
    case localTestClientBridgeRegistered(LocalTestClientBridgeStatus)
    case localTestClientBridgeRevoked(LocalTestClientBridgeStatus)
    case localTestClientBridgeStatus(LocalTestClientBridgeStatus)
    case testClientLaunched(PXECore.TestClientStatus)
    case testClientStopped(PXECore.TestClientStatus)
    case testClientStatus(PXECore.TestClientStatus)
    case diagnosticsCompleted(PXECore.ServiceSnapshot)
    case dataRootMigrated(PXECore.DataRootMigrationResult)
    case miniTFTPPayloadInstalled(PXECore.MiniTFTPPayloadInstallResult)
    case miniTFTPPayloadCleared
    case windowsSMBSessionVerificationRequired(DaemonWindowsSMBVerificationChallenge)
    case windowsSMBSessionPrepared(DaemonWindowsSMBSessionPreparation)
    case windowsSMBSessionRevoked

    public var kind: DaemonXPCRequestKind {
        switch self {
        case .snapshot: .snapshot
        case .serviceEventsListed: .listServiceEvents
        case .librarySourcesListed: .listLibrarySources
        case .recipePacksListed: .listRecipePacks
        case .downloadsListed: .listDownloads
        case .imageLocationsListed: .listImageLocations
        case .catalogMetadataListed: .listCatalogMetadata
        case .catalogMetadataMutated: .mutateCatalogMetadata
        case .imageMetadataBulkMutated: .bulkMutateImageMetadata
        case .managementOwnerClaimed: .claimManagementOwner
        case .serverStarted: .start
        case .serverStopped: .stop
        case .heartbeatAccepted: .heartbeat
        case .imageImported: .importImage
        case .imageLocationAttached: .attachImageLocation
        case .librarySourceObservationReconciled: .reconcileLibrarySourceObservation
        case .referencedImagePrepared: .prepareReferencedImage
        case .imageLocationDetached: .detachImageLocation
        case .primaryImageLocationSet: .setPrimaryImageLocation
        case .imageRemovalPrepared: .preflightImageRemoval
        case .imageRemoved: .removeImage
        case .librarySourceUpserted: .upsertLibrarySource
        case .librarySourceRemoved: .removeLibrarySource
        case .librarySourceScanCommitted: .commitLibrarySourceScan
        case .librarySourceDerivedCachePruned: .pruneLibrarySourceDerivedCache
        case .recipePackInstalled: .installRecipePack
        case .recipePackActivated: .activateRecipePack
        case .recipePackRolledBack: .rollbackRecipePack
        case .recipePackRemoved: .removeRecipePack
        case .userTrustedDownloadSourceInstalled: .installUserTrustedDownloadSource
        case .userTrustedDownloadSourceRemoved: .removeUserTrustedDownloadSource
        case .downloadJobCreated: .createDownloadJob
        case .downloadJobControlled: .controlDownloadJob
        case .qualificationAuthorityListed: .listQualificationAuthority
        case .qualificationEvidenceAccepted: .acceptQualificationEvidence
        case .qualificationEvidenceRevoked: .revokeQualificationEvidence
        case .qualificationCampaignAccepted: .acceptQualificationCampaign
        case .qualificationCampaignRevoked: .revokeQualificationCampaign
        case .localTestClientBridgeCapabilities: .localTestClientBridgeCapabilities
        case .localTestClientBridgePrepared: .prepareLocalTestClientBridge
        case .localTestClientBridgeRegistered: .registerLocalTestClientBridge
        case .localTestClientBridgeRevoked: .revokeLocalTestClientBridge
        case .localTestClientBridgeStatus: .localTestClientBridgeStatus
        case .testClientLaunched: .launchTestClient
        case .testClientStopped: .stopTestClient
        case .testClientStatus: .testClientStatus
        case .diagnosticsCompleted: .diagnostics
        case .dataRootMigrated: .migrateDataRoot
        case .miniTFTPPayloadInstalled: .installMiniTFTPPayload
        case .miniTFTPPayloadCleared: .clearMiniTFTPPayload
        case .windowsSMBSessionVerificationRequired: .prepareWindowsSMBSession
        case .windowsSMBSessionPrepared: .completeWindowsSMBSession
        case .windowsSMBSessionRevoked: .revokeWindowsSMBSession
        }
    }

    fileprivate var embeddedCommandID: UUID? {
        switch self {
        case .imageRemovalPrepared(let response): response.commandID
        case .imageRemoved(let response): response.commandID
        case .imageMetadataBulkMutated(let response): response.commandID
        case .imageLocationAttached(let response),
             .imageLocationDetached(let response),
             .primaryImageLocationSet(let response): response.commandID
        case .librarySourceObservationReconciled(let response): response.commandID
        case .referencedImagePrepared(let response): response.commandID
        case .recipePackInstalled(let response),
             .recipePackActivated(let response),
             .recipePackRolledBack(let response),
             .recipePackRemoved(let response): response.commandID
        case .userTrustedDownloadSourceInstalled(let response),
             .userTrustedDownloadSourceRemoved(let response): response.commandID
        case .downloadJobCreated(let response),
             .downloadJobControlled(let response): response.commandID
        default: nil
        }
    }
}

public enum DaemonXPCResponseResult: Codable, Sendable, Equatable {
    case success(DaemonXPCResponsePayload)
    case failure(PXECore.ServiceErrorDTO)
}

public struct DaemonXPCRequest: Codable, Sendable, Equatable {
    public static let maximumDeadlineHorizon: TimeInterval = 4 * 60 * 60

    public var protocolVersion: Int
    public var commandID: UUID
    public var correlationID: UUID
    public var issuedAt: Date
    public var deadline: Date
    public var payload: DaemonXPCRequestPayload

    public init(
        protocolVersion: Int = BackendCapabilities.protocolVersion,
        commandID: UUID = UUID(),
        correlationID: UUID = UUID(),
        issuedAt: Date = Date(),
        deadline: Date? = nil,
        payload: DaemonXPCRequestPayload
    ) {
        self.protocolVersion = protocolVersion
        self.commandID = commandID
        self.correlationID = correlationID
        self.issuedAt = issuedAt
        self.deadline = deadline ?? issuedAt.addingTimeInterval(payload.defaultTimeout)
        self.payload = payload
    }

    public var kind: DaemonXPCRequestKind { payload.kind }

    public func validate(at now: Date = Date()) throws {
        guard protocolVersion == BackendCapabilities.protocolVersion else {
            throw DaemonXPCContractError.unsupportedVersion(protocolVersion)
        }
        let horizon = deadline.timeIntervalSince(issuedAt)
        let remaining = deadline.timeIntervalSince(now)
        guard issuedAt.timeIntervalSince1970.isFinite,
              deadline.timeIntervalSince1970.isFinite,
              horizon > 0,
              horizon <= Self.maximumDeadlineHorizon,
              remaining <= Self.maximumDeadlineHorizon else {
            throw DaemonXPCContractError.invalidDeadline
        }
        guard now <= deadline else { throw DaemonXPCContractError.deadlineExceeded }
        switch payload {
        case .listServiceEvents(let request): try request.validate()
        case .listDownloads(let request): try request.validate()
        case .listLibrarySources(let request): try request.validate()
        case .listImageLocations:
            break
        case .listCatalogMetadata(let request): try request.validate()
        case .mutateCatalogMetadata(let request): try request.mutation.validateForPersistence()
        case .bulkMutateImageMetadata(let request): try request.validate()
        case .upsertLibrarySource(let request): try request.source.validateForPersistence()
        case .removeLibrarySource(let request):
            guard (1...UInt64(Int64.max)).contains(request.expectedRevision) else {
                throw PXECore.LibrarySourceContractError.invalid("The source removal revision is invalid.")
            }
        case .commitLibrarySourceScan(let request): try request.result.validateForPersistence()
        case .pruneLibrarySourceDerivedCache(let request): try request.validate()
        case .installRecipePack(let request): try request.validate()
        case .activateRecipePack(let request): try request.validate()
        case .rollbackRecipePack(let request): try request.validate()
        case .removeRecipePack(let request): try request.validate()
        case .installUserTrustedDownloadSource(let request): try request.validate()
        case .removeUserTrustedDownloadSource(let request): try request.validate()
        case .createDownloadJob(let request): try request.validate()
        case .controlDownloadJob(let request): try request.validate()
        case .listQualificationAuthority:
            break
        case .acceptQualificationEvidence(let payload): try payload.validate()
        case .revokeQualificationEvidence(let payload): try payload.validate()
        case .acceptQualificationCampaign(let payload): try payload.validate()
        case .revokeQualificationCampaign(let payload): try payload.validate()
        case .claimManagementOwner(let request): try request.validate()
        case .start(let payload): try payload.validate()
        case .stop(let payload): try payload.validate()
        case .heartbeat(let payload): try payload.validate()
        case .importImage(let payload): try payload.validate()
        case .attachImageLocation(let request): try request.validate()
        case .reconcileLibrarySourceObservation(let request): try request.validate()
        case .prepareReferencedImage(let request): try request.validate()
        case .detachImageLocation(let request): try request.validate()
        case .setPrimaryImageLocation(let request): try request.validate()
        case .preflightImageRemoval(let request): try request.validate()
        case .removeImage(let request): try request.validate()
        case .localTestClientBridgeCapabilities(let payload): try payload.validate()
        case .prepareLocalTestClientBridge(let payload): try payload.validate()
        case .registerLocalTestClientBridge(let payload): try payload.validate()
        case .revokeLocalTestClientBridge(let payload): try payload.validate()
        case .localTestClientBridgeStatus(let payload): try payload.validate()
        case .diagnostics(let payload): try payload.validate()
        case .migrateDataRoot(let payload): try payload.validate()
        case .installMiniTFTPPayload(let payload): try payload.validateForPersistence()
        case .clearMiniTFTPPayload:
            break
        case .prepareWindowsSMBSession(let payload): try payload.validate()
        case .completeWindowsSMBSession(let payload): try payload.validate()
        case .revokeWindowsSMBSession(let payload): try payload.validate()
        default: break
        }
    }

    /// Applies the current v22 capability gate after ordinary envelope and
    /// payload decoding. Historical records may decode an absent lease, but a
    /// live descriptor mutation must not execute without one.
    public func validateCurrentSourceLeaseMutation(at now: Date = Date()) throws {
        try validate(at: now)
        switch payload {
        case .reconcileLibrarySourceObservation(let request):
            guard request.sourceLease != nil else {
                throw DaemonXPCContractError.sourceLeaseRequired
            }
            try request.validateForCurrentMutation()
        case .prepareReferencedImage(let request):
            guard request.sourceLease != nil else {
                throw DaemonXPCContractError.sourceLeaseRequired
            }
            try request.validateForCurrentMutation()
        default:
            break
        }
    }
}

private extension PXECore.ImageRemovalPreflightRequest {
    static let maximumTargets = 32

    func validate() throws {
        guard !targets.isEmpty else {
            throw ServiceError.invalidConfiguration("The image-removal preflight has no targets.")
        }
        guard targets.count <= Self.maximumTargets else {
            throw ServiceError.invalidConfiguration("The image-removal preflight target list is too large.")
        }
        guard Set(targets).count == targets.count else {
            throw ServiceError.invalidConfiguration("The image-removal preflight contains duplicated targets.")
        }
        let exactManagedLocationIDs = targets.compactMap(\.managedImageLocationID)
        let containsAggregateManagedScope = targets.contains { target in
            if case .managedISOCopy = target { return true }
            return false
        }
        guard exactManagedLocationIDs.isEmpty || !containsAggregateManagedScope else {
            throw ServiceError.invalidConfiguration(
                "An exact managed-copy target cannot be mixed with the aggregate managed-copy scope."
            )
        }
        guard exactManagedLocationIDs.isEmpty
                || (exactManagedLocationIDs.count == 1 && targets.count == 1) else {
            throw ServiceError.invalidConfiguration(
                "Selective managed-copy deletion requires exactly one exact managed location and no other removal scope."
            )
        }
    }
}

private extension PXECore.ImageRemovalExecutionRequest {
    func validate() throws {
        guard confirmationToken != UUID(uuidString: "00000000-0000-0000-0000-000000000000") else {
            throw ServiceError.invalidConfiguration("The image-removal confirmation token is invalid.")
        }
    }
}

private extension PXECore.ImageRemovalPreflightResponse {
    func validate(for request: DaemonXPCRequestPayload) throws {
        guard case .preflightImageRemoval(let preflightRequest) = request else {
            throw DaemonXPCContractError.kindMismatch
        }
        try preflightRequest.validate()
        guard preflight.imageID == preflightRequest.imageID else {
            throw ServiceError.invalidConfiguration("The image-removal preflight response is not bound to the request image.")
        }

        let exactManagedLocationIDs = preflightRequest.targets.compactMap(\.managedImageLocationID)
        guard let exactLocationID = exactManagedLocationIDs.first else {
            guard preflight.managedCopyConsequence == nil else {
                throw ServiceError.invalidConfiguration(
                    "An aggregate image-removal preflight cannot contain a selective managed-copy consequence."
                )
            }
            return
        }
        guard preflight.canExecute else {
            guard !preflight.blockers.isEmpty,
                  preflight.confirmationToken == nil,
                  preflight.managedCopyConsequence == nil,
                  preflight.resolvedTargets.count <= 1 else {
                throw ServiceError.invalidConfiguration(
                    "A blocked selective managed-copy preflight contains executable consequence state."
                )
            }
            if let resolved = preflight.resolvedTargets.first {
                guard resolved.managedImageLocationID == exactLocationID,
                      resolved.ownership == .pxeStudioManaged else {
                    throw ServiceError.invalidConfiguration(
                        "The blocked selective managed-copy preflight is not bound to its requested location."
                    )
                }
            }
            return
        }
        guard let consequence = preflight.managedCopyConsequence else {
            throw ServiceError.invalidConfiguration(
                "The selective managed-copy preflight has no authoritative consequence."
            )
        }
        do {
            try consequence.validate()
        } catch let error as PXECore.ImageLocationContractError {
            throw ServiceError.invalidConfiguration(error.localizedDescription)
        }
        guard consequence.affectedLocation.id == exactLocationID,
              consequence.affectedLocation.canonicalImageID == preflightRequest.imageID,
              preflight.resolvedTargets.count == 1,
              let resolved = preflight.resolvedTargets.first,
              resolved.managedImageLocationID == exactLocationID,
              resolved.ownership == .pxeStudioManaged,
              resolved.exists,
              let exactPath = resolved.exactPath,
              let storedFilename = consequence.affectedLocation.storedFilename,
              exactPath.hasPrefix("/"),
              URL(fileURLWithPath: exactPath).lastPathComponent
                == storedFilename else {
            throw ServiceError.invalidConfiguration(
                "The selective managed-copy preflight is not bound to its exact requested location and resolved target."
            )
        }
    }
}

private extension PXECore.ImageRemovalResponse {
    func validate() throws {
        guard commandID == operationID,
              commandID == auditResult.operationID,
              catalogRevision == auditResult.catalogRevision,
              cleanupPending == auditResult.cleanupPending else {
            throw ServiceError.invalidConfiguration(
                "The image-removal response metadata does not match its audit result."
            )
        }
    }
}

private extension DaemonStartPayload {
    func validate() throws {
        try DaemonXPCValidationConstraints.validateInterface(interfaceName, field: "interface")
        try DaemonXPCValidationConstraints.validateIPv4Address(address, field: "server address")
        try DaemonXPCValidationConstraints.validatePort(httpPort, field: "HTTP port")
        guard proxyModeOnly else {
            throw ServiceError.invalidConfiguration("Full DHCP mode is not supported; proxy mode is mandatory.")
        }
        if let qualificationCapture {
            guard qualificationCapture.imageID != PXECoreContractIdentifiers.zeroUUID else {
                throw ServiceError.invalidConfiguration("The qualification capture image is invalid.")
            }
            guard (5...14400).contains(qualificationCapture.durationSeconds) else {
                throw ServiceError.invalidConfiguration("The qualification capture duration must be 5 to 14400 seconds.")
            }
            guard qualificationCapture.firmware == .legacyBIOS || qualificationCapture.firmware == .uefiX64 else {
                throw ServiceError.invalidConfiguration("Secure Boot qualification capture requires its separate gate.")
            }
            if let clientBinding = qualificationCapture.clientBinding,
               !WindowsSMBCredentialBrokerConfiguration.isCanonicalMACBinding(clientBinding) {
                throw ServiceError.invalidConfiguration("The qualification capture client binding is invalid.")
            }
        }
    }
}

private extension DaemonQualificationEvidenceAcceptPayload {
    func validate() throws {
        guard record.schemaVersion == PXECore.QualificationEvidenceRecord.currentSchema else {
            throw ServiceError.invalidConfiguration(
                "New qualification acceptance requires a schema-2 record."
            )
        }
        do {
            try record.validate()
        } catch let error as PXECore.QualificationEvidenceContractError {
            throw ServiceError.invalidConfiguration(error.localizedDescription)
        }
    }
}

private extension DaemonQualificationCampaignAcceptPayload {
    func validate() throws {
        do {
            try campaign.validate()
        } catch let error as PXECore.QualificationEvidenceContractError {
            throw ServiceError.invalidConfiguration(error.localizedDescription)
        }
    }
}

private extension DaemonQualificationEvidenceRevokePayload {
    func validate() throws {
        guard !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              reason.utf8.count <= 4_096 else {
            throw ServiceError.invalidConfiguration("The qualification revocation reason is invalid.")
        }
    }
}

private extension DaemonQualificationCampaignRevokePayload {
    func validate() throws {
        guard !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              reason.utf8.count <= 4_096 else {
            throw ServiceError.invalidConfiguration("The qualification campaign revocation reason is invalid.")
        }
    }
}

private extension DaemonStopPayload {
    func validate() throws {
        guard reason.utf8.count <= DaemonXPCValidationConstraints.maximumReasonLength else {
            throw ServiceError.invalidConfiguration("The proposed stop reason is invalid.")
        }
        guard gracePeriod.isFinite, gracePeriod >= 0, gracePeriod <= 30 else {
            throw ServiceError.invalidConfiguration("The proposed stop grace period is invalid.")
        }
    }
}

private extension DaemonHeartbeatPayload {
    func validate() throws {
        guard processIdentifier > 0 else {
            throw ServiceError.invalidConfiguration("The proposed process identifier is invalid.")
        }
    }
}

private extension DaemonImportPayload {
    func validate() throws {
        try DaemonXPCValidationConstraints.validateISOFilename(originalFilename)
        if let preferredDisplayName {
            let normalized = preferredDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard normalized.utf8.count <= DaemonXPCValidationConstraints.maximumPreferredDisplayNameLength else {
                throw ServiceError.invalidConfiguration("The proposed display name is too long.")
            }
        }
    }
}

private extension DaemonDiagnosticPayload {
    func validate() throws {
        if let selectedInterface {
            try DaemonXPCValidationConstraints.validateInterface(
                selectedInterface,
                field: "selected diagnostic interface"
            )
        }
        if let address {
            try DaemonXPCValidationConstraints.validateIPv4Address(address, field: "diagnostic address")
        }
        try DaemonXPCValidationConstraints.validatePort(httpPort, field: "diagnostic HTTP port")
    }
}

private extension DaemonDataRootMigrationPayload {
    func validate() throws {
        guard targetUserIdentifier > 0,
              targetRoot.isFileURL,
              targetRoot.path.hasPrefix("/"),
              targetRoot.standardizedFileURL == targetRoot,
              targetRoot.lastPathComponent == "PXEase" else {
            throw ServiceError.invalidConfiguration(
                "The data-root migration target must be an absolute standardized IPXease root for a non-root user."
            )
        }
    }
}

public struct DaemonXPCResponse: Codable, Sendable, Equatable {
    public var protocolVersion: Int
    public var commandID: UUID
    public var correlationID: UUID
    public var kind: DaemonXPCRequestKind
    public var completedAt: Date
    public var result: DaemonXPCResponseResult

    public init(
        protocolVersion: Int = BackendCapabilities.protocolVersion,
        commandID: UUID,
        correlationID: UUID,
        kind: DaemonXPCRequestKind,
        completedAt: Date = Date(),
        result: DaemonXPCResponseResult
    ) {
        self.protocolVersion = protocolVersion
        self.commandID = commandID
        self.correlationID = correlationID
        self.kind = kind
        self.completedAt = completedAt
        self.result = result
    }

    public static func success(
        for request: DaemonXPCRequest,
        payload: DaemonXPCResponsePayload,
        completedAt: Date = Date()
    ) -> Self {
        Self(
            protocolVersion: request.protocolVersion,
            commandID: request.commandID,
            correlationID: request.correlationID,
            kind: request.kind,
            completedAt: completedAt,
            result: .success(payload)
        )
    }

    public static func failure(
        for request: DaemonXPCRequest,
        error: PXECore.ServiceErrorDTO,
        completedAt: Date = Date()
    ) -> Self {
        Self(
            protocolVersion: request.protocolVersion,
            commandID: request.commandID,
            correlationID: request.correlationID,
            kind: request.kind,
            completedAt: completedAt,
            result: .failure(error)
        )
    }

    public var failure: PXECore.ServiceErrorDTO? {
        guard case .failure(let error) = result else { return nil }
        return error
    }

    @available(*, deprecated, message: "Inspect the structured failure value instead.")
    public var errorMessage: String? { failure?.message }

    public func successPayload(for request: DaemonXPCRequest) throws -> DaemonXPCResponsePayload {
        try validate(for: request)
        switch result {
        case .success(let payload): return payload
        case .failure(let error): throw error
        }
    }

    public func validate(for request: DaemonXPCRequest) throws {
        guard protocolVersion == BackendCapabilities.protocolVersion,
              protocolVersion == request.protocolVersion else {
            throw DaemonXPCContractError.unsupportedVersion(protocolVersion)
        }
        guard correlationID == request.correlationID else {
            throw DaemonXPCContractError.correlationMismatch
        }
        guard commandID == request.commandID else {
            throw DaemonXPCContractError.commandMismatch
        }
        guard kind == request.kind else { throw DaemonXPCContractError.kindMismatch }
        guard completedAt <= request.deadline else { throw DaemonXPCContractError.deadlineExceeded }
        if case .success(let payload) = result {
            guard payload.kind == request.kind else { throw DaemonXPCContractError.kindMismatch }
            switch (request.payload, payload) {
            case (.listServiceEvents(let listingRequest), .serviceEventsListed(let page)):
                try page.validate(for: listingRequest)
            case (.listCatalogMetadata(let listingRequest), .catalogMetadataListed(let page)):
                try page.validate(for: listingRequest)
            case (.listLibrarySources(let listingRequest), .librarySourcesListed(let listing)):
                try listing.validate(for: listingRequest)
            case (.listImageLocations(let listingRequest), .imageLocationsListed(let listing)):
                try listing.validate()
                guard listing.canonicalImageID == listingRequest.imageID else {
                    throw ServiceError.invalidConfiguration(
                        "The image-location listing is not bound to the requested canonical image."
                    )
                }
            case (.upsertLibrarySource(let upsertRequest), .librarySourceUpserted(let listing)):
                try listing.validate(for: .init())
                guard listing.sources.contains(where: { $0.id == upsertRequest.source.id }) else {
                    throw PXECore.LibrarySourceContractError.invalid(
                        "The source upsert response omits the saved source."
                    )
                }
            case (.removeLibrarySource, .librarySourceRemoved(let listing)):
                try listing.validate(for: .init())
            case (.commitLibrarySourceScan(let scanCommit), .librarySourceScanCommitted(let listing)):
                try listing.validate(for: .init(sourceID: scanCommit.result.sourceID))
            case (
                .pruneLibrarySourceDerivedCache(let pruneRequest),
                .librarySourceDerivedCachePruned(let result)
            ):
                try result.validate(for: pruneRequest)
            case (.mutateCatalogMetadata(let mutationRequest), .catalogMetadataMutated(let receipt)):
                try receipt.validate(for: mutationRequest.mutation)
            case (.bulkMutateImageMetadata(let bulkRequest), .imageMetadataBulkMutated(let result)):
                try result.validate(for: bulkRequest)
            case (.listRecipePacks, .recipePacksListed(let listing)):
                try listing.validate()
            case (.listDownloads, .downloadsListed(let listing)):
                try listing.validate()
            case (.installRecipePack, .recipePackInstalled(let result)),
                 (.activateRecipePack, .recipePackActivated(let result)),
                 (.rollbackRecipePack, .recipePackRolledBack(let result)),
                 (.removeRecipePack, .recipePackRemoved(let result)):
                try result.validate(commandID: request.commandID)
            case (.installUserTrustedDownloadSource, .userTrustedDownloadSourceInstalled(let result)),
                 (.removeUserTrustedDownloadSource, .userTrustedDownloadSourceRemoved(let result)):
                try result.validate(commandID: request.commandID)
            case (.createDownloadJob, .downloadJobCreated(let result)),
                 (.controlDownloadJob, .downloadJobControlled(let result)):
                try result.validate(commandID: request.commandID)
            case (.listQualificationAuthority, .qualificationAuthorityListed(let snapshot)):
                try snapshot.validate()
            case (
                .acceptQualificationEvidence(let acceptance),
                .qualificationEvidenceAccepted(let record)
            ):
                guard record == acceptance.record else { throw DaemonXPCContractError.kindMismatch }
                try record.validate()
            case (
                .revokeQualificationEvidence(let revocation),
                .qualificationEvidenceRevoked(let record)
            ):
                guard record.id == revocation.id, record.status == .revoked else {
                    throw DaemonXPCContractError.kindMismatch
                }
                try record.validate()
            case (
                .acceptQualificationCampaign(let acceptance),
                .qualificationCampaignAccepted(let campaign)
            ):
                guard campaign == acceptance.campaign else { throw DaemonXPCContractError.kindMismatch }
                try campaign.validate()
            case (
                .revokeQualificationCampaign(let revocation),
                .qualificationCampaignRevoked(let campaign)
            ):
                guard campaign.id == revocation.id, campaign.status == .revoked else {
                    throw DaemonXPCContractError.kindMismatch
                }
                try campaign.validate()
            case (.preflightImageRemoval, .imageRemovalPrepared(let result)):
                try result.validate(for: request.payload)
            case (.removeImage, .imageRemoved(let result)):
                try result.validate()
            case (.attachImageLocation(let mutationRequest), .imageLocationAttached(let result)):
                try result.validate(commandID: request.commandID, imageID: mutationRequest.imageID)
                try validateImageLocationMutationResult {
                    try result.validate(commandID: request.commandID, for: mutationRequest)
                }
            case (
                .reconcileLibrarySourceObservation(let reconciliationRequest),
                .librarySourceObservationReconciled(let result)
            ):
                try result.validate(commandID: request.commandID, for: reconciliationRequest)
            case (
                .prepareReferencedImage(let preparationRequest),
                .referencedImagePrepared(let result)
            ):
                try result.validate(commandID: request.commandID, for: preparationRequest)
            case (.detachImageLocation(let mutationRequest), .imageLocationDetached(let result)):
                try result.validate(commandID: request.commandID, imageID: mutationRequest.imageID)
                try validateImageLocationMutationResult {
                    try result.validate(commandID: request.commandID, for: mutationRequest)
                }
            case (.setPrimaryImageLocation(let mutationRequest), .primaryImageLocationSet(let result)):
                try result.validate(commandID: request.commandID, imageID: mutationRequest.imageID)
                try validateImageLocationMutationResult {
                    try result.validate(commandID: request.commandID, for: mutationRequest)
                }
            case (.localTestClientBridgeCapabilities(let submitted), .localTestClientBridgeCapabilities(let result)):
                try result.validate()
                guard result.supported == result.availableInterfaces.contains(submitted.interfaceName) else {
                    throw DaemonXPCContractError.kindMismatch
                }
            case (.prepareLocalTestClientBridge(let submitted), .localTestClientBridgePrepared(let result)):
                try result.validate()
                guard result.sessionID == submitted.sessionID, result.deploymentRun == submitted.deploymentRun,
                      result.network == submitted.network else { throw DaemonXPCContractError.kindMismatch }
            case (.registerLocalTestClientBridge(let submitted), .localTestClientBridgeRegistered(let result)):
                try result.validate()
                guard result.sessionID == submitted.sessionID, result.bridgeID == submitted.bridgeID,
                      result.launchNonce == submitted.launchNonce,
                      result.supervisorIdentity?.processIdentifier == submitted.guardianPID,
                      result.physicalClientIdentity?.processIdentifier == submitted.qemuPID,
                      result.state == (submitted.stage == .gatedChild ? .gatedChild : .active) else {
                    throw DaemonXPCContractError.kindMismatch
                }
            case (.revokeLocalTestClientBridge(let submitted), .localTestClientBridgeRevoked(let result)),
                 (.localTestClientBridgeStatus(let submitted), .localTestClientBridgeStatus(let result)):
                try result.validate()
                guard result.sessionID == submitted.sessionID,
                      submitted.bridgeID == nil || result.bridgeID == submitted.bridgeID else {
                    throw DaemonXPCContractError.kindMismatch
                }
            case (
                .prepareWindowsSMBSession(let preparationRequest),
                .windowsSMBSessionVerificationRequired(let challenge)
            ):
                try challenge.validate()
                guard challenge.admission.sessionID == preparationRequest.sessionID,
                      challenge.admission.shareName == preparationRequest.shareName,
                      challenge.admission.clientBinding == preparationRequest.clientBinding,
                      challenge.serverAddress == preparationRequest.serverAddress else {
                    throw DaemonXPCContractError.kindMismatch
                }
            case (
                .completeWindowsSMBSession(let completionRequest),
                .windowsSMBSessionPrepared(let preparation)
            ):
                try preparation.validate()
                guard preparation.admission == completionRequest.admission else {
                    throw DaemonXPCContractError.kindMismatch
                }
            default:
                break
            }
            if let embedded = payload.embeddedCommandID, embedded != commandID {
                throw DaemonXPCContractError.embeddedCommandMismatch
            }
        }
    }

    private func validateImageLocationMutationResult(
        _ validation: () throws -> Void
    ) throws {
        do {
            try validation()
        } catch let error as PXECore.ImageLocationContractError {
            throw ServiceError.invalidConfiguration(error.localizedDescription)
        }
    }
}

@objc(PXEDaemonXPCProtocol)
public protocol PXEDaemonXPCProtocol {
    func negotiateVersion(_ clientVersion: Int, withReply reply: @escaping (Int, NSError?) -> Void)
    func sendRequest(_ requestData: Data, withReply reply: @escaping (Data?, NSError?) -> Void)
    func importImage(
        _ requestData: Data,
        readOnlyFileHandle: FileHandle,
        withReply reply: @escaping (Data?, NSError?) -> Void
    )
    func attachImageLocation(
        _ requestData: Data,
        readOnlyFileHandle: FileHandle,
        withReply reply: @escaping (Data?, NSError?) -> Void
    )
    func reconcileLibrarySourceObservation(
        _ requestData: Data,
        readOnlyFileHandle: FileHandle,
        withReply reply: @escaping (Data?, NSError?) -> Void
    )
    func prepareReferencedImage(
        _ requestData: Data,
        readOnlyFileHandle: FileHandle,
        withReply reply: @escaping (Data?, NSError?) -> Void
    )
    func cancelRequest(_ correlationID: NSUUID)
}

public struct XPCClientCodeSigningValidator: Sendable {
    public let requirement: String

    public init(requirement: String) {
        self.requirement = requirement
    }

    public static func siblingApplicationRequirement(bundleIdentifier: String = "dev.pxestudio.app") throws -> String {
        guard bundleIdentifier == XPCPeerIdentityContract.applicationIdentifier else {
            throw ServiceError.invalidConfiguration("The helper requested an unexpected application identity.")
        }
        return try XPCPeerIdentityContract.resolvedApplicationRequirement()
    }

    public static func siblingHelperRequirement(bundleIdentifier: String = "dev.pxestudio.daemon") throws -> String {
        guard bundleIdentifier == XPCPeerIdentityContract.helperIdentifier else {
            throw ServiceError.invalidConfiguration("The application requested an unexpected helper identity.")
        }
        return try XPCPeerIdentityContract.resolvedHelperRequirement()
    }

    public static func siblingRequirement(bundleIdentifier: String) throws -> String {
        try XPCPeerIdentityContract.currentDeveloperRequirement(peerIdentifier: bundleIdentifier)
    }

    public func validate(_ connection: NSXPCConnection) -> Bool {
        // NSXPCConnection does not expose its audit token in the public macOS SDK. Resolve the
        // connected process immediately by PID, then apply the full designated requirement.
        let attributes = [kSecGuestAttributePid: NSNumber(value: connection.processIdentifier)] as CFDictionary
        var guestCode: SecCode?
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &guestCode) == errSecSuccess,
              let guestCode else { return false }
        var requirementObject: SecRequirement?
        guard SecRequirementCreateWithString(requirement as CFString, [], &requirementObject) == errSecSuccess,
              let requirementObject else { return false }
        return SecCodeCheckValidity(guestCode, [], requirementObject) == errSecSuccess
    }
}

public struct DaemonXPCClientIdentity: Sendable, Hashable {
    public let processIdentifier: Int32
    public let effectiveUserIdentifier: UInt32
    /// A daemon-assigned nonce identifying one accepted XPC connection.
    public let connectionGeneration: UUID

    public init(
        processIdentifier: Int32,
        effectiveUserIdentifier: UInt32,
        connectionGeneration: UUID = UUID()
    ) {
        self.processIdentifier = processIdentifier
        self.effectiveUserIdentifier = effectiveUserIdentifier
        self.connectionGeneration = connectionGeneration
    }
}

public typealias DaemonXPCRequestHandler = @Sendable (DaemonXPCRequest, DaemonXPCClientIdentity) async -> DaemonXPCResponse
public typealias DaemonXPCImportHandler = @Sendable (DaemonXPCRequest, FileHandle, DaemonXPCClientIdentity) async -> DaemonXPCResponse

public final class PXEDaemonXPCListener: NSObject, NSXPCListenerDelegate, @unchecked Sendable {
    private struct ActiveConnection {
        let connection: NSXPCConnection
        let service: DaemonXPCExportedService
        let identity: DaemonXPCClientIdentity
    }

    public static let defaultMachServiceName = "dev.pxestudio.daemon"
    private let listener: NSXPCListener
    private let validator: XPCClientCodeSigningValidator
    private let handler: DaemonXPCRequestHandler
    private let importHandler: DaemonXPCImportHandler
    private let admissionController: XPCWorkAdmissionController
    private let onConnectionInvalidated: (@Sendable (DaemonXPCClientIdentity) -> Void)?
    private let connectionGenerationProvider: @Sendable () -> UUID
    private let lifecycleLock = NSLock()
    private var activeConnections: [UUID: ActiveConnection] = [:]
    private var isInvalidated = false

    public convenience init(
        machServiceName: String = defaultMachServiceName,
        clientRequirement: String,
        admissionController: XPCWorkAdmissionController = XPCWorkAdmissionController(),
        onConnectionInvalidated: (@Sendable (DaemonXPCClientIdentity) -> Void)? = nil,
        handler: @escaping DaemonXPCRequestHandler,
        importHandler: @escaping DaemonXPCImportHandler
    ) {
        self.init(
            listener: NSXPCListener(machServiceName: machServiceName),
            clientRequirement: clientRequirement,
            admissionController: admissionController,
            onConnectionInvalidated: onConnectionInvalidated,
            connectionGenerationProvider: { UUID() },
            handler: handler,
            importHandler: importHandler
        )
    }

    /// Test seam for anonymous listeners. Production callers use the public
    /// initializer so the Mach-service listener and UUID source stay fixed.
    init(
        listener: NSXPCListener,
        clientRequirement: String,
        admissionController: XPCWorkAdmissionController = XPCWorkAdmissionController(),
        onConnectionInvalidated: (@Sendable (DaemonXPCClientIdentity) -> Void)? = nil,
        connectionGenerationProvider: @escaping @Sendable () -> UUID,
        handler: @escaping DaemonXPCRequestHandler,
        importHandler: @escaping DaemonXPCImportHandler
    ) {
        self.listener = listener
        self.validator = XPCClientCodeSigningValidator(requirement: clientRequirement)
        self.handler = handler
        self.importHandler = importHandler
        self.admissionController = admissionController
        self.onConnectionInvalidated = onConnectionInvalidated
        self.connectionGenerationProvider = connectionGenerationProvider
        super.init()
        listener.setConnectionCodeSigningRequirement(clientRequirement)
        listener.delegate = self
    }

    public func resume() { listener.resume() }

    /// Internal synchronization evidence for listener contract tests. The
    /// production listener continues to mutate this state only while holding
    /// `lifecycleLock`.
    var activeConnectionCount: Int {
        lifecycleLock.withLock { activeConnections.count }
    }

    /// Invalidates admission before cancelling connection-owned work. Callers
    /// that can await should prefer `invalidateAndDrain(timeout:)`.
    public func invalidate() {
        let active = beginInvalidation()
        for entry in active {
            entry.service.invalidate()
            entry.connection.invalidate()
        }
    }

    /// Stops accepting work, invalidates every accepted connection, and waits
    /// only to a shared deadline for cooperative cancellation. Non-cooperative
    /// tasks are detached from the registries at the deadline.
    @discardableResult
    public func invalidateAndDrain(timeout: TimeInterval = 5) async -> Bool {
        let active = beginInvalidation()
        for entry in active { entry.service.prepareForListenerShutdown() }
        for entry in active { entry.connection.invalidate() }

        let started = ServiceLeaseManager.systemMonotonicNanoseconds()
        let boundedTimeout = max(0, min(timeout, 30))
        let timeoutNanoseconds = UInt64(boundedTimeout * 1_000_000_000)
        let (sum, overflow) = started.addingReportingOverflow(timeoutNanoseconds)
        let deadline = overflow ? UInt64.max : sum
        var fullyDrained = true
        for entry in active {
            let now = ServiceLeaseManager.systemMonotonicNanoseconds()
            let remaining = now < deadline
                ? TimeInterval(deadline - now) / 1_000_000_000
                : 0
            if !(await entry.service.drainInvalidatedTasks(timeout: remaining)) {
                fullyDrained = false
            }
        }
        return fullyDrained
    }

    public func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        guard lifecycleLock.withLock({ !isInvalidated }) else { return false }
        guard validator.validate(connection) else {
            print("[pxedaemon] xpc reject connection pid=\(connection.processIdentifier)")
            return false
        }
        connection.exportedInterface = NSXPCInterface(with: PXEDaemonXPCProtocol.self)
        let connectionGeneration = connectionGenerationProvider()
        guard connectionGeneration != PXECoreContractIdentifiers.zeroUUID else {
            return false
        }
        let identity = DaemonXPCClientIdentity(
            processIdentifier: connection.processIdentifier,
            effectiveUserIdentifier: connection.effectiveUserIdentifier,
            connectionGeneration: connectionGeneration
        )
        let exportedService = DaemonXPCExportedService(
            identity: identity,
            admissionController: admissionController,
            handler: handler,
            importHandler: importHandler
        )
        connection.exportedObject = exportedService
        connection.interruptionHandler = { [weak exportedService] in exportedService?.invalidate() }
        connection.invalidationHandler = { [weak self, weak connection, weak exportedService] in
            exportedService?.invalidate()
            if let connection,
               let invalidated = self?.removeConnection(
                   for: connectionGeneration,
                   matching: connection
               ) {
                self?.onConnectionInvalidated?(invalidated.identity)
            }
        }
        let registered = lifecycleLock.withLock { () -> Bool in
            guard !isInvalidated,
                  activeConnections[connectionGeneration] == nil else { return false }
            activeConnections[connectionGeneration] = ActiveConnection(
                connection: connection,
                service: exportedService,
                identity: identity
            )
            return true
        }
        guard registered else {
            exportedService.invalidate()
            // Returning false is the documented NSXPCListener rejection path;
            // Foundation invalidates the peer after this delegate method
            // returns. Invalidating the still-unresumed server connection here
            // can consume that transition before the client observes it.
            return false
        }
        print("[pxedaemon] xpc accept connection pid=\(identity.processIdentifier) uid=\(identity.effectiveUserIdentifier) generation=\(identity.connectionGeneration.uuidString)")
        connection.resume()
        return true
    }

    private func beginInvalidation() -> [ActiveConnection] {
        // This must happen before taking or cancelling connection work so no
        // newly admitted request can race teardown.
        listener.invalidate()
        return lifecycleLock.withLock {
            isInvalidated = true
            let active = Array(activeConnections.values)
            activeConnections.removeAll(keepingCapacity: false)
            return active
        }
    }

    private func removeConnection(
        for generation: UUID,
        matching connection: NSXPCConnection
    ) -> ActiveConnection? {
        lifecycleLock.withLock {
            guard activeConnections[generation]?.connection === connection else {
                return nil
            }
            return activeConnections.removeValue(forKey: generation)
        }
    }
}

final class DaemonXPCExportedService: NSObject, PXEDaemonXPCProtocol, @unchecked Sendable {
    private static let maximumEnvelopeBytes = 2 * 1_024 * 1_024
    private let handler: DaemonXPCRequestHandler
    private let importHandler: DaemonXPCImportHandler
    private let identity: DaemonXPCClientIdentity
    private let admissionController: XPCWorkAdmissionController
    private let taskRegistry = XPCConnectionTaskRegistry()
    private let invalidationLock = NSLock()
    private var invalidationDrainScheduled = false

    init(
        identity: DaemonXPCClientIdentity,
        admissionController: XPCWorkAdmissionController,
        handler: @escaping DaemonXPCRequestHandler,
        importHandler: @escaping DaemonXPCImportHandler
    ) {
        self.identity = identity
        self.admissionController = admissionController
        self.handler = handler
        self.importHandler = importHandler
    }

    func negotiateVersion(_ clientVersion: Int, withReply reply: @escaping (Int, NSError?) -> Void) {
        guard clientVersion >= BackendCapabilities.protocolVersion else {
            reply(0, Self.transportError(
                code: "unsupportedVersion",
                message: "XPC protocol v\(BackendCapabilities.protocolVersion) is required."
            ))
            return
        }
        reply(BackendCapabilities.protocolVersion, nil)
    }

    func sendRequest(_ requestData: Data, withReply reply: @escaping (Data?, NSError?) -> Void) {
        let replyBox = XPCReplyBox(reply)
        do {
            let request = try Self.decodeRequest(requestData)
            guard let permit = admissionController.acquire(
                connectionID: identity.connectionGeneration,
                workClass: request.kind.workClass
            ) else {
                Self.encode(
                    .failure(for: request, error: Self.busyError(admissionController)),
                    replyTo: replyBox
                )
                return
            }
            launch(request: request, permit: permit, replyBox: replyBox) { [self] in
                let response = await self.handler(request, self.identity)
                return response
            }
        } catch {
            replyBox.call(nil, Self.transportError(
                code: "invalidEnvelope",
                message: "The XPC request could not be decoded or validated."
            ))
        }
    }

    func importImage(
        _ requestData: Data,
        readOnlyFileHandle: FileHandle,
        withReply reply: @escaping (Data?, NSError?) -> Void
    ) {
        handleReadOnlyFileRequest(
            requestData,
            readOnlyFileHandle: readOnlyFileHandle,
            expectedKind: .importImage,
            operationName: "ISO import",
            reply: reply
        )
    }

    func attachImageLocation(
        _ requestData: Data,
        readOnlyFileHandle: FileHandle,
        withReply reply: @escaping (Data?, NSError?) -> Void
    ) {
        handleReadOnlyFileRequest(
            requestData,
            readOnlyFileHandle: readOnlyFileHandle,
            expectedKind: .attachImageLocation,
            operationName: "referenced image-location attachment",
            reply: reply
        )
    }

    func reconcileLibrarySourceObservation(
        _ requestData: Data,
        readOnlyFileHandle: FileHandle,
        withReply reply: @escaping (Data?, NSError?) -> Void
    ) {
        handleReadOnlyFileRequest(
            requestData,
            readOnlyFileHandle: readOnlyFileHandle,
            expectedKind: .reconcileLibrarySourceObservation,
            operationName: "library source-observation reconciliation",
            reply: reply
        )
    }

    func prepareReferencedImage(
        _ requestData: Data,
        readOnlyFileHandle: FileHandle,
        withReply reply: @escaping (Data?, NSError?) -> Void
    ) {
        handleReadOnlyFileRequest(
            requestData,
            readOnlyFileHandle: readOnlyFileHandle,
            expectedKind: .prepareReferencedImage,
            operationName: "referenced image preparation",
            reply: reply
        )
    }

    private func handleReadOnlyFileRequest(
        _ requestData: Data,
        readOnlyFileHandle: FileHandle,
        expectedKind: DaemonXPCRequestKind,
        operationName: String,
        reply: @escaping (Data?, NSError?) -> Void
    ) {
        let replyBox = XPCReplyBox(reply)
        let request: DaemonXPCRequest
        do {
            request = try Self.decodeRequest(requestData)
        } catch {
            replyBox.call(nil, Self.transportError(
                code: "invalidEnvelope",
                message: "The XPC \(operationName) request could not be decoded or validated."
            ))
            return
        }
        guard request.kind == expectedKind else {
            Self.encode(
                .failure(for: request, error: PXECore.ServiceErrorDTO(
                    code: "invalidRequestKind",
                    message: "The file-handle request is not a valid \(operationName) operation.",
                    details: [
                        "expectedKind": expectedKind.rawValue,
                        "receivedKind": request.kind.rawValue,
                    ]
                )),
                replyTo: replyBox
            )
            return
        }
        // Decode compatibility remains deliberately broader than the live
        // descriptor-mutation contract. Enforce the negotiated v20 lease
        // capability before admitting work so a lease-free request cannot
        // consume a permit or reach the runtime mutation lane.
        do {
            try request.validateCurrentSourceLeaseMutation()
        } catch {
            Self.encode(
                .failure(for: request, error: Self.validationErrorDTO(error)),
                replyTo: replyBox
            )
            return
        }
        guard let permit = admissionController.acquire(
            connectionID: identity.connectionGeneration,
            workClass: .importDescriptor
        ) else {
            Self.encode(
                .failure(for: request, error: Self.busyError(admissionController)),
                replyTo: replyBox
            )
            return
        }
        launch(request: request, permit: permit, replyBox: replyBox) { [self] in
            let response = await self.importHandler(request, readOnlyFileHandle, self.identity)
            return response
        }
    }

    func cancelRequest(_ correlationID: NSUUID) {
        taskRegistry.cancel(correlationID as UUID)
    }

    func invalidate() {
        taskRegistry.cancelAll()
        let shouldSchedule = invalidationLock.withLock { () -> Bool in
            guard !invalidationDrainScheduled else { return false }
            invalidationDrainScheduled = true
            return true
        }
        if shouldSchedule {
            let registry = taskRegistry
            Task { _ = await registry.invalidateAndDrain(timeout: 2) }
        }
    }

    func prepareForListenerShutdown() {
        invalidationLock.withLock { invalidationDrainScheduled = true }
        taskRegistry.cancelAll()
    }

    func drainInvalidatedTasks(timeout: TimeInterval) async -> Bool {
        await taskRegistry.invalidateAndDrain(timeout: timeout)
    }

    private func launch(
        request: DaemonXPCRequest,
        permit: XPCWorkPermit,
        replyBox: XPCReplyBox,
        operation: @escaping @Sendable () async -> DaemonXPCResponse
    ) {
        let taskID = request.correlationID
        let registry = taskRegistry
        let reservation: XPCConnectionTaskRegistry.Reservation
        switch registry.reserve(id: taskID) {
        case .reserved(let accepted):
            reservation = accepted
        case .duplicate:
            permit.release()
            Self.encode(
                .failure(for: request, error: Self.duplicateCorrelationError()),
                replyTo: replyBox
            )
            return
        case .invalidated:
            permit.release()
            Self.encode(
                .failure(for: request, error: Self.cancellationError()),
                replyTo: replyBox
            )
            return
        }
        let startGate = XPCRequestStartGate()
        let task = Task {
            await startGate.wait()
            defer {
                permit.release()
                registry.complete(reservation)
            }
            guard !Task.isCancelled else {
                Self.encode(.failure(for: request, error: Self.cancellationError()), replyTo: replyBox)
                return
            }
            let response = await operation()
            // Once the handler has produced a terminal response, completion
            // wins. Replacing it with a late cancellation can report failure
            // after a durable mutation has already committed.
            Self.encode(response, replyTo: replyBox)
        }
        registry.register(task, for: reservation)
        startGate.open()
    }

    private static func busyError(_ controller: XPCWorkAdmissionController) -> PXECore.ServiceErrorDTO {
        let retry = controller.retryAfterMilliseconds
        return PXECore.ServiceErrorDTO(
            code: "busy",
            message: "IPXease is busy; retry after \(retry) ms.",
            recoverySuggestion: "Retry this operation after \(retry) milliseconds.",
            retryAfterMilliseconds: retry
        )
    }

    private static func cancellationError() -> PXECore.ServiceErrorDTO {
        PXECore.ServiceErrorDTO(
            code: "cancelled",
            message: "The XPC request was cancelled.",
            details: ["source": "clientOrConnection"]
        )
    }

    private static func duplicateCorrelationError() -> PXECore.ServiceErrorDTO {
        PXECore.ServiceErrorDTO(
            code: "duplicateCorrelationID",
            message: "The XPC correlation ID is already in use by an active request.",
            recoverySuggestion: "Retry the request with a new correlation ID."
        )
    }

    private static func validationErrorDTO(_ error: Error) -> PXECore.ServiceErrorDTO {
        if let contract = error as? DaemonXPCContractError {
            let code = switch contract {
            case .unsupportedVersion: "unsupportedVersion"
            case .invalidDeadline: "invalidDeadline"
            case .deadlineExceeded: "deadlineExceeded"
            case .correlationMismatch: "correlationMismatch"
            case .commandMismatch: "commandMismatch"
            case .kindMismatch: "kindMismatch"
            case .embeddedCommandMismatch: "embeddedCommandMismatch"
            case .sourceLeaseRequired: "sourceLeaseRequired"
            }
            return PXECore.ServiceErrorDTO(code: code, message: contract.localizedDescription)
        }
        return PXECore.ServiceErrorDTO(
            code: "invalidRequest",
            message: error.localizedDescription,
            details: ["errorType": String(reflecting: type(of: error))]
        )
    }

    private static func decodeRequest(_ data: Data) throws -> DaemonXPCRequest {
        guard data.count <= maximumEnvelopeBytes else {
            throw ServiceError.invalidConfiguration("The XPC request exceeds the size limit.")
        }
        let request = try JSONDecoder().decode(DaemonXPCRequest.self, from: data)
        try request.validate()
        return request
    }

    private static func encode(_ response: DaemonXPCResponse, replyTo replyBox: XPCReplyBox) {
        do {
            let encoded = try JSONEncoder().encode(response)
            guard encoded.count <= maximumEnvelopeBytes else {
                replyBox.call(nil, transportError(
                    code: "responseTooLarge",
                    message: "The XPC response exceeds the size limit."
                ))
                return
            }
            replyBox.call(encoded, nil)
        } catch {
            replyBox.call(nil, transportError(code: "encodingFailed", message: error.localizedDescription))
        }
    }

    private static func transportError(code: String, message: String) -> NSError {
        NSError(
            domain: "dev.pxestudio.xpc",
            code: 1,
            userInfo: [
                NSLocalizedDescriptionKey: message,
                "pxeErrorCode": code,
            ]
        )
    }
}

extension DaemonXPCRequestKind {
    var workClass: XPCWorkClass {
        switch self {
        case .stop: .shutdown
        case .revokeLocalTestClientBridge: .clientCleanup
        case .localTestClientBridgeCapabilities, .localTestClientBridgeStatus: .control
        case .prepareLocalTestClientBridge, .registerLocalTestClientBridge: .mutation
        case .snapshot, .listServiceEvents, .listLibrarySources, .listRecipePacks, .listDownloads,
             .listImageLocations, .listCatalogMetadata, .listQualificationAuthority,
             .heartbeat: .control
        case .diagnostics: .diagnostics
        case .importImage, .attachImageLocation, .reconcileLibrarySourceObservation,
             .prepareReferencedImage: .importDescriptor
        case .claimManagementOwner, .start, .preflightImageRemoval, .removeImage,
             .mutateCatalogMetadata, .bulkMutateImageMetadata,
             .detachImageLocation, .setPrimaryImageLocation,
             .upsertLibrarySource, .removeLibrarySource, .commitLibrarySourceScan,
             .pruneLibrarySourceDerivedCache,
             .installRecipePack, .activateRecipePack, .rollbackRecipePack, .removeRecipePack,
             .installUserTrustedDownloadSource, .removeUserTrustedDownloadSource,
             .createDownloadJob, .controlDownloadJob,
             .acceptQualificationEvidence, .revokeQualificationEvidence,
             .acceptQualificationCampaign, .revokeQualificationCampaign,
             .launchTestClient, .stopTestClient, .migrateDataRoot,
             .installMiniTFTPPayload, .clearMiniTFTPPayload,
             .prepareWindowsSMBSession, .completeWindowsSMBSession,
             .revokeWindowsSMBSession: .mutation
        case .testClientStatus: .control
        }
    }
}

private final class XPCRequestStartGate: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Never>?
    private var isOpen = false

    func wait() async {
        await withCheckedContinuation { continuation in
            let resumeImmediately = lock.withLock { () -> Bool in
                guard !isOpen else { return true }
                self.continuation = continuation
                return false
            }
            if resumeImmediately { continuation.resume() }
        }
    }

    func open() {
        let continuation = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            guard !isOpen else { return nil }
            isOpen = true
            defer { self.continuation = nil }
            return self.continuation
        }
        continuation?.resume()
    }
}

final class XPCConnectionTaskRegistry: @unchecked Sendable {
    struct Reservation: Sendable {
        fileprivate let correlationID: UUID
        fileprivate let token: UUID
    }

    enum ReservationResult: Sendable {
        case reserved(Reservation)
        case duplicate
        case invalidated
    }

    private struct Entry {
        let token: UUID
        var task: Task<Void, Never>?
        var cancellationRequested: Bool
    }

    private let lock = NSLock()
    private var entries: [UUID: Entry] = [:]
    private var cancelledBeforeReservation: Set<UUID> = []
    private var invalidated = false

    func reserve(id: UUID) -> ReservationResult {
        lock.withLock {
            guard !invalidated else { return .invalidated }
            guard entries[id] == nil else { return .duplicate }
            let reservation = Reservation(correlationID: id, token: UUID())
            entries[id] = Entry(
                token: reservation.token,
                task: nil,
                cancellationRequested: cancelledBeforeReservation.remove(id) != nil
            )
            return .reserved(reservation)
        }
    }

    func register(_ task: Task<Void, Never>, for reservation: Reservation) {
        let shouldCancel = lock.withLock { () -> Bool in
            guard var entry = entries[reservation.correlationID],
                  entry.token == reservation.token else { return true }
            entry.task = task
            entries[reservation.correlationID] = entry
            return invalidated || entry.cancellationRequested
        }
        if shouldCancel { task.cancel() }
    }

    func cancel(_ id: UUID) {
        let task = lock.withLock { () -> Task<Void, Never>? in
            if var entry = entries[id] {
                entry.cancellationRequested = true
                entries[id] = entry
                return entry.task
            }
            guard !invalidated else { return nil }
            cancelledBeforeReservation.insert(id)
            if cancelledBeforeReservation.count > 64 {
                cancelledBeforeReservation.removeAll(keepingCapacity: true)
            }
            return nil
        }
        task?.cancel()
    }

    func complete(_ reservation: Reservation) {
        lock.withLock {
            guard entries[reservation.correlationID]?.token == reservation.token else { return }
            entries.removeValue(forKey: reservation.correlationID)
        }
    }

    func cancelAll() {
        let running = lock.withLock { () -> [Task<Void, Never>] in
            invalidated = true
            cancelledBeforeReservation.removeAll(keepingCapacity: false)
            let running = entries.values.compactMap(\.task)
            entries = entries.mapValues { entry in
                var entry = entry
                entry.cancellationRequested = true
                return entry
            }
            return running
        }
        for task in running { task.cancel() }
    }

    @discardableResult
    func invalidateAndDrain(timeout: TimeInterval) async -> Bool {
        cancelAll()
        let started = ServiceLeaseManager.systemMonotonicNanoseconds()
        let boundedTimeout = max(0, min(timeout, 30))
        let timeoutNanoseconds = UInt64(boundedTimeout * 1_000_000_000)
        let (sum, overflow) = started.addingReportingOverflow(timeoutNanoseconds)
        let deadline = overflow ? UInt64.max : sum

        while activeTaskCount > 0,
              ServiceLeaseManager.systemMonotonicNanoseconds() < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        guard activeTaskCount == 0 else {
            abandonRemainingTasks()
            return false
        }
        return true
    }

    var activeTaskCount: Int {
        lock.withLock { entries.count }
    }

    private func abandonRemainingTasks() {
        let running = lock.withLock { () -> [Task<Void, Never>] in
            let running = entries.values.compactMap(\.task)
            entries.removeAll(keepingCapacity: false)
            return running
        }
        for task in running { task.cancel() }
    }
}

final class XPCReplyBox: @unchecked Sendable {
    private let lock = NSLock()
    private let reply: (Data?, NSError?) -> Void
    private var didReply = false

    init(_ reply: @escaping (Data?, NSError?) -> Void) {
        self.reply = reply
    }

    @discardableResult
    func call(_ data: Data?, _ error: NSError?) -> Bool {
        let shouldReply = lock.withLock { () -> Bool in
            guard !didReply else { return false }
            didReply = true
            return true
        }
        guard shouldReply else { return false }
        reply(data, error)
        return true
    }
}

public final class ServiceXPCClient: @unchecked Sendable {
    private enum ConnectionState {
        case fresh
        case resumed
        case invalidated
    }

    private static let clientLog = Logger(
        subsystem: "dev.pxestudio.xpc",
        category: "client"
    )

    /// True when the running app resolves against the local ad-hoc peer pair
    /// instead of a Developer ID team identity. The local development lane
    /// suppresses onboarding and permission gates. Detection is anchored on
    /// the local pairing manifest (signed distributions do not provision one)
    /// so it cannot be misled by signing metadata changes across OS releases.
    public static let usesLocalPairLane: Bool = {
        var hasLocalPair = false
        if let data = try? Data(contentsOf: XPCPeerIdentityContract.localPairURL),
           let pair = try? PropertyListDecoder().decode(XPCPeerPairManifest.self, from: data) {
            hasLocalPair = (try? pair.validate()) != nil
        }
        guard hasLocalPair else { return false }
        // A genuine Developer ID team on the running app wins over the pair
        // file; an empty or synthetic team value does not.
        if let team = try? XPCStaticCodeInspector.currentIdentity().teamIdentifier,
           !team.isEmpty,
           team.count == 10,
           team.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) }) {
            return false
        }
        return true
    }()

    public let machServiceName: String
    public let identityResolutionError: String?
    private let connection: NSXPCConnection
    private let lifecycleLock = NSLock()
    private var lifecycleState: ConnectionState = .fresh

    public convenience init(
        machServiceName: String = PXEDaemonXPCListener.defaultMachServiceName
    ) {
        let requirement: String
        let resolutionError: String?
        do {
            requirement = try XPCClientCodeSigningValidator.siblingHelperRequirement()
            resolutionError = nil
        } catch {
            resolutionError = "The privileged helper identity could not be established: \(error.localizedDescription)"
            requirement = XPCPeerIdentityContract.impossibleRequirement(
                peerIdentifier: XPCPeerIdentityContract.helperIdentifier
            )
        }
        self.init(
            machServiceName: machServiceName,
            codeSigningRequirement: requirement,
            identityResolutionError: resolutionError
        )
    }

    init(
        machServiceName: String,
        codeSigningRequirement: String,
        identityResolutionError: String?
    ) {
        self.machServiceName = machServiceName
        self.identityResolutionError = identityResolutionError
        connection = NSXPCConnection(machServiceName: machServiceName, options: .privileged)
        connection.setCodeSigningRequirement(codeSigningRequirement)
        connection.remoteObjectInterface = NSXPCInterface(with: PXEDaemonXPCProtocol.self)
    }

    public func resume() {
        // A failed identity resolution must never even resume the NSXPC
        // connection. The impossible requirement remains a defense-in-depth
        // guard for callers that race construction, but it is not a launch
        // path for an unpaired helper.
        guard identityResolutionError == nil else { return }
        lifecycleLock.withLock {
            guard lifecycleState == .fresh else { return }
            // NSXPCConnection traps if resume() is called more than once. Keep
            // the state transition and the Foundation call under one lock so
            // concurrent async callers cannot resume the same connection twice,
            // or invalidate it between the transition and the call.
            lifecycleState = .resumed
            connection.resume()
        }
    }

    public func invalidate() {
        lifecycleLock.withLock {
            guard lifecycleState != .invalidated else { return }
            lifecycleState = .invalidated
            connection.invalidate()
        }
    }

    public func negotiateVersion(_ version: Int = BackendCapabilities.protocolVersion) async throws -> Int {
        if let identityResolutionError {
            throw ServiceError.invalidConfiguration(identityResolutionError)
        }
        let negotiated: Int = try await withCheckedThrowingContinuation { continuation in
            let gate = XPCContinuationGate(continuation)
            guard let proxy = connection.remoteObjectProxyWithErrorHandler({ error in
                gate.resume(throwing: error)
            }) as? PXEDaemonXPCProtocol else {
                gate.resume(throwing: ServiceError.invalidConfiguration("The privileged helper is unavailable."))
                return
            }
            proxy.negotiateVersion(version) { negotiated, error in
                if let error { gate.resume(throwing: error) }
                else { gate.resume(returning: negotiated) }
            }
        }
        guard negotiated == BackendCapabilities.protocolVersion else {
            throw DaemonXPCContractError.unsupportedVersion(negotiated)
        }
        return negotiated
    }

    public func send(_ request: DaemonXPCRequest) async throws -> DaemonXPCResponse {
        let startedAt = Date()
        let kind = String(describing: request.kind)
        do {
            try request.validate()
            let encoded = try JSONEncoder().encode(request)
            let responseData = try await performWithCancellation(request: request) { proxy, reply in
                proxy.sendRequest(encoded, withReply: reply)
            }
            let response = try JSONDecoder().decode(DaemonXPCResponse.self, from: responseData)
            _ = try response.successPayload(for: request)
            Self.clientLog.info(
                "send \(kind, privacy: .public) ok in \(Date().timeIntervalSince(startedAt), privacy: .public)s"
            )
            return response
        } catch {
            Self.clientLog.error(
                "send \(kind, privacy: .public) failed in \(Date().timeIntervalSince(startedAt), privacy: .public)s: \(String(describing: error), privacy: .public)"
            )
            throw error
        }
    }

    public func send(
        payload: DaemonXPCRequestPayload,
        commandID: UUID = UUID(),
        correlationID: UUID = UUID(),
        issuedAt: Date = Date(),
        deadline: Date? = nil
    ) async throws -> DaemonXPCResponsePayload {
        let request = DaemonXPCRequest(
            commandID: commandID,
            correlationID: correlationID,
            issuedAt: issuedAt,
            deadline: deadline,
            payload: payload
        )
        return try await send(request).successPayload(for: request)
    }

    public func importImage(
        readOnlyFileHandle: FileHandle,
        payload: DaemonImportPayload,
        commandID: UUID = UUID(),
        correlationID: UUID = UUID(),
        issuedAt: Date = Date(),
        deadline: Date? = nil
    ) async throws -> DaemonXPCResponsePayload {
        let request = DaemonXPCRequest(
            commandID: commandID,
            correlationID: correlationID,
            issuedAt: issuedAt,
            deadline: deadline,
            payload: .importImage(payload)
        )
        return try await sendReadOnlyFileRequest(request) { proxy, encoded, reply in
            proxy.importImage(
                encoded,
                readOnlyFileHandle: readOnlyFileHandle,
                withReply: reply
            )
        }
    }

    public func attachImageLocation(
        readOnlyFileHandle: FileHandle,
        request attachment: PXECore.ImageLocationAttachmentRequest,
        commandID: UUID = UUID(),
        correlationID: UUID = UUID(),
        issuedAt: Date = Date(),
        deadline: Date? = nil
    ) async throws -> DaemonXPCResponsePayload {
        let request = DaemonXPCRequest(
            commandID: commandID,
            correlationID: correlationID,
            issuedAt: issuedAt,
            deadline: deadline,
            payload: .attachImageLocation(attachment)
        )
        return try await sendReadOnlyFileRequest(request) { proxy, encoded, reply in
            proxy.attachImageLocation(
                encoded,
                readOnlyFileHandle: readOnlyFileHandle,
                withReply: reply
            )
        }
    }

    public func reconcileLibrarySourceObservation(
        readOnlyFileHandle: FileHandle,
        request reconciliation: PXECore.LibrarySourceObservationReconciliationRequest,
        commandID: UUID = UUID(),
        correlationID: UUID = UUID(),
        issuedAt: Date = Date(),
        deadline: Date? = nil
    ) async throws -> DaemonXPCResponsePayload {
        let request = DaemonXPCRequest(
            commandID: commandID,
            correlationID: correlationID,
            issuedAt: issuedAt,
            deadline: deadline,
            payload: .reconcileLibrarySourceObservation(reconciliation)
        )
        return try await sendReadOnlyFileRequest(request) { proxy, encoded, reply in
            proxy.reconcileLibrarySourceObservation(
                encoded,
                readOnlyFileHandle: readOnlyFileHandle,
                withReply: reply
            )
        }
    }

    public func prepareReferencedImage(
        readOnlyFileHandle: FileHandle,
        request preparation: PXECore.ReferencedImagePreparationRequest,
        commandID: UUID = UUID(),
        correlationID: UUID = UUID(),
        issuedAt: Date = Date(),
        deadline: Date? = nil
    ) async throws -> DaemonXPCResponsePayload {
        let request = DaemonXPCRequest(
            commandID: commandID,
            correlationID: correlationID,
            issuedAt: issuedAt,
            deadline: deadline,
            payload: .prepareReferencedImage(preparation)
        )
        return try await sendReadOnlyFileRequest(request) { proxy, encoded, reply in
            proxy.prepareReferencedImage(
                encoded,
                readOnlyFileHandle: readOnlyFileHandle,
                withReply: reply
            )
        }
    }

    private func sendReadOnlyFileRequest(
        _ request: DaemonXPCRequest,
        invoke: @escaping @Sendable (
            PXEDaemonXPCProtocol,
            Data,
            @escaping (Data?, NSError?) -> Void
        ) -> Void
    ) async throws -> DaemonXPCResponsePayload {
        try request.validateCurrentSourceLeaseMutation()
        let encoded = try JSONEncoder().encode(request)
        let responseData = try await performWithCancellation(request: request) { proxy, reply in
            invoke(proxy, encoded, reply)
        }
        let response = try JSONDecoder().decode(DaemonXPCResponse.self, from: responseData)
        return try response.successPayload(for: request)
    }

    private func performWithCancellation(
        request: DaemonXPCRequest,
        invoke: @escaping @Sendable (
            PXEDaemonXPCProtocol,
            @escaping (Data?, NSError?) -> Void
        ) -> Void
    ) async throws -> Data {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                let gate = XPCContinuationGate(continuation)
                guard let proxy = connection.remoteObjectProxyWithErrorHandler({ error in
                    gate.resume(throwing: error)
                }) as? PXEDaemonXPCProtocol else {
                    gate.resume(throwing: ServiceError.invalidConfiguration("The privileged helper is unavailable."))
                    return
                }
                let remaining = max(request.deadline.timeIntervalSinceNow, 0)
                let timeoutNanoseconds = UInt64(remaining * 1_000_000_000)
                let timeoutTask = Task { [weak self] in
                    do {
                        try await Task.sleep(nanoseconds: timeoutNanoseconds)
                    } catch {
                        return
                    }
                    if gate.resume(throwing: DaemonXPCContractError.deadlineExceeded) {
                        self?.cancel(correlationID: request.correlationID)
                    }
                }
                gate.installTimer(timeoutTask)
                invoke(proxy) { data, error in
                    if let error { gate.resume(throwing: error) }
                    else if let data { gate.resume(returning: data) }
                    else { gate.resume(throwing: ServiceError.invalidConfiguration("The helper returned no response.")) }
                }
            }
        } onCancel: { [weak self] in
            self?.cancel(correlationID: request.correlationID)
        }
    }

    private func cancel(correlationID: UUID) {
        guard let proxy = connection.remoteObjectProxyWithErrorHandler({ _ in }) as? PXEDaemonXPCProtocol else {
            return
        }
        proxy.cancelRequest(correlationID as NSUUID)
    }
}

private final class XPCContinuationGate<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Error>?
    private var timer: Task<Void, Never>?

    init(_ continuation: CheckedContinuation<Value, Error>) {
        self.continuation = continuation
    }

    func installTimer(_ timer: Task<Void, Never>) {
        let shouldCancel = lock.withLock { () -> Bool in
            guard continuation != nil else { return true }
            self.timer = timer
            return false
        }
        if shouldCancel { timer.cancel() }
    }

    @discardableResult
    func resume(returning value: Value) -> Bool {
        guard let continuation = take() else { return false }
        continuation.resume(returning: value)
        return true
    }

    @discardableResult
    func resume(throwing error: Error) -> Bool {
        guard let continuation = take() else { return false }
        continuation.resume(throwing: error)
        return true
    }

    private func take() -> CheckedContinuation<Value, Error>? {
        lock.withLock {
            defer { continuation = nil }
            timer?.cancel()
            timer = nil
            return continuation
        }
    }
}
