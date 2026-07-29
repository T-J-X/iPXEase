import Foundation
import Sparkle

struct StudioBuildNumber: Comparable, Equatable, Sendable {
    let components: [UInt64]

    init?(_ rawValue: String) {
        let fields = rawValue.split(separator: ".", omittingEmptySubsequences: false)
        var values = fields.compactMap { UInt64($0) }
        guard !fields.isEmpty,
              fields.allSatisfy({ !$0.isEmpty }),
              values.count == fields.count else {
            return nil
        }
        while values.count > 1, values.last == 0 {
            values.removeLast()
        }
        components = values
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count {
            let left = index < lhs.components.count ? lhs.components[index] : 0
            let right = index < rhs.components.count ? rhs.components[index] : 0
            if left != right { return left < right }
        }
        return false
    }
}

struct StudioUpdateConfiguration: Equatable, Sendable {
    private enum Validation: Equatable, Sendable {
        case configured(feedURL: URL, publicKey: Data, currentBuild: StudioBuildNumber, channel: String?)
        case invalid(String)
    }

    static let feedURLKey = "SUFeedURL"
    static let publicKeyKey = "SUPublicEDKey"

    private let validation: Validation

    init(bundle: Bundle = .main) {
        self.init(infoDictionary: bundle.infoDictionary ?? [:])
    }

    init(infoDictionary: [String: Any]) {
        let rawFeed = Self.nonemptyString(infoDictionary[Self.feedURLKey])
        let rawKey = Self.nonemptyString(infoDictionary[Self.publicKeyKey])
        let rawBuild = Self.nonemptyString(infoDictionary[kCFBundleVersionKey as String])
        let rawChannel = Self.nonemptyString(infoDictionary[StudioBuildInfo.releaseChannelKey])

        guard rawFeed != nil || rawKey != nil else {
            validation = .invalid("No signed update channel is configured for this build.")
            return
        }

        guard let rawFeed, let parsedFeed = Self.secureFeedURL(rawFeed) else {
            validation = .invalid(
                "The update feed must be an HTTPS URL without credentials, query parameters, or a fragment."
            )
            return
        }

        guard let rawKey,
              let decodedKey = Data(base64Encoded: rawKey),
              decodedKey.count == 32 else {
            validation = .invalid("The Sparkle Ed25519 public key is missing or malformed.")
            return
        }

        guard let rawBuild, let parsedBuild = StudioBuildNumber(rawBuild) else {
            validation = .invalid("The application build number is not a monotonic numeric version.")
            return
        }

        let normalizedChannel = Self.normalizedChannel(rawChannel)
        if let rawChannel,
           rawChannel.localizedCaseInsensitiveCompare("Stable") != .orderedSame,
           normalizedChannel == nil {
            validation = .invalid("The update channel contains unsupported characters.")
            return
        }

        validation = .configured(
            feedURL: parsedFeed,
            publicKey: decodedKey,
            currentBuild: parsedBuild,
            channel: normalizedChannel
        )
    }

    var isConfigured: Bool {
        guard case .configured = validation else { return false }
        return true
    }

    var issue: String? {
        guard case .invalid(let issue) = validation else { return nil }
        return issue
    }

    var feedURL: URL? {
        guard case .configured(let feedURL, _, _, _) = validation else { return nil }
        return feedURL
    }

    var channel: String? {
        guard case .configured(_, _, _, let channel) = validation else { return nil }
        return channel
    }

    var feedHost: String? { feedURL?.host(percentEncoded: false) }

    func permitsUpgrade(to candidate: String) -> Bool {
        guard case .configured(_, _, let currentBuild, _) = validation,
              let candidateBuild = StudioBuildNumber(candidate) else {
            return false
        }
        return currentBuild < candidateBuild
    }

    private static func secureFeedURL(_ value: String) -> URL? {
        guard let components = URLComponents(string: value),
              components.scheme?.lowercased() == "https",
              components.host?.isEmpty == false,
              components.user == nil,
              components.password == nil,
              components.query == nil,
              components.fragment == nil,
              let url = components.url else {
            return nil
        }
        return url
    }

