import Foundation

public enum ServiceError: Error, LocalizedError, Sendable, Equatable {
    case invalidConfiguration(String)
    case unsafePath(String)
    case commandFailed(executable: String, status: Int32, message: String)
    case commandTimedOut(executable: String)
    case serviceAlreadyRunning
    case serviceNotRunning
    case leaseRejected
    case managementOwnerMismatch
    case busy(retryAfterMilliseconds: Int)
    case importFailed(String)
    case catalogCorrupt(String)

    public var errorDescription: String? {
        switch self {
        case .invalidConfiguration(let message): message
        case .unsafePath(let message): message
        case .commandFailed(let executable, let status, let message):
            "\(executable) exited with status \(status): \(message)"
        case .commandTimedOut(let executable): "\(executable) timed out"
        case .serviceAlreadyRunning: "The PXE service is already running."
        case .serviceNotRunning: "The PXE service is not running."
        case .leaseRejected: "The service lease is missing, expired, or does not match."
        case .managementOwnerMismatch:
            "The authenticated local account is not authorized for this operation."
        case .busy(let retryAfterMilliseconds):
            "IPXease is busy; retry after \(max(retryAfterMilliseconds, 1)) ms."
        case .importFailed(let message): message
        case .catalogCorrupt(let message): "The image catalog is corrupt: \(message)"
        }
    }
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
