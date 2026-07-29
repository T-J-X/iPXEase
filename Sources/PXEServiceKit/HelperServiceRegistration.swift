import Foundation
import ServiceManagement

public enum HelperRegistrationStatus: String, Sendable {
    case notRegistered
    case enabled
    case requiresApproval
    case notFound
}

@MainActor
public protocol HelperServiceManaging: AnyObject {
    var status: HelperRegistrationStatus { get }

    func register() throws
    func unregister() async throws
}

/// App-side ServiceManagement hook. Calling the initializer or reading status has no side effects.
@MainActor
public final class HelperServiceRegistration: HelperServiceManaging {
    public let plistName: String
    private let service: SMAppService

    public init(plistName: String = "dev.pxestudio.daemon.plist") {
        self.plistName = plistName
        self.service = SMAppService.daemon(plistName: plistName)
    }

    public var status: HelperRegistrationStatus {
        switch service.status {
        case .notRegistered: .notRegistered
        case .enabled: .enabled
        case .requiresApproval: .requiresApproval
        case .notFound: .notFound
        @unknown default: .notFound
        }
    }

    public func register() throws {
        try service.register()
    }

    public func unregister() async throws {
        try await service.unregister()
    }
}
