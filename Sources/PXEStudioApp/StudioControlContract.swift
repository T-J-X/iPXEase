import PXECore
import SwiftUI

/// One source of truth for whether a visible command can run and why it
/// cannot. Views, command menus, accessibility, and tests consume the same
/// value so a disabled control never becomes an unexplained dead end.
struct StudioControlAvailability: Equatable, Sendable {
    let isEnabled: Bool
    let enabledHelp: String
    let disabledReason: String?

    init(
        isEnabled: Bool,
        enabledHelp: String,
        disabledReason: String? = nil
    ) {
        self.isEnabled = isEnabled
        self.enabledHelp = enabledHelp
        self.disabledReason = isEnabled ? nil : disabledReason
    }

    static func enabled(_ help: String) -> Self {
        Self(isEnabled: true, enabledHelp: help)
    }

    static func disabled(_ reason: String) -> Self {
        Self(isEnabled: false, enabledHelp: reason, disabledReason: reason)
    }

    var help: String {
        disabledReason ?? enabledHelp
    }
}

/// A dismissal can arrive before or after the button callback. Hide the
/// payload immediately but keep its ID until Confirm, Cancel or a new review.
struct StudioDialogReview<Value: Sendable>: Sendable {
    struct Presentation: Sendable {
        let value: Value
        fileprivate let id = UUID()

        func finish(_ pending: Binding<StudioDialogReview?>, action: (Value) -> Void = { _ in }) {
            guard pending.wrappedValue?.id == id else { return }
            pending.wrappedValue = nil
            action(value)
        }
    }

    private let id: UUID
    private(set) var presentation: Presentation?

    init(_ value: Value) {
        let review = Presentation(value: value)
        id = review.id
        presentation = review
    }

    static func isPresented(_ pending: Binding<Self?>) -> Binding<Bool> {
        let owner = pending.wrappedValue?.id
        return Binding(
            get: { owner != nil && pending.wrappedValue?.presentation?.id == owner },
            set: { visible in
                guard !visible, let owner, pending.wrappedValue?.presentation?.id == owner else { return }
                pending.wrappedValue?.presentation = nil
            }
        )
    }
}

enum StudioControlID {
    enum Sidebar {
        static let navigation = "sidebar.navigation"
    }

    enum Toolbar {
        static let inspector = "toolbar.inspector"
        static let operations = "toolbar.operations"
        static let server = "toolbar.server"
    }

    enum Shell {
        static let workspace = "workspace.root"
        static let openDiagnostics = "shell.status.openDiagnostics"
        static let runPreflight = "shell.status.runPreflight"
        static let retryDiagnostics = "shell.status.retryDiagnostics"
        static let alertOK = "shell.alert.ok"
        static let settings = "sidebar.settings"
    }

    enum ServerInspector {
        static let refreshStatus = "inspector.server.refreshStatus"
        static let openDiagnostics = "inspector.server.openDiagnostics"
        static let openSettings = "inspector.server.openSettings"
    }

    enum Overview {
        static let blockerDiagnostics = "overview.blocker.diagnostics"
        static let readinessNetwork = "overview.readiness.network"
        static let publicationProfiles = "overview.publication.profiles"
        static let deploymentsOpen = "overview.deployments.open"
        static let operationsOpen = "overview.operations.open"
        static let activityOpen = "overview.activity.open"
        static let testBootConfigure = "overview.testBoot.configure"
        static let testBootStop = "overview.testBoot.stop"
        static let testBootFirmware = "overview.testBoot.firmware"
        static let testBootDisk = "overview.testBoot.disk"
        static let testBootCancel = "overview.testBoot.cancel"
        static let testBootLaunch = "overview.testBoot.launch"
    }

    enum PhysicalPC {
        static let sheet = "profiles.physicalPC.sheet"
        static let start = "profiles.physicalPC.start"
        static let cancel = "profiles.physicalPC.cancel"
    }

    enum Menu {
        static let importImage = "menu.import.open"
        static let checkForUpdates = "menu.updates.check"
        static let server = "menu.server.toggle"
        static let runDiagnostics = "menu.diagnostics.run"
        static let operations = "menu.operations.show"
        static let inspector = "menu.inspector.toggle"

