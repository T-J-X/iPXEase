import Foundation
import Sparkle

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
    func cancelPendingInstallation()
}

@MainActor
final class StudioUpdateController: NSObject, StudioUpdating, SPUUpdaterDelegate {
    let configuration: StudioUpdateConfiguration
    var stateDidChange: ((StudioUpdateState) -> Void)?
    var admissionProvider: (() -> Bool)?
    var installationPreparation: (() async throws -> Void)?

    private(set) var state: StudioUpdateState {
        didSet {
            if !state.holdsLifecycleMaintenance { cancelPendingInstallation() }
            stateDidChange?(state)
        }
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
            throw admissionError("IPXease rejected an update whose build is not newer than the installed build.")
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

    func cancelPendingInstallation() {
        installationPreparationTask?.cancel()
        installationPreparationTask = nil
        pendingInstallation = nil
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
              let version = pendingInstallation?.version else { return }
        guard let installationPreparation else {
            state = .installationDeferred(
                version: version,
                reason: "IPXease could not confirm that privileged work stopped. Keep the app open and retry."
            )
            return
        }

        state = .installing(version)
        installationPreparationTask = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled else { return }
            do {
                try await installationPreparation()
                // A Stop can finish after an abort or quit, even when cancelled.
                guard !Task.isCancelled, let admittedInstallation = self.pendingInstallation else { return }
                self.pendingInstallation = nil
                self.installationPreparationTask = nil
                admittedInstallation.handler()
            } catch {
                guard !Task.isCancelled else { return }
                self.installationPreparationTask = nil
                self.state = .installationDeferred(
                    version: version,
                    reason: "Installation is paused because IPXease could not confirm a safe Stop: \(error.localizedDescription)"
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
