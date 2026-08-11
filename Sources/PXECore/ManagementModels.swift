import Foundation

public enum PrivilegedOperationKind: String, Codable, CaseIterable, Hashable, Sendable {
    case establishManagementOwner
    case transferManagementOwner
    case resetManagementOwner
    case startServer
    case stopServer
    case emergencyStop
    case importImage
    case removeImage
    case changeLibraryConfiguration
    case installRecipePack
    case updateRecipePack
    case manageDownloads
    case manageQualificationEvidence
    case createTemporaryWindowsShare
    case deleteTemporaryWindowsShare
}

public struct ManagementOwner: Codable, Hashable, Sendable {
    public var userIdentifier: UInt32
    /// Stable directory identity for the local account. The numeric UID is
    /// retained for display/audit only and is never sufficient authorization.
    public var accountIdentifier: UUID?
    public var establishedAt: Date
    public var establishedByProcessIdentifier: Int32
    public var authorizationKind: String

    public init(
        userIdentifier: UInt32,
        accountIdentifier: UUID? = nil,
        establishedAt: Date = Date(),
        establishedByProcessIdentifier: Int32,
        authorizationKind: String
    ) {
        self.userIdentifier = userIdentifier
        self.accountIdentifier = accountIdentifier
        self.establishedAt = establishedAt
        self.establishedByProcessIdentifier = establishedByProcessIdentifier
        self.authorizationKind = authorizationKind
    }
}

public enum PrivilegedOperationDecision: String, Codable, CaseIterable, Hashable, Sendable {
    case allowed
    case denied
}

public struct PrivilegedOperationAudit: Codable, Hashable, Sendable, Identifiable {
    public var id: Int64
    public var operationID: UUID
    public var operation: PrivilegedOperationKind
    public var callerUserIdentifier: UInt32
    public var callerProcessIdentifier: Int32
    public var target: String
    public var decision: PrivilegedOperationDecision
    public var detail: String
    public var occurredAt: Date

    public init(
        id: Int64 = 0,
        operationID: UUID,
        operation: PrivilegedOperationKind,
        callerUserIdentifier: UInt32,
        callerProcessIdentifier: Int32,
        target: String,
        decision: PrivilegedOperationDecision,
        detail: String,
        occurredAt: Date = Date()
    ) {
        self.id = id
        self.operationID = operationID
        self.operation = operation
        self.callerUserIdentifier = callerUserIdentifier
        self.callerProcessIdentifier = callerProcessIdentifier
        self.target = target
        self.decision = decision
        self.detail = detail
        self.occurredAt = occurredAt
    }
}

/// A management-owner claim either carries an opaque Authorization Services
/// external form obtained by a non-sandboxed caller, or asks the authenticated
/// privileged daemon to perform the interactive authorization. The daemon
/// always derives the owner UID from the authenticated XPC connection; it never
/// accepts a claimed UID.
public struct ManagementOwnerClaim: Codable, Hashable, Sendable {
    public var authorizationExternalForm: Data
    public var requestsInteractiveAuthorization: Bool

    public init(
        authorizationExternalForm: Data,
        requestsInteractiveAuthorization: Bool = false
    ) {
        self.authorizationExternalForm = authorizationExternalForm
        self.requestsInteractiveAuthorization = requestsInteractiveAuthorization
    }
}