        static func navigate(_ destination: StudioDestination) -> String {
            "menu.navigate.\(destination.id)"
        }
    }

    enum Settings {
        static let appearance = "settings.appearance.preference"
        static let gemmaAssistance = "settings.aiFeatures.gemmaAssistance"
        static let gemmaStatus = "settings.aiFeatures.modelStatus"
        static let gemmaStatusDetail = "settings.aiFeatures.modelStatusDetail"
        static let alertOK = "settings.alert.ok"
        static let accountConnection = "settings.account.connection"
        static let accountService = "settings.account.service"
        static let accountEntitlement = "settings.account.entitlement"
        static let accountPlan = "settings.account.plan"
        static let accountLicenceKey = "settings.account.licenceKey"
        static let accountSignInGoogle = "settings.account.signIn.google"
        static let accountSignInApple = "settings.account.signIn.apple"
        static let accountSignInEmail = "settings.account.signIn.email"
        static let accountRecognizePurchase = "settings.account.purchase.recognize"
        static let accountRefresh = "settings.account.entitlement.refresh"
        static let accountActivate = "settings.account.licence.activate"
        static let accountViewPlans = "settings.account.plans.view"
        static let accountChangePlan = "settings.account.plan.change"
        static let accountManageSubscription = "settings.account.subscription.manage"
        static let accountCancelSubscription = "settings.account.subscription.cancel"
        static let menuBarItem = "settings.menuBarItem"
        static let storageStatus = "settings.storage.status"
        static let storageLoading = "settings.storage.loading"
        static let storageUnavailable = "settings.storage.unavailable"
        static let storageFailure = "settings.storage.failure"
        static let storageRefresh = "settings.storage.refresh"
        static let storageVolume = "settings.storage.volume"
        static let storageMount = "settings.storage.mount"
        static let storageAvailable = "settings.storage.available"
        static let storageReserve = "settings.storage.reserve"
        static let storageHeadroom = "settings.storage.headroom"
        static let storageStale = "settings.storage.stale"
        static let storageUsage = "settings.storage.usage"
        static let storageCommitted = "settings.storage.committed"
        static let storagePending = "settings.storage.pending"
        static let storageEligibleCache = "settings.storage.eligibleCache"
        static let storageMeasuredAt = "settings.storage.measuredAt"
        static let storageRecovery = "settings.storage.recovery"
        static let driverRefresh = "settings.drivers.refresh"
        static let openDrivers = "settings.drivers.openWorkspace"
        static let networkInterface = "settings.network.interface"
        static let networkAddress = "settings.network.address"
        static let networkHTTPPort = "settings.network.httpPort"
        static let recipeInstall = "settings.recipes.install"
        static let recipeRefresh = "settings.recipes.refresh"
        static let recipeRollback = "settings.recipes.rollback"
        static let recipeRollbackConfirm = "settings.recipes.rollback.confirm"
        static let recipeRollbackCancel = "settings.recipes.rollback.cancel"
        static let recipeRemovalConfirm = "settings.recipes.remove.confirm"
        static let recipeRemovalCancel = "settings.recipes.remove.cancel"
        static let helperRepair = "settings.helper.repair"
        static let helperRemove = "settings.helper.remove"
        static let helperRemovalConfirm = "settings.helperRemoval.confirm"
        static let helperRemovalCancel = "settings.helperRemoval.cancel"
        static let updateCheck = "settings.updates.check"
        static let updateRetry = "settings.updates.retry"
        static let copySupportSummary = "settings.support.copySummary"
        static let copyDiagnostics = "settings.diagnostics.copy"
        static let reportCopyStatus = "settings.support.copyStatus"
        static let onboarding = "settings.onboarding.show"
        static let advancedMode = "settings.advancedMode"
        static let openDownloads = "settings.openDownloads"
        static let downloadStatus = "settings.downloads.status"
        static let retryDownloads = "settings.downloads.retry"
        static let aboutGitHub = "settings.about.github"

        static func section(_ id: String) -> String {
            "settings.section.\(id)"
        }

        static func recipe(_ operation: String, id: String) -> String {
            "settings.recipes.\(operation).\(id)"
        }
    }

    enum ISOFolders {
        static let close = "images.isoFolders.close"
        static let keepEditing = "isoFolders.keepEditing"
        static let closeAnyway = "isoFolders.closeAnyway"

