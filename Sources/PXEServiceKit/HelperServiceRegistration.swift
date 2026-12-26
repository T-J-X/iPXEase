import Dispatch
import Foundation
import ServiceManagement

public enum HelperRegistrationStatus: String, Sendable {
    case notRegistered
    case enabled
    case requiresApproval
    case notFound
}

public enum HelperServiceRegistrationError: LocalizedError, Sendable, Equatable {
    case didNotActivate

    public var errorDescription: String? {
        "macOS did not activate the IPXease LaunchDaemon. The current app build may require notarization or Login Items approval."
    }
}

@MainActor
public protocol HelperServiceManaging: AnyObject {
    var status: HelperRegistrationStatus { get }
    /// False when an administrator-approved local package owns the legacy
    /// LaunchDaemon lifecycle instead of SMAppService.
    var supportsAppManagedLifecycle: Bool { get }

    func register() throws
    func unregister() async throws
}

public extension HelperServiceManaging {
    var supportsAppManagedLifecycle: Bool { true }
}

/// App-side ServiceManagement hook. Calling the initializer or reading status has no side effects.
@MainActor
public final class HelperServiceRegistration: HelperServiceManaging {
    private static let expectedLabel = "dev.pxestudio.daemon"
    private static let expectedBundleProgram = "Contents/Library/LaunchServices/PXEStudioDaemon"
    // Exact installed layouts are retained across the product rename. This
    // projection does not authorize XPC: the current private pair still does.
    private static let expectedInstalledPrograms: Set<String> = [
        "/Applications/IPXease.app/Contents/Library/LaunchServices/PXEStudioDaemon",
        "/Applications/PXE Studio.app/Contents/Library/LaunchServices/PXEStudioDaemon",
    ]
    private static let legacyServiceURL = URL(
        fileURLWithPath: "/Library/LaunchDaemons/dev.pxestudio.daemon.plist"
    )
    private static let maximumPlistBytes = 64 * 1_024

    public let plistName: String
    public var supportsAppManagedLifecycle: Bool { !legacyServiceCandidateIsPresent }
    private let service: SMAppService
    private let embeddedServiceCandidateIsPresent: Bool
    private let legacyServiceCandidateIsPresent: Bool

    public init(plistName: String = "dev.pxestudio.daemon.plist") {
        self.plistName = plistName
        self.service = SMAppService.daemon(plistName: plistName)
        self.embeddedServiceCandidateIsPresent = Self.embeddedServiceCandidateIsPresent(
            bundleURL: Bundle.main.bundleURL,
            plistName: plistName
        )
        self.legacyServiceCandidateIsPresent = Self.legacyServiceCandidateIsPresent()
    }

    public var status: HelperRegistrationStatus {
        guard legacyServiceCandidateIsPresent else {
            return Self.projectedStatus(
                service.status,
                legacyStatus: nil,
                embeddedServiceCandidateIsPresent: embeddedServiceCandidateIsPresent
            )
        }
        // Installer-managed lane: the administrator-approved local package owns
        // the legacy LaunchDaemon lifecycle. statusForLegacyPlist does not
        // track launchctl-bootstrapped jobs, so readiness derives from launchd
        // directly; the XPC peer pairing still gates every request.
        return Self.legacyLaunchDaemonIsLoaded() ? .enabled : .notRegistered
    }

    static func legacyLaunchDaemonIsLoaded(
        label: String = expectedLabel,
        launchctlURL: URL = URL(fileURLWithPath: "/bin/launchctl"),
        timeout: DispatchTimeInterval = .seconds(2)
    ) -> Bool {
        let process = Process()
        process.executableURL = launchctlURL
        process.arguments = ["print", "system/\(label)"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let termination = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in
            termination.signal()
        }
        do {
            try process.run()
            // `Process.waitUntilExit()` services the caller's run loop. This
            // probe runs on the main actor, so that behavior can re-enter app
            // startup (and XCTest injection) before the status read returns.
            // A bounded semaphore wait observes the same process exit without
            // permitting nested main-run-loop work or an unbounded UI stall.
            guard termination.wait(timeout: .now() + timeout) == .success else {
                process.terminate()
                _ = termination.wait(timeout: .now() + .milliseconds(250))
                return false
            }
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    static func projectedStatus(
        _ status: SMAppService.Status,
        legacyStatus: SMAppService.Status? = nil,
        embeddedServiceCandidateIsPresent: Bool
    ) -> HelperRegistrationStatus {
        if let legacyStatus {
            switch legacyStatus {
            case .notRegistered: return .notRegistered
            case .enabled: return .enabled
            case .requiresApproval: return .requiresApproval
            case .notFound: break
            @unknown default: break
            }
        }
        switch status {
        case .notRegistered: return .notRegistered
        case .enabled: return .enabled
        case .requiresApproval: return .requiresApproval
        case .notFound:
            return embeddedServiceCandidateIsPresent ? .notRegistered : .notFound
        @unknown default: return .notFound
        }
    }

    static func registrationDidActivate(_ status: SMAppService.Status) -> Bool {
        switch status {
        case .enabled, .requiresApproval: return true
        case .notRegistered, .notFound: return false
        @unknown default: return false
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

    static func legacyServiceCandidateIsPresent(
        plistURL: URL = legacyServiceURL,
        fileManager: FileManager = .default
    ) -> Bool {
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
              let arguments = plist["ProgramArguments"] as? [String],
              let program = arguments.first,
              expectedInstalledPrograms.contains(program),
              arguments.count <= 2,
              arguments.count == 1 || arguments[1] == "--runner-only",
              let machServices = plist["MachServices"] as? [String: Any],
              machServices[expectedLabel] as? Bool == true,
              fileManager.isReadableFile(atPath: plistURL.path) else {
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
        guard Self.registrationDidActivate(service.status) else {
            throw HelperServiceRegistrationError.didNotActivate
        }
    }

    public func unregister() async throws {
        try await service.unregister()
    }
}