    private static func normalizedChannel(_ value: String?) -> String? {
        guard let value else { return nil }
        if value.localizedCaseInsensitiveCompare("Stable") == .orderedSame { return nil }
        let channel = value.lowercased()
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-_.")
        guard !channel.isEmpty,
              channel.unicodeScalars.allSatisfy(allowed.contains) else {
            return nil
        }
        return channel
    }

    private static func nonemptyString(_ value: Any?) -> String? {
        guard let value = value as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

enum StudioUpdateState: Equatable, Sendable {
    case unconfigured(String)
    case ready
    case checking
    case updateFound(String)
    case installing(String)
    case installationDeferred(version: String, reason: String)
    case noEligibleUpdate(String)
    case failed(String)

    var title: String {
        switch self {
        case .unconfigured:
            "Not configured"
        case .ready:
            "Ready"
        case .checking:
            "Checking…"
        case .updateFound(let version):
            "Version \(version) available"
        case .installing(let version):
            "Installing version \(version)…"
        case .installationDeferred(let version, _):
            "Version \(version) installation paused"
        case .noEligibleUpdate:
            "No eligible update"
        case .failed:
            "Check failed"
        }
    }

    var detail: String? {
        switch self {
        case .unconfigured(let detail), .noEligibleUpdate(let detail), .failed(let detail):
            detail
        case .installationDeferred(_, let reason):
            reason
        case .ready, .checking, .updateFound, .installing:
            nil
        }
    }

    var holdsLifecycleMaintenance: Bool {
        switch self {
        case .checking, .updateFound, .installing, .installationDeferred:
            true
        case .unconfigured, .ready, .noEligibleUpdate, .failed:
            false
        }
    }

    var allowsManualCheck: Bool {
        switch self {
        case .ready, .noEligibleUpdate, .failed:
            true
        case .unconfigured, .checking, .updateFound, .installing, .installationDeferred:
            false
        }
    }
}

@MainActor
protocol StudioUpdating: AnyObject {
    var configuration: StudioUpdateConfiguration { get }
    var state: StudioUpdateState { get }
    var canCheckForUpdates: Bool { get }
    var canRetryDeferredInstallation: Bool { get }
    var stateDidChange: ((StudioUpdateState) -> Void)? { get set }
    var admissionProvider: (() -> Bool)? { get set }
    var installationPreparation: (() async throws -> Void)? { get set }

    func checkForUpdates()
    func retryDeferredInstallation()
}

@MainActor
final class StudioUpdateController: NSObject, StudioUpdating, SPUUpdaterDelegate {
    let configuration: StudioUpdateConfiguration
    var stateDidChange: ((StudioUpdateState) -> Void)?
    var admissionProvider: (() -> Bool)?
    var installationPreparation: (() async throws -> Void)?

    private(set) var state: StudioUpdateState {
        didSet { stateDidChange?(state) }
    }
    private var controller: SPUStandardUpdaterController?
    private var pendingInstallation: (version: String, handler: () -> Void)?
    private var installationPreparationTask: Task<Void, Never>?

    init(configuration: StudioUpdateConfiguration = StudioUpdateConfiguration()) {
        self.configuration = configuration
        state = configuration.issue.map(StudioUpdateState.unconfigured) ?? .ready
        super.init()
    }

    var canCheckForUpdates: Bool {
        configuration.isConfigured
            && state.allowsManualCheck
            && (controller?.updater.canCheckForUpdates ?? true)
    }

    var canRetryDeferredInstallation: Bool {
        pendingInstallation != nil && installationPreparationTask == nil
    }

    func checkForUpdates() {
        guard canCheckForUpdates else { return }
        if controller == nil {
            controller = SPUStandardUpdaterController(
                startingUpdater: true,
                updaterDelegate: self,
                userDriverDelegate: nil
            )
        }
        state = .checking
        controller?.checkForUpdates(nil)
    }

    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        guard admissionProvider?() == true else {
            throw admissionError(
                "Stop PXE services and wait for all active work before checking for or installing an update."
            )
        }
    }

    func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        Set(configuration.channel.map { [$0] } ?? [])
    }