        static func observation(_ operation: String, id: UUID) -> String {
            "images.discovered.\(id.uuidString.lowercased()).\(operation)"
        }
    }

    enum ImageLocations {
        static let close = "images.locations.close"
        static let refresh = "images.locations.refresh"
        static let retry = "images.locations.retry"
        static let attach = "images.locations.attach"
        static let detachConfirm = "images.locations.detach.confirm"
        static let detachCancel = "images.locations.detach.cancel"
        static let pickerErrorOK = "images.locations.pickerError.ok"
        static let prepareStart = "images.locations.prepare.start"
        static let prepareCancel = "images.locations.prepare.cancel"
        static let prepareRetry = "images.locations.prepare.retry"
        static let managedRemovalCancel = "images.locations.managedCopyRemoval.cancel"
        static let managedRemovalExecute = "images.locations.managedCopyRemoval.execute"

        static func location(_ operation: String, id: UUID) -> String {
            "imageLocation.\(id.uuidString.lowercased()).\(operation)"
        }
    }

    enum Deployments {
        static let search = "deployments.search"
        static let stateFilter = "deployments.filter.state"
        static let runFilter = "deployments.filter.run"
        static let profileFilter = "deployments.filter.profile"
        static let imageFilter = "deployments.filter.image"
        static let timeFilter = "deployments.filter.time"
        static let resetFilters = "deployments.filter.reset"
    }

    enum MenuBar {
        static let server = "menubar.server"
        static let runDiagnostics = "menubar.runChecks"
        static let diagnostics = "menubar.diagnostics"
        static let operations = "menubar.operations"
        static let open = "menubar.open"
        static let settings = "menubar.settings"
        static let quit = "menubar.quit"
    }

    enum Activity {
        static let search = "activity.search"
        static let openOperations = "activity.openOperations"
        static let severityFilter = "activity.filter.severity"
        static let pause = "activity.pause"
        static let followNewest = "activity.followNewest"
        static let copyReport = "activity.copyReport"

        static func event(_ operation: String, id: UUID) -> String {
            "activity.event.\(id.uuidString.lowercased()).\(operation)"
        }
    }

    enum Diagnostics {
        static let technicalDetails = "diagnostics.technicalDetails"
        static let runAll = "diagnostics.runAll"
        static let copyReport = "diagnostics.copyReport"

        static func copy(_ id: String) -> String {
            "diagnostics.copy.\(id)"
        }

        static func contextCopy(_ id: String) -> String {
            "diagnostics.contextCopy.\(id)"
        }
    }

    enum Drivers {
        static let addSource = "drivers.addSource"
        static let search = "drivers.search"
        static let refresh = "drivers.refresh"
    }

    enum Downloads {
        static let addSource = "downloads.addSource"
        static let search = "downloads.search"
        static let refresh = "downloads.refresh"
        static let confirmSourceRemoval = "downloads.sourceRemoval.confirm"
        static let cancelSourceRemoval = "downloads.sourceRemoval.cancel"
        static let confirmHistoryRemoval = "downloads.historyRemoval.confirm"
        static let cancelHistoryRemoval = "downloads.historyRemoval.cancel"

        enum SourceEditor {
            static let name = "downloads.sourceEditor.name"
            static let url = "downloads.sourceEditor.url"
            static let provenance = "downloads.sourceEditor.provenance"
            static let filename = "downloads.sourceEditor.filename"
            static let byteCount = "downloads.sourceEditor.byteCount"
            static let sha256 = "downloads.sourceEditor.sha256"
            static let redirectHosts = "downloads.sourceEditor.redirectHosts"
            static let architecture = "downloads.sourceEditor.architecture"
            static let operatingSystem = "downloads.sourceEditor.operatingSystem"
            static let rangeRequests = "downloads.sourceEditor.rangeRequests"
            static let trustConfirmation = "downloads.sourceEditor.confirmTrust"
            static let cancel = "downloads.sourceEditor.cancel"
            static let add = "downloads.sourceEditor.add"
        }

        static func source(_ operation: String, id: String) -> String {
            "downloads.source.\(id).\(operation)"
        }

