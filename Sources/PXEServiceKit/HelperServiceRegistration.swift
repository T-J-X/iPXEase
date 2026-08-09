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
    private static let expectedLabel = "dev.pxestudio.daemon"
    private static let expectedBundleProgram = "Contents/Library/LaunchServices/PXEStudioDaemon"
    private static let maximumPlistBytes = 64 * 1_024

    public let plistName: String
    private let service: SMAppService
    private let embeddedServiceCandidateIsPresent: Bool

    public init(plistName: String = "dev.pxestudio.daemon.plist") {
        self.plistName = plistName
        self.service = SMAppService.daemon(plistName: plistName)
        self.embeddedServiceCandidateIsPresent = Self.embeddedServiceCandidateIsPresent(
            bundleURL: Bundle.main.bundleURL,
            plistName: plistName
        )
    }

    public var status: HelperRegistrationStatus {
        Self.projectedStatus(
            service.status,
            embeddedServiceCandidateIsPresent: embeddedServiceCandidateIsPresent
        )
    }

    static func projectedStatus(
        _ status: SMAppService.Status,
        embeddedServiceCandidateIsPresent: Bool
    ) -> HelperRegistrationStatus {
        switch status {
        case .notRegistered: .notRegistered
        case .enabled: .enabled
        case .requiresApproval: .requiresApproval
        case .notFound:
            embeddedServiceCandidateIsPresent ? .notRegistered : .notFound
        @unknown default: .notFound
        }
    }

    static func embeddedServiceCandidateIsPresent(
        bundleURL: URL,
        plistName: String,
        fileManager: FileManager = .default
    ) -> Bool {
        guard plistName == "\(expectedLabel).plist" else { return false }

        let resolvedBundleURL = bundleURL.resolvingSymlinksInPath().standardizedFileURL
        let plistURL = bundleURL
            .appendingPathComponent("Contents/Library/LaunchDaemons", isDirectory: true)
            .appendingPathComponent(plistName, isDirectory: false)

        guard isRegularNonSymbolicFile(plistURL),
              let plistData = try? Data(contentsOf: plistURL, options: .mappedIfSafe),
              !plistData.isEmpty,
              plistData.count <= maximumPlistBytes,
              let plist = try? PropertyListSerialization.propertyList(
                from: plistData,
                options: [],
                format: nil
              ) as? [String: Any],
              plist["Label"] as? String == expectedLabel,
              plist["BundleProgram"] as? String == expectedBundleProgram,
              let machServices = plist["MachServices"] as? [String: Any],
              machServices[expectedLabel] as? Bool == true else {
            return false
        }

        let executableURL = bundleURL
            .appendingPathComponent(expectedBundleProgram, isDirectory: false)
        let resolvedExecutableURL = executableURL.resolvingSymlinksInPath().standardizedFileURL
        guard resolvedExecutableURL.path.hasPrefix(resolvedBundleURL.path + "/"),
              isRegularNonSymbolicFile(executableURL),
              fileManager.isExecutableFile(atPath: executableURL.path) else {
            return false
        }
        return true
    }

    private static func isRegularNonSymbolicFile(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [
            .isRegularFileKey,
            .isSymbolicLinkKey,
        ]) else {
            return false
        }
        return values.isRegularFile == true && values.isSymbolicLink != true
    }

    public func register() throws {
        try service.register()
    }

    public func unregister() async throws {
        try await service.unregister()
    }
}