    func updater(_ updater: SPUUpdater, shouldProceedWithUpdate updateItem: SUAppcastItem, updateCheck: SPUUpdateCheck) throws {
        guard configuration.permitsUpgrade(to: updateItem.versionString) else {
            throw admissionError("PXE Studio rejected an update whose build is not newer than the installed build.")
        }
        guard admissionProvider?() == true else {
            throw admissionError(
                "PXE services became active after the update check. Stop them before selecting the update again."
            )
        }
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        state = .updateFound(item.displayVersionString)
    }

    func updater(
        _ updater: SPUUpdater,
        userDidMake choice: SPUUserUpdateChoice,
        forUpdate updateItem: SUAppcastItem,
        state userState: SPUUserUpdateState
    ) {
        recordUserChoice(
            choice,
            version: updateItem.displayVersionString,
            installationAlreadyStarted: userState.stage == .installing
        )
    }

    func updater(
        _ updater: SPUUpdater,
        shouldPostponeRelaunchForUpdate item: SUAppcastItem,
        untilInvokingBlock installHandler: @escaping () -> Void
    ) -> Bool {
        postponeInstallationUntilPrepared(
            version: item.displayVersionString,
            installHandler: installHandler
        )
        return true
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: any Error) {
        recordNoEligibleUpdate(error.localizedDescription)
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: any Error) {
        recordUpdateAbort(error)
    }

    func retryDeferredInstallation() {
        beginPendingInstallationPreparation()
    }

    func postponeInstallationUntilPrepared(
        version: String,
        installHandler: @escaping () -> Void
    ) {
        pendingInstallation = (version, installHandler)
        beginPendingInstallationPreparation()
    }

    func recordUserChoice(
        _ choice: SPUUserUpdateChoice,
        version: String,
        installationAlreadyStarted: Bool
    ) {
        switch choice {
        case .install:
            state = .installing(version)
        case .dismiss:
            recordUserDismiss(
                version: version,
                installationAlreadyStarted: installationAlreadyStarted
            )
        case .skip:
            state = .ready
        @unknown default:
            state = .failed("Sparkle returned an unsupported update choice.")
        }
    }

    func recordUserDismiss(version: String, installationAlreadyStarted: Bool) {
        state = installationAlreadyStarted ? .installing(version) : .ready
    }

    func recordNoEligibleUpdate(_ detail: String) {
        state = .noEligibleUpdate(detail)
    }

    func recordUpdateAbort(_ error: any Error) {
        let nsError = error as NSError
        if nsError.domain == SUSparkleErrorDomain,
           nsError.code == SUError.noUpdateError.rawValue {
            recordNoUpdateAbort(error.localizedDescription)
            return
        }
        state = .failed(error.localizedDescription)
    }

    func recordNoUpdateAbort(_ detail: String) {
        if case .noEligibleUpdate = state { return }
        state = .noEligibleUpdate(detail)
    }

    private func beginPendingInstallationPreparation() {
        guard installationPreparationTask == nil,
              let pendingInstallation else { return }
        guard let installationPreparation else {
            state = .installationDeferred(
                version: pendingInstallation.version,
                reason: "PXE Studio could not confirm that privileged work stopped. Keep the app open and retry."
            )
            return
        }

        state = .installing(pendingInstallation.version)
        installationPreparationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await installationPreparation()
                guard let admittedInstallation = self.pendingInstallation else { return }
                self.pendingInstallation = nil
                self.installationPreparationTask = nil
                admittedInstallation.handler()
            } catch {
                self.installationPreparationTask = nil
                self.state = .installationDeferred(
                    version: pendingInstallation.version,
                    reason: "Installation is paused because PXE Studio could not confirm a safe Stop: \(error.localizedDescription)"
                )
            }
        }
    }

    private func admissionError(_ description: String) -> NSError {
        NSError(
            domain: "dev.pxestudio.update",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: description]
        )
    }
}