        static func artifact(_ operation: String, id: String, provider: DownloadProviderManifest) -> String {
            // Every local source uses the same artifact ID ("iso"). Keep the built-in
            // controls stable and use the immutable provider ID for custom sources.
            let key = provider.trustTier == .userTrusted ? "\(provider.providerID)/\(id)" : id
            return "downloads.artifact.\(key).\(operation)"
        }

        static func job(_ operation: String, id: UUID) -> String {
            "downloads.job.\(id.uuidString.lowercased()).\(operation)"
        }
    }

    enum Profiles {
        static let create = "profiles.create"
        static let importImage = "profiles.importImage"
        static let list = "profiles.list"
        static let confirmDelete = "profiles.delete.confirm"
        static let cancelDelete = "profiles.delete.cancel"

        enum Editor {
            static let form = "profiles.editor.form"
            static let name = "profiles.editor.name"
            static let image = "profiles.editor.image"
            static let hardwareTarget = "profiles.editor.hardwareTarget"
            static let enabled = "profiles.editor.enabled"
            static let defaultEntry = "profiles.editor.default"
            static let timeout = "profiles.editor.timeout"
            static let installMode = "profiles.editor.installMode"
            static let automatedManifest = "profiles.editor.automatedManifest"
            static let windowsSourceTabs = "profiles.editor.windowsSource.tabs"
            static let windowsSourceAccess = "profiles.editor.windowsSource.access"
            static let kernelArguments = "profiles.editor.kernelArguments"
            static let customScriptEnabled = "profiles.editor.customScript.enabled"
            static let customScript = "profiles.editor.customScript.value"
            static let cancel = "profiles.editor.cancel"
            static let save = "profiles.editor.save"
            static let saveBlocker = "profiles.editor.save.blocker"
            static let saveError = "profiles.editor.save.error"

            enum Customization {
                static let displayName = "profiles.editor.customization.displayName"
                static let notes = "profiles.editor.customization.notes"
                static let family = "profiles.editor.customization.family"
                static let baseFamily = "profiles.editor.customization.baseFamily"
                static let release = "profiles.editor.customization.release"
                static let edition = "profiles.editor.customization.edition"
                static let language = "profiles.editor.customization.language"
                static let architecture = "profiles.editor.customization.architecture"
                static let partitionLayout = "profiles.editor.customization.partitionLayout"
                static let sourceMode = "profiles.editor.customization.sourceMode"
                static let secureBootIntent = "profiles.editor.customization.secureBootIntent"
                static let driverSourceID = "profiles.editor.customization.driverSourceID"
                static let assetPaths = "profiles.editor.customization.assetPaths"
                static let recipeDraftEnabled = "profiles.editor.customization.recipeDraft.enabled"
                static let recipeDraftID = "profiles.editor.customization.recipeDraft.id"
                static let recipeDraftNotes = "profiles.editor.customization.recipeDraft.notes"
                static let recipeValidity = "profiles.editor.customization.recipeDraft.validity"
                static let observedFacts = "profiles.editor.customization.observedFacts"

                static func firmware(_ operation: String, mode: PXECore.FirmwareMode) -> String {
                    "profiles.editor.customization.firmware.\(mode.rawValue).\(operation)"
                }
            }

            enum Windows {
                static let edition = "profiles.editor.windows.setup.edition"
                static let useImageLanguage = "profiles.editor.windows.setup.useImageLanguage"
                static let chooseDrivers = "profiles.editor.windows.drivers.choose"
                static let removeDrivers = "profiles.editor.windows.drivers.remove"
                static let accountUsername = "profiles.editor.windows.account.username"
                static let passwordEnabled = "profiles.editor.windows.account.password.enabled"
                static let password = "profiles.editor.windows.account.password.value"
                static let productKeyEnabled = "profiles.editor.windows.productKey.enabled"
                static let productKey = "profiles.editor.windows.productKey.value"
                static let hideEULA = "profiles.editor.windows.setup.hideEULA"
                static let hideLocalAccount = "profiles.editor.windows.setup.hideLocalAccount"
                static let hideOnlineAccounts = "profiles.editor.windows.setup.hideOnlineAccounts"
                static let hideWireless = "profiles.editor.windows.setup.hideWireless"
                static let autoLogon = "profiles.editor.windows.setup.autoLogon"
                static let bypassTPM = "profiles.editor.windows.setup.bypassTPM"
                static let bypassSecureBoot = "profiles.editor.windows.setup.bypassSecureBoot"
                static let bypassRAM = "profiles.editor.windows.setup.bypassRAM"
                static let bypassStorage = "profiles.editor.windows.setup.bypassStorage"
                static let bypassCPU = "profiles.editor.windows.setup.bypassCPU"
                static let preventDeviceEncryption = "profiles.editor.windows.setup.preventDeviceEncryption"
                static let postInstallEnabled = "profiles.editor.windows.postInstall.enabled"
                static let postInstallCommand = "profiles.editor.windows.postInstall.command"
            }

            static func firmware(_ mode: PXECore.FirmwareMode) -> String {
                "profiles.editor.firmware.\(mode.rawValue)"
            }
        }

        static func control(_ operation: String, id: UUID) -> String {
            "profiles.\(operation).\(id.uuidString.lowercased())"
        }
    }

    enum Images {
        static let screen = "screen.images"
        static let search = "images.search"
        static let clearSearch = "images.search.clear"
        static let filter = "images.filter"
        static let sort = "images.sort"
        static let layout = "images.layout"
        static let compactView = "images.view.compact"
        static let compactViewPopover = "images.view.compact.popover"
        static let compactViewDone = "images.view.compact.done"
        static let compactManage = "images.manage.compact"
        static let compactManagePopover = "images.manage.compact.popover"
        static let compactManageDone = "images.manage.compact.done"
        static let organize = "images.organize"
        static let organizeSelection = "images.organizeSelection"
        static let manageLocations = "images.locations.manage"
        static let manageSources = "images.manageSources"
        static let importISO = "images.importISO"
        static let cancelImport = "images.import.cancel"
        static let clearSearchAndFilters = "images.search.clearAll"
        static let showHiddenSelection = "images.selection.showHidden"
        static let importCurrentFileProgress = "images.import.fileProgress"
        static let importPhase = "images.import.phase"
        static let remove = "images.removeSelected"
        static let confirmRemoval = "images.remove.confirm"
        static let cancelRemoval = "images.remove.cancel"
        static let profileDraft = "images.profileDraft"
        static let locationPreparation = "images.locations.prepare"
        static let recheckWindows = "images.windows.recheck"
        static let cancelWindowsRecheck = "images.windows.recheck.cancel"

        static func control(_ operation: String, id: UUID) -> String {
            "images.\(operation).\(id.uuidString.lowercased())"
        }
    }

    enum Network {
        static let refreshInterfaces = "network.interfaces.refresh"
        static let interface = "network.interface.picker"
        static let address = "network.address"
        static let httpPort = "network.httpPort"
        static let openDiagnostics = "network.openDiagnostics"
        static let runPreflight = "network.runPreflight"

        static func dependency(_ id: String) -> String {
            "network.dependency.\(id)"
        }
    }

    enum Operations {
        static let done = "operations.done"

        static func appRequest(_ operation: String, id: UUID) -> String {
            "operations.appRequest.\(id.uuidString.lowercased()).\(operation)"
        }

        static func importJob(_ operation: String, id: UUID) -> String {
            "operations.import.\(id.uuidString.lowercased()).\(operation)"
        }

        static func download(_ operation: String, id: UUID) -> String {
            "operations.download.\(id.uuidString.lowercased()).\(operation)"
        }
    }

    enum Onboarding {
        static let postpone = "onboarding.postpone"
        static let back = "onboarding.back"
        static let continueButton = "onboarding.continue"
        static let skip = "onboarding.skip"
        static let interface = "onboarding.interface"
        static let refreshInterfaces = "onboarding.interfaces.refresh"
        static let routerDiagnostics = "onboarding.routerDiagnostics"
        static let importISO = "onboarding.importISO"
        static let cancelImport = "onboarding.import.cancel"
        static let createProfile = "onboarding.profile.create"
        static let runDiagnostics = "onboarding.diagnostics.run"
        static let server = "onboarding.server"
    }

    enum Helper {
        static let openApprovalSettings = "helper.approval.openSettings"
        static let register = "helper.register"
    }

    enum LibrarySources {
        static let libraryManager = "images.sources"
        static let settingsManager = "settings.librarySources"
        static let onboardingManager = "onboarding.librarySources"
        static let addLibraryFolder = "images.isoFolders.addFolder"
        static let addSettingsFolder = "settings.librarySources.addFolder"
        static let addOnboardingFolder = "onboarding.addSourceFolder"
        static let retryLibraryRefresh = "images.isoFolders.refresh.retry"
        static let retrySettingsRefresh = "settings.librarySources.refresh.retry"
        static let retryOnboardingRefresh = "onboarding.librarySources.refresh.retry"
        static let removalConfirm = "librarySources.remove.confirm"
        static let removalCancel = "librarySources.remove.cancel"
        static let releaseConfirm = "librarySources.release.confirm"
        static let releaseCancel = "librarySources.release.cancel"
        static let pickerErrorOK = "librarySources.pickerError.ok"

        static func row(id: UUID) -> String {
            "librarySource.\(id.uuidString.lowercased())"
        }

        static func control(_ operation: String, id: UUID) -> String {
            "librarySource.\(id.uuidString.lowercased()).\(operation)"
        }
    }

    enum Organization {
        static let addCategory = "organization.category.add"
        static let addTag = "organization.tag.add"
        static let categoryDeleteConfirm = "organization.category.delete.confirm"
        static let categoryDeleteCancel = "organization.category.delete.cancel"
        static let tagDeleteConfirm = "organization.tag.delete.confirm"
        static let tagDeleteCancel = "organization.tag.delete.cancel"
        static let bulkApply = "organization.bulk.apply"
        static let bulkCancel = "organization.bulk.cancel"
        static let bulkCategories = "organization.bulk.categories"
        static let bulkCategoryMode = "organization.bulk.categoryMode"
        static let bulkTags = "organization.bulk.tags"
        static let bulkTagMode = "organization.bulk.tagMode"

        static func category(_ operation: String, id: UUID) -> String {
            "organization.category.\(id.uuidString.lowercased()).\(operation)"
        }

        static func tag(_ operation: String, id: UUID) -> String {
            "organization.tag.\(id.uuidString.lowercased()).\(operation)"
        }
    }

    enum Dynamic {
        static func session(_ operation: String, id: UUID) -> String {
            "deployments.client.\(operation).\(id.uuidString.lowercased())"
        }

        static func image(_ operation: String, id: UUID) -> String {
            "images.\(operation).\(id.uuidString.lowercased())"
        }

        static func profile(_ operation: String, id: UUID) -> String {
            "profiles.\(operation).\(id.uuidString.lowercased())"
        }
    }
}

private struct StudioControlAvailabilityModifier: ViewModifier {
    let availability: StudioControlAvailability

    func body(content: Content) -> some View {
        content
            .disabled(!availability.isEnabled)
            .help(availability.help)
            .accessibilityHint(availability.help)
    }
}

extension View {
    func studioControlAvailability(_ availability: StudioControlAvailability) -> some View {
        modifier(StudioControlAvailabilityModifier(availability: availability))
    }
}

@MainActor
extension StudioAppModel {
    var serverControlAvailability: StudioControlAvailability {
        StudioControlAvailability(
            isEnabled: canToggleServer,
            enabledHelp: serverToggleHelp,
            disabledReason: serverToggleHelp
        )
    }

    var diagnosticsControlAvailability: StudioControlAvailability {
        StudioControlAvailability(
            isEnabled: canRunDiagnostics,
            enabledHelp: diagnosticsActionHelp,
            disabledReason: diagnosticsActionHelp
        )
    }

    var inspectorControlAvailability: StudioControlAvailability {
        if destination == .network, !inspectorFitsCurrentWindow {
            return .disabled("Widen the window to show network details beside the configuration.")
        }
        if destination != .network, !inspectorContentAvailable {
            return .disabled("Select an image, boot profile, or client before opening its inspector.")
        }
        let isPresented = isRightPanelVisibleInWorkspace || isCompactInspectorPresented
        return .enabled(isPresented ? "Hide the details." : "Show details for the current selection.")
    }

    var importImageControlAvailability: StudioControlAvailability {
        if isImporting { return .disabled("Wait for the current image import to finish.") }
        if isMaintainingHelper { return .disabled("Wait for privileged-helper maintenance to finish.") }
        if updateState.holdsLifecycleMaintenance {
            return .disabled("Finish or dismiss the current software update first.")
        }
        if isPreparingReferencedImage {
            return .disabled("Wait for the current image preparation to finish.")
        }
        if !canImportImage {
            return .disabled("Reconnect and approve the privileged helper before importing images.")
        }
        return .enabled("Import one or more ISO images into the managed IPXease library.")
    }

    var updateCheckControlAvailability: StudioControlAvailability {
        StudioControlAvailability(
            isEnabled: canCheckForUpdates,
            enabledHelp: updateCheckHelp,
            disabledReason: updateCheckHelp
        )
    }

    var windowsDriverSourceControlAvailability: StudioControlAvailability {
        StudioControlAvailability(
            isEnabled: canManageWindowsDriverSources,
            enabledHelp: windowsDriverSourceManagementHelp,
            disabledReason: windowsDriverSourceManagementHelp
        )
    }

    var downloadManagementControlAvailability: StudioControlAvailability {
        StudioControlAvailability(
            isEnabled: canManageDownloads,
            enabledHelp: downloadManagementHelp,
            disabledReason: downloadManagementHelp
        )
    }

    var profileEditingControlAvailability: StudioControlAvailability {
        StudioControlAvailability(
            isEnabled: canEditProfiles,
            enabledHelp: profileEditingHelp,
            disabledReason: profileEditingHelp
        )
    }

    // Global persistence blockers also explain an early save rejection. This
    // excludes a profile's own active save, which finishes after its callback.
    var profilePersistenceControlAvailability: StudioControlAvailability {
        let editingAvailability = profileEditingControlAvailability
        guard editingAvailability.isEnabled else { return editingAvailability }
        if isProfileOrderRunning {
            return .disabled("Wait for the client-menu order update to finish before saving.")
        }
        return .enabled("Save your profile changes.")
    }

    func profileSaveControlAvailability(for profileID: UUID) -> StudioControlAvailability {
        let persistenceAvailability = profilePersistenceControlAvailability
        guard persistenceAvailability.isEnabled else { return persistenceAvailability }
        if isProfileOperationRunning(profileID) {
            return .disabled("Wait for this boot profile's current update to finish before saving.")
        }
        return persistenceAvailability
    }

    // The edited profile can differ from the saved row, and media facts can
    // change while its editor is open. Resolve the submitted image at Save.
    func profileDriverSaveBlockReason(for profile: PXECore.BootProfile) -> String? {
        guard profile.isEnabled, profile.customization?.windowsDriverPayload != nil else { return nil }
        guard let image = snapshot.images.first(where: { $0.id == profile.imageID }) else {
            return "Select an imported boot image before saving."
        }
        guard image.readiness == .ready else { return image.readinessDetail }
        return StudioProfileWorkflowPresentation.driverDeliveryBlockReason(
            image: image, sourceMode: profile.windowsSMBMode, customization: profile.customization
        )
    }

    func saveProfileFromEditor(
        _ profile: PXECore.BootProfile,
        completion: @escaping (Bool, String?) -> Void
    ) {
        let wasAlreadyUpdating = isProfileOperationRunning(profile.id)
        let driverBlock = profileDriverSaveBlockReason(for: profile)
        saveProfile(profile) { succeeded in
            let availability = wasAlreadyUpdating
                ? self.profileSaveControlAvailability(for: profile.id)
                : self.profilePersistenceControlAvailability
            completion(succeeded, succeeded ? nil : (availability.disabledReason ?? driverBlock))
        }
    }

    var imageManagementControlAvailability: StudioControlAvailability {
        StudioControlAvailability(
            isEnabled: canManageImages,
            enabledHelp: imageManagementHelp,
            disabledReason: imageManagementHelp
        )
    }

    var recipePackManagementControlAvailability: StudioControlAvailability {
        StudioControlAvailability(
            isEnabled: canManageRecipePacks,
            enabledHelp: recipePackManagementHelp,
            disabledReason: recipePackManagementHelp
        )
    }

    func navigate(to destination: StudioDestination) {
        dismissCompactInspector()
        self.destination = destination
    }
}
