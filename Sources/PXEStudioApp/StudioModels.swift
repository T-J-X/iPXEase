import Foundation
import PXECore
import SwiftUI

enum StudioServerPhase: String, Sendable {
    case offline
    case starting
    case online
    case stopping
    case degraded

    var title: String {
        switch self {
        case .offline: "Offline"
        case .starting: "Starting"
        case .online: "Online"
        case .stopping: "Stopping"
        case .degraded: "Needs attention"
        }
    }

    var symbol: String {
        switch self {
        case .offline: "circle"
        case .starting: "ellipsis.circle.fill"
        case .online: "dot.radiowaves.left.and.right"
        case .stopping: "stop.circle.fill"
        case .degraded: "exclamationmark.octagon.fill"
        }
    }
}

enum StudioObservationAvailability: String, Sendable {
    case available
    case stale
    case unavailable
}

enum StudioShellStatus: Equatable, Sendable {
    case disconnected
    case stale
    case offline
    case starting
    case online
    case stopping
    case attention

    static func resolve(
        connectionState: StudioObservationAvailability,
        phase: StudioServerPhase,
        hasCurrentEvidence: Bool
    ) -> Self {
        if connectionState == .unavailable { return .disconnected }
        if connectionState == .stale || !hasCurrentEvidence { return .stale }

        return switch phase {
        case .offline: .offline
        case .starting: .starting
        case .online: .online
        case .stopping: .stopping
        case .degraded: .attention
        }
    }

    var title: String {
        switch self {
        case .disconnected: "Disconnected"
        case .stale: "Status stale"
        case .offline: "Offline"
        case .starting: "Starting"
        case .online: "Online"
        case .stopping: "Stopping"
        case .attention: "Needs attention"
        }
    }

    var symbol: String {
        switch self {
        case .disconnected: "cable.connector.slash"
        case .stale: "clock.badge.exclamationmark"
        case .offline: "circle"
        case .starting: "arrow.trianglehead.2.clockwise"
        case .online: "checkmark.circle"
        case .stopping: "stop.circle"
        case .attention: "exclamationmark.triangle"
        }
    }
}

struct StudioServiceEvidencePresentation: Equatable, Sendable {
    let shellStatus: StudioShellStatus

    var connectionAvailability: StudioObservationAvailability {
        switch shellStatus {
        case .disconnected: .unavailable
        case .stale: .stale
        case .offline, .starting, .online, .stopping, .attention: .available
        }
    }

    func availability(
        for observationAvailability: StudioObservationAvailability
    ) -> StudioObservationAvailability {
        switch connectionAvailability {
        case .unavailable:
            .unavailable
        case .stale:
            observationAvailability == .unavailable ? .unavailable : .stale
        case .available:
            observationAvailability
        }
    }

    func value(
        for observationAvailability: StudioObservationAvailability,
        current: @autoclosure () -> String,
        stale: String = "Stale",
        unavailable: String = "Unavailable"
    ) -> String {
        switch availability(for: observationAvailability) {
        case .available: current()
        case .stale: stale
        case .unavailable: unavailable
        }
    }
}

enum StudioImageFamily: String, Codable, CaseIterable, Sendable {
    case ubuntu = "Ubuntu"
    case debian = "Debian"
    case fedora = "Fedora"
    case arch = "Arch Linux"
    case windows = "Windows"
    case custom = "Custom"

    var symbol: String {
        switch self {
        case .ubuntu: "circle.hexagongrid.fill"
        case .debian: "hurricane"
        case .fedora: "f.circle.fill"
        case .arch: "triangle.fill"
        case .windows: "rectangle.split.2x2.fill"
        case .custom: "shippingbox.fill"
        }
    }
}

extension StudioImageFamily {
    var coreFamily: PXECore.OperatingSystemFamily {
        switch self {
        case .ubuntu: .ubuntu
        case .debian: .debian
        case .fedora: .fedora
        case .arch: .archLinux
        case .windows: .windows
        case .custom: .custom
        }
    }
}

enum StudioImageReadiness: String, Codable, Sendable {
    case ready = "Ready"
    case actionRequired = "Action required"
    case importing = "Importing"
    case unsupported = "Unsupported"

    var symbol: String {
        switch self {
        case .ready: "checkmark.seal.fill"
        case .actionRequired: "exclamationmark.triangle.fill"
        case .importing: "arrow.trianglehead.2.clockwise.rotate.90"
        case .unsupported: "nosign"
        }
    }
}

struct StudioBootImage: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    var name: String
    var release: String
    var family: StudioImageFamily
    var recipeID: String? = nil
    var architecture: String
    var sizeBytes: Int64
    var readiness: StudioImageReadiness
    var secureBoot: Bool
    var firmwareModes: [String] = []
    var supportedFirmware: [PXECore.FirmwareMode] = []
    var kernelArguments: [String] = []
    var checksum: String
    var importedAt: Date
    var note: String?
    var qualificationNote: String? = nil
    var sourceFilename = ""
    var edition: String?
    var metadata: [String: String] = [:]
    var isReferencedOnly = false
    /// Presentation-only projection of the on-device assessment when the
    /// admission lane produced one. Rendered as AI-suggested, never policy.
    var assessment: PXECore.GemmaAssessmentSummary? = nil

    var presentationTitle: String {
        let genericTitles = ["unverified iso", "unrecognised iso", "unknown iso"]
        guard genericTitles.contains(name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()),
              !sourceFilename.isEmpty else { return name }
        let filenameTitle = URL(fileURLWithPath: sourceFilename)
            .deletingPathExtension()
            .lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return filenameTitle.isEmpty ? name : filenameTitle
    }

    var metadataSummary: String {
        var parts: [String] = []
        let rawEdition = meaningfulMetadataValue(edition)
        if let edition = rawEdition {
            let editions = Set(edition.split(separator: ",").map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }.filter { !$0.isEmpty })
            let hasDetailedEditionList = meaningfulMetadataValue(metadata["windows.editions"]) == edition
            parts.append(family == .windows && hasDetailedEditionList && editions.count > 1
                ? "\(editions.count) editions"
                : edition)
        }
        if let release = meaningfulMetadataValue(release), release != rawEdition,
           !parts.contains(release) {
            parts.append(release)
        }
        if let architecture = meaningfulMetadataValue(architecture) {
            parts.append(architecture)
        }
        if family == .windows,
           let build = meaningfulMetadataValue(metadata["windows.build"]) {
            parts.append("Build \(build)")
        }
        if family == .windows,
           let language = meaningfulMetadataValue(metadata["windows.language"]) {
            parts.append(language)
        }
        if family == .custom,
           let baseFamily = meaningfulMetadataValue(metadata["os.baseFamily"]) {
            parts.append("\(baseFamily) base")
        }
        if !parts.isEmpty { return parts.joined(separator: " · ") }
        return isReferencedOnly
            ? "Referenced ISO · Metadata pending preparation"
            : "ISO metadata unavailable"
    }

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)
    }

    var firmwareSummary: String {
        if !firmwareModes.isEmpty { return firmwareModes.joined(separator: " + ") }
        if let observed = meaningfulMetadataValue(metadata["firmware.observed"]) {
            return "Observed: \(observed) · Not validated"
        }
        if secureBoot { return "UEFI + Secure Boot" }
        switch family {
        case .ubuntu, .debian, .fedora, .arch, .custom:
            return "Client decides · BIOS + UEFI fallback"
        case .windows:
            return "Firmware not declared"
        }
    }

    var firmwareDetail: String {
        if !supportedFirmware.isEmpty {
            return "Validated branches: \(supportedFirmware.map(\.rawValue).joined(separator: " + "))"
        }
        if meaningfulMetadataValue(metadata["firmware.observed"]) != nil {
            return "Observed during inspection only; it is not a publication guarantee."
        }
        switch family {
        case .ubuntu, .debian, .fedora, .arch, .custom:
            return "The client may choose BIOS or UEFI. Publication still requires the image-specific renderer and client gates."
        case .windows:
            return "Choose and qualify a compatible firmware branch before enabling this image."
        }
    }

    var sourceKindSummary: String {
        isReferencedOnly ? "Reference in place · read-only" : "Managed library copy"
    }

    var metadataStateSummary: String {
        if metadata.isEmpty {
            return isReferencedOnly ? "Metadata pending preparation" : "Metadata not reported"
        }
        return "\(metadata.count) observed metadata fact\(metadata.count == 1 ? "" : "s")"
    }

    var readinessDetail: String {
        if let note = meaningfulMetadataValue(note) { return note }
        switch readiness {
        case .ready:
            return "Source metadata is ready for the current local checks; client qualification and publication policy still apply."
        case .actionRequired:
            return "Review the source, recipe, firmware, and exact client requirements before enabling this entry."
        case .importing:
            return "IPXease is still reading and validating this source in place."
        case .unsupported:
            return "This source is retained for reference but is not eligible for the current IPXease publication path."
        }
    }

    var qualificationDetail: String? {
        guard let qualificationNote = meaningfulMetadataValue(qualificationNote) else { return nil }
        return qualificationNote
    }

    var artworkURL: URL? {
        validatedHTTPSURL(metadata["artwork.url"])
    }

    var releaseChannelURL: URL? {
        validatedHTTPSURL(metadata["release.channel.url"])
    }

    var releaseChannelSummary: String? {
        meaningfulMetadataValue(metadata["release.channel"])
    }

    var latestReleaseSummary: String? {
        meaningfulMetadataValue(metadata["release.latest"])
    }

    private func validatedHTTPSURL(_ value: String?) -> URL? {
        guard let value = meaningfulMetadataValue(value),
              let url = URL(string: value),
              let scheme = url.scheme?.lowercased(),
              scheme == "https",
              url.host != nil,
              url.user == nil,
              url.password == nil else { return nil }
        return url
    }

    private func meaningfulMetadataValue(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.lowercased()
        guard !trimmed.isEmpty,
              !["unknown", "unknown release", "unspecified", "n/a"].contains(normalized) else {
            return nil
        }
        return trimmed
    }
}

struct StudioImagePreparationCandidate: Identifiable, Equatable, Sendable {
    var id: UUID { imageID }

    let imageID: UUID
    let referencedLocationID: UUID
    let sourceID: UUID
    let observationID: UUID
    let filename: String
    let sourceName: String
    let expectedCatalogRevision: UInt64
}

enum StudioImagePreparationState: Equatable, Sendable {
    case idle
    case running
    case ready
    case blocked(String)
    case cancelled
    case failed(String)
}

struct StudioBootProfile: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    var name: String
    var subtitle: String
    var imageID: UUID?
    var isEnabled: Bool
    var isDefault: Bool
    var timeoutSeconds: Int
    var firmware: String
    var sortOrder: Int = 0
    var allowedFirmware: [PXECore.FirmwareMode] = []
    var kernelArguments: [String] = []
    var customScript: String? = nil
    var installMode: PXECore.BootInstallMode = .manual
    var windowsSMBMode: PXECore.WindowsSMBProfileMode = .authenticatedSession
    var automatedInstall: PXECore.AutomatedInstallConfigurationReference? = nil
    var unattendedPayload: PXECore.UnattendedInstallPayload? = nil
    var customization: PXECore.BootInstallCustomizationProfile? = nil
    var revision: UInt64 = 1
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    var firmwareDisplay: String {
        if !firmware.isEmpty { return firmware }
        switch customization?.family {
        case .ubuntu, .debian, .fedora, .archLinux, .custom:
            return "Client decides"
        case .windows, .unknown, nil:
            return "Firmware pending"
        }
    }
}

/// Presentation-only copy of the immutable Active client menu. It never
/// derives entries from the mutable profile list.
struct StudioActiveBootMenuPresentation: Hashable, Sendable {
    let state: PXECore.BootMenuPublicationState
    let title: String
    let detail: String
    let entries: [PXECore.BootMenuPublicationEntry]
    let defaultEntryID: String?
    let desiredMatchesActive: Bool?

    static func resolve(_ snapshot: PXECore.BootMenuPublicationSnapshot?) -> Self {
        guard let snapshot else {
            return Self(
                state: .unavailable,
                title: "Active client menu unavailable",
                detail: "The helper has not reported an immutable Active generation.",
                entries: [],
                defaultEntryID: nil,
                desiredMatchesActive: nil
            )
        }
        let detail: String
        switch snapshot.state {
        case .active:
            if snapshot.desiredMatchesActive == false {
                detail = "The Active generation differs from the current desired catalog; retry publication before treating it as current."
            } else {
                detail = "\(snapshot.entries.count) immutable entr\(snapshot.entries.count == 1 ? "y" : "ies") currently published."
            }
        case .none:
            detail = "No immutable Active generation is published."
        case .unavailable:
            detail = snapshot.reason ?? "The Active menu metadata is unavailable."
        }
        return Self(
            state: snapshot.state,
            title: snapshot.state == .active ? "Active client menu" : "Active client menu unavailable",
            detail: detail,
            entries: snapshot.entries,
            defaultEntryID: snapshot.defaultEntryID,
            desiredMatchesActive: snapshot.desiredMatchesActive
        )
    }
}

enum StudioSessionStage: String, Sendable {
    case discovering = "Discovering"
    case chainloading = "Chainloading iPXE"
    case menu = "Boot menu"
    case transferring = "Transferring"
    case installer = "Installer started"
    case complete = "Complete"
    case failed = "Failed"

    var symbol: String {
        switch self {
        case .discovering: "dot.radiowaves.left.and.right"
        case .chainloading: "link"
        case .menu: "list.bullet.rectangle"
        case .transferring: "arrow.down.circle.fill"
        case .installer: "sparkles.rectangle.stack"
        case .complete: "checkmark.circle.fill"
        case .failed: "xmark.octagon.fill"
        }
    }
}

struct StudioClientSession: Identifiable, Hashable, Sendable {
    let id: UUID
    var deviceName: String
    var manufacturer: String
    var macAddress: String
    var ipAddress: String
    var firmware: String
    var architecture: String
    var imageName: String
    var imageID: UUID? = nil
    var profileName: String = "No profile reported"
    var profileID: UUID? = nil
    var deploymentRun: PXECore.DeploymentRunIdentity? = nil
    var stage: StudioSessionStage
    var bytesPerSecond: Double?
    var bytesTransferred: Int64 = 0
    var startedAt: Date
    var endedAt: Date?
    var lastSeen: Date
    var events: [StudioSessionEvent] = []
    /// Structured on-device diagnosis of the boot failure, when the Gemma
    /// tier interpreted this session's failure evidence. Rendered as
    /// AI-suggested; never session authority.
    var failureInsight: PXECore.GemmaFailureVerdict? = nil

    var isActive: Bool {
        endedAt == nil && ![.complete, .failed].contains(stage)
    }

    var formattedRate: String {
        guard let bytesPerSecond else { return "Unavailable" }
        return ByteCountFormatter.string(fromByteCount: Int64(bytesPerSecond), countStyle: .file) + "/s"
    }

    /// Only a complete current-schema identity may participate in a run or
    /// wave grouping. Partial or legacy evidence remains individually visible.
    var completeDeploymentRun: PXECore.DeploymentRunIdentity? {
        guard let deploymentRun,
              deploymentRun.schemaVersion == PXECore.DeploymentRunIdentity.currentSchemaVersion,
              deploymentRun.publicationGenerationID != nil,
              deploymentRun.catalogRevision != nil else { return nil }
        return deploymentRun
    }

    var deploymentRunLabel: String {
        guard let deploymentRun else { return "Run identity not reported" }
        guard let generationID = deploymentRun.publicationGenerationID,
              let catalogRevision = deploymentRun.catalogRevision else {
            return "Incomplete run identity"
        }
        return "Gen \(generationID.uuidString.prefix(8)) · r\(catalogRevision)"
    }

    var resultLabel: String {
        if !isActive, ![.complete, .failed].contains(stage) { return "Ended" }
        return switch stage {
        case .complete: "Succeeded"
        case .failed: "Failed"
        default: "In progress"
        }
    }

    var stageSortValue: Int {
        switch stage {
        case .discovering: 0
        case .chainloading: 1
        case .menu: 2
        case .transferring: 3
        case .installer: 4
        case .complete: 5
        case .failed: 6
        }
    }
}

struct StudioSessionEvent: Identifiable, Hashable, Sendable {
    let id: UUID
    let date: Date
    let stage: StudioSessionStage
    let message: String
}

enum StudioServiceKind: String, CaseIterable, Sendable {
    case proxyDHCP = "ProxyDHCP"
    case tftp = "TFTP"
    case http = "HTTP"
    case smb = "Windows SMB"

    func endpoint(httpPort: Int = 8080) -> String {
        switch self {
        case .proxyDHCP: "UDP 67 / 4011"
        case .tftp: "UDP 69"
        case .http: "TCP \(httpPort)"
        case .smb: "On demand"
        }
    }

    var symbol: String {
        switch self {
        case .proxyDHCP: "point.3.connected.trianglepath.dotted"
        case .tftp: "arrow.down.to.line"
        case .http: "globe"
        case .smb: "folder.badge.gearshape"
        }
    }
}

struct StudioServiceState: Identifiable, Hashable, Sendable {
    var id: StudioServiceKind { kind }
    let kind: StudioServiceKind
    var lifecycle: PXECore.ServiceComponentLifecycle
    var processIdentifier: Int32?
    var bindEndpoints: [PXECore.ServiceBindEndpoint]
    var observedAt: Date?
    var lastTransitionAt: Date?
    var lastError: String?
    var activeGeneration: String?
    var healthEvidence: [PXECore.ServiceHealthEvidence]
    var observationAvailability: StudioObservationAvailability

    var isHealthy: Bool {
        observationAvailability == .available && lifecycle == .running
    }

    var endpointSummary: String {
        guard !bindEndpoints.isEmpty else { return "Not bound" }
        let endpoints = bindEndpoints.map { endpoint in
            let interface = endpoint.interfaceName.map { " on \($0)" } ?? ""
            return "\(endpoint.transport.rawValue.uppercased()) \(endpoint.address):\(endpoint.port)\(interface)"
        }.joined(separator: " · ")
        return "Configured · \(endpoints)"
    }

    var detail: String {
        switch observationAvailability {
        case .unavailable:
            return lastError ?? "Unavailable — helper disconnected"
        case .stale:
            return "Stale — last observed \(observedAt?.formatted(date: .omitted, time: .standard) ?? "at an unknown time")"
        case .available:
            if let lastError, !lastError.isEmpty { return lastError }
            if let evidence = healthEvidence.last?.summary, !evidence.isEmpty { return evidence }
            switch lifecycle {
            case .unavailable: return "Unavailable"
            case .stopped: return "Stopped"
            case .starting: return "Starting"
            case .running: return "Process running"
            case .stopping: return "Stopping"
            case .failed: return "Failed without additional evidence"
            }
        }
    }
}

/// Converts a service observation into inspector-safe presentation. The
/// daemon's raw lifecycle and health evidence are retained for diagnostics,
/// but an expired/disconnected observation must never be shown as a current
/// green service.
struct StudioServiceHealthPresentation: Equatable, Sendable {
    let value: String
    let symbol: String

    static func resolve(
        service: StudioServiceState,
        availability: StudioObservationAvailability
    ) -> Self {
        switch availability {
        case .available:
            return Self(
                value: service.detail,
                symbol: service.isHealthy ? "checkmark.circle.fill" : "circle"
            )
        case .stale:
            return Self(
                value: "Stale — refresh before relying on retained evidence",
                symbol: "clock.badge.exclamationmark"
            )
        case .unavailable:
            return Self(
                value: "Unavailable — reconnect the privileged helper",
                symbol: "questionmark.circle"
            )
        }
    }
}

struct StudioThroughputPoint: Identifiable, Hashable, Sendable {
    let id = UUID()
    let date: Date
    let megabytesPerSecond: Double
}

enum StudioActivityLevel: String, Sendable {
    case info = "Info"
    case success = "Success"
    case warning = "Warning"
    case error = "Error"
}

enum StudioActivityCategory: String, Sendable {
    case general
    case onDeviceAssistance
}

struct StudioActivityEvent: Identifiable, Hashable, Sendable {
    let id: UUID
    let date: Date
    let level: StudioActivityLevel
    let title: String
    let detail: String
    let symbol: String
    let category: StudioActivityCategory

    init(
        id: UUID,
        date: Date,
        level: StudioActivityLevel,
        title: String,
        detail: String,
        symbol: String,
        category: StudioActivityCategory = .general
    ) {
        self.id = id
        self.date = date
        self.level = level
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.category = category
    }

    var accessibilityLabel: String {
        "\(title), \(level.rawValue)"
    }

    var accessibilityValue: String {
        "\(detail) Recorded \(date.formatted(date: .abbreviated, time: .standard))."
    }

    var accessibilityHint: String {
        switch category {
        case .general:
            "Durable activity history event."
        case .onDeviceAssistance:
            "Advisory history only. No Boot Profile was created, activated, or published."
        }
    }

    var accessibilityIdentifier: String {
        "activity.event.\(id.uuidString.lowercased())"
    }
}

enum StudioDiagnosticStatus: String, Sendable {
    case passed = "Passed"
    case warning = "Review"
    case failed = "Failed"
    case running = "Checking"

    var symbol: String {
        switch self {
        case .passed: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .failed: "xmark.octagon.fill"
        case .running: "clock.fill"
        }
    }

    var priority: Int {
        switch self {
        case .failed: 0
        case .warning: 1
        case .running: 2
        case .passed: 3
        }
    }
}

struct StudioDiagnosticCheck: Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    var detail: String
    var remediation: String?
    var symbol: String
    var status: StudioDiagnosticStatus
}

struct StudioSnapshot: Sendable {
    var connectionState: StudioObservationAvailability = .available
    var serviceInstanceID: UUID? = nil
    var phase: StudioServerPhase
    var statusMessage: String? = nil
    var serverAddress: String
    var selectedInterface: String
    var interfaceLabel: String
    var images: [StudioBootImage]
    var profiles: [StudioBootProfile]
    var activeBootMenu: PXECore.BootMenuPublicationSnapshot? = nil
    var sessions: [StudioClientSession]
    var services: [StudioServiceState]
    var throughput: [StudioThroughputPoint]
    var sessionTelemetryAvailability: StudioObservationAvailability = .unavailable
    var throughputTelemetryAvailability: StudioObservationAvailability = .unavailable
    var activeTransferTelemetryAvailability: StudioObservationAvailability = .unavailable
    var sessionTelemetryMessage: String?
    var sessionTelemetryObservedAt: Date? = nil
    var throughputTelemetryMessage: String?
    var activeTransferTelemetryMessage: String?
    var activity: [StudioActivityEvent]
    var diagnostics: [StudioDiagnosticCheck]
    var importJobs: [PXECore.ImportJob] = []
    var authoritativeActiveWorkCount: Int?
    var libraryBytes: Int64
    var revision: Int
    var generatedAt: Date = Date()
    var staleAfter: TimeInterval = 15
    var connectionChangedAt: Date = Date()

    var activeSessions: [StudioClientSession] {
        sessions.filter(\.isActive)
    }

    var activeSessionCount: Int? {
        guard connectionState == .available, sessionTelemetryAvailability == .available else { return nil }
        return activeSessions.count
    }

    var activeSessionCountText: String {
        activeSessionCount.map(String.init) ?? "Unavailable"
    }

    var currentThroughputMegabytesPerSecond: Double? {
        guard connectionState == .available,
              throughputTelemetryAvailability == .available else { return nil }
        return throughput.last?.megabytesPerSecond
    }

    var currentThroughputText: String {
        guard let value = currentThroughputMegabytesPerSecond else { return "Unavailable" }
        return value < 0.1 ? "No active transfer" : String(format: "%.1f MB/s", value)
    }

    var shellStatusTitle: String {
        switch connectionState {
        case .unavailable: "Disconnected"
        case .stale: "Stale"
        case .available: phase.title
        }
    }

    var shellStatusSymbol: String {
        switch connectionState {
        case .unavailable: "cable.connector.slash"
        case .stale: "clock.badge.exclamationmark"
        case .available: phase.symbol
        }
    }

    mutating func markConnectionStale(at date: Date) {
        connectionState = .stale
        if phase != .offline { phase = .degraded }
        interfaceLabel = "Connection stale — reconnecting to privileged helper"
        for index in services.indices where services[index].observationAvailability == .available {
            services[index].observationAvailability = .stale
        }
        if sessionTelemetryAvailability == .available { sessionTelemetryAvailability = .stale }
        if throughputTelemetryAvailability == .available { throughputTelemetryAvailability = .stale }
        if activeTransferTelemetryAvailability == .available { activeTransferTelemetryAvailability = .stale }
        connectionChangedAt = date
    }

    mutating func markConnectionUnavailable(at date: Date, reason: String) {
        connectionState = .unavailable
        if phase != .offline { phase = .degraded }
        interfaceLabel = reason
        sessions = []
        throughput = []
        sessionTelemetryAvailability = .unavailable
        throughputTelemetryAvailability = .unavailable
        activeTransferTelemetryAvailability = .unavailable
        authoritativeActiveWorkCount = nil
        activeBootMenu = .init(
            state: .unavailable,
            observedAt: date,
            reason: reason
        )
        connectionChangedAt = date
        for index in services.indices {
            services[index].lifecycle = .unavailable
            services[index].processIdentifier = nil
            services[index].observedAt = date
            services[index].lastError = reason
            services[index].healthEvidence = [PXECore.ServiceHealthEvidence(
                kind: .notObserved,
                summary: reason,
                observedAt: date
            )]
            services[index].observationAvailability = .unavailable
        }
    }

    static var empty: StudioSnapshot {
        StudioSnapshot(
            connectionState: .unavailable,
            phase: .offline,
            serverAddress: "Not configured",
            selectedInterface: "—",
            interfaceLabel: "Connecting to privileged helper…",
            images: [],
            profiles: [],
            sessions: [],
            services: StudioServiceKind.allCases.map {
                StudioServiceState(
                    kind: $0,
                    lifecycle: .unavailable,
                    processIdentifier: nil,
                    bindEndpoints: [],
                    observedAt: nil,
                    lastTransitionAt: nil,
                    lastError: "Connecting to privileged helper…",
                    activeGeneration: nil,
                    healthEvidence: [],
                    observationAvailability: .unavailable
                )
            },
            throughput: [],
            sessionTelemetryAvailability: .unavailable,
            throughputTelemetryAvailability: .unavailable,
            activeTransferTelemetryAvailability: .unavailable,
            activity: [],
            diagnostics: [],
            authoritativeActiveWorkCount: nil,
            libraryBytes: 0,
            revision: 0,
            generatedAt: Date(),
            staleAfter: 15,
            connectionChangedAt: Date()
        )
    }

}

struct StudioServerConfiguration: Codable, Sendable, Equatable {
    var interfaceName: String
    var address: String
    var httpPort: Int
    var proxyModeOnly: Bool

    var fingerprint: String {
        "\(interfaceName)|\(address)|\(httpPort)|\(proxyModeOnly)"
    }
}

enum StudioLibrarySourceAvailability: String, Sendable {
    case unknown
    case available
    case unavailable
    case staleBookmark
    case permissionDenied
    case volumeMissing
    case failed

    var toneColor: Color {
        switch self {
        case .available: StudioPalette.mint
        case .staleBookmark: StudioPalette.amber
        case .permissionDenied, .volumeMissing, .failed, .unavailable: StudioPalette.rose
        case .unknown: .secondary
        }
    }

    init(core value: PXECore.LibrarySourceAvailability) {
        self = StudioLibrarySourceAvailability(rawValue: value.rawValue) ?? .unknown
    }
}

enum StudioLibrarySourceAccessPolicy: String, Sendable {
    case persistedBookmark
    case askEveryTime

    init(core value: PXECore.LibrarySourceAccessPolicy) {
        self = StudioLibrarySourceAccessPolicy(rawValue: value.rawValue) ?? .persistedBookmark
    }

    var displayTitle: String {
        switch self {
        case .persistedBookmark: "Reopen with saved access"
        case .askEveryTime: "Ask Every Time"
        }
    }
}

struct StudioLibrarySource: Identifiable, Hashable, Sendable {
    let id: UUID
    var name: String
    var isEnabled: Bool
    var bookmarkData: Data
    var bookmarkSHA256: String
    var folderDisplayHint: String
    var isRecursive: Bool
    var includePatterns: [String]
    var excludePatterns: [String]
    var createdAt: Date
    var updatedAt: Date
    var lastScanAttemptedAt: Date?
    var lastScanSucceededAt: Date?
    var availability: StudioLibrarySourceAvailability
    var errorCode: String?
    var errorMessage: String?
    var volumeIdentifierHint: String?
    var bookmarkIsStale: Bool
    var accessPolicy: StudioLibrarySourceAccessPolicy
    var isAccessReleased: Bool
    var sortOrder: Int64?
    var revision: UInt64

    var isHealthy: Bool {
        availability == .available
    }

    init(core source: PXECore.LibrarySource) {
        id = source.id
        name = source.name
        isEnabled = source.isEnabled
        bookmarkData = source.bookmarkData
        bookmarkSHA256 = source.bookmarkSHA256
        folderDisplayHint = source.folderDisplayHint
        isRecursive = source.isRecursive
        includePatterns = source.includePatterns
        excludePatterns = source.excludePatterns
        createdAt = source.createdAt
        updatedAt = source.updatedAt
        lastScanAttemptedAt = source.lastScanAttemptedAt
        lastScanSucceededAt = source.lastScanSucceededAt
        availability = StudioLibrarySourceAvailability(core: source.availability)
        errorCode = source.errorCode
        errorMessage = source.errorMessage
        volumeIdentifierHint = source.volumeIdentifierHint
        bookmarkIsStale = source.bookmarkIsStale
        accessPolicy = StudioLibrarySourceAccessPolicy(core: source.accessPolicy)
        isAccessReleased = source.isAccessReleased
        sortOrder = source.sortOrder
        revision = source.revision
    }

    init(
        id: UUID = UUID(),
        name: String,
        isEnabled: Bool,
        bookmarkData: Data,
        bookmarkSHA256: String,
        folderDisplayHint: String,
        isRecursive: Bool = false,
        includePatterns: [String] = ["*.iso"],
        excludePatterns: [String] = [],
        createdAt: Date = .now,
        updatedAt: Date = .now,
        lastScanAttemptedAt: Date? = nil,
        lastScanSucceededAt: Date? = nil,
        availability: StudioLibrarySourceAvailability = .unknown,
        errorCode: String? = nil,
        errorMessage: String? = nil,
        volumeIdentifierHint: String? = nil,
        bookmarkIsStale: Bool = false,
        accessPolicy: StudioLibrarySourceAccessPolicy = .persistedBookmark,
        isAccessReleased: Bool = false,
        sortOrder: Int64? = nil,
        revision: UInt64 = 1
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.bookmarkData = bookmarkData
        self.bookmarkSHA256 = bookmarkSHA256
        self.folderDisplayHint = folderDisplayHint
        self.isRecursive = isRecursive
        self.includePatterns = includePatterns
        self.excludePatterns = excludePatterns
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastScanAttemptedAt = lastScanAttemptedAt
        self.lastScanSucceededAt = lastScanSucceededAt
        self.availability = availability
        self.errorCode = errorCode
        self.errorMessage = errorMessage
        self.volumeIdentifierHint = volumeIdentifierHint
        self.bookmarkIsStale = bookmarkIsStale
        self.accessPolicy = accessPolicy
        self.isAccessReleased = isAccessReleased
        self.sortOrder = sortOrder
        self.revision = revision
    }

    func asCore() -> PXECore.LibrarySource {
        PXECore.LibrarySource(
            id: id,
            name: name,
            isEnabled: isEnabled,
            bookmarkData: bookmarkData,
            bookmarkSHA256: bookmarkSHA256,
            folderDisplayHint: folderDisplayHint,
            isRecursive: isRecursive,
            includePatterns: includePatterns,
            excludePatterns: excludePatterns,
            createdAt: createdAt,
            updatedAt: updatedAt,
            lastScanAttemptedAt: lastScanAttemptedAt,
            lastScanSucceededAt: lastScanSucceededAt,
            availability: coreAvailability,
            errorCode: errorCode,
            errorMessage: errorMessage,
            volumeIdentifierHint: volumeIdentifierHint,
            bookmarkIsStale: bookmarkIsStale,
            accessPolicy: PXECore.LibrarySourceAccessPolicy(rawValue: accessPolicy.rawValue)
                ?? .persistedBookmark,
            isAccessReleased: isAccessReleased,
            sortOrder: sortOrder,
            revision: revision
        )
    }

    private var coreAvailability: PXECore.LibrarySourceAvailability {
        PXECore.LibrarySourceAvailability(rawValue: availability.rawValue) ?? .unknown
    }
}

struct StudioDiscoveredLibraryImage: Identifiable, Hashable, Sendable {
    let id: UUID
    let sourceID: UUID
    let sourceName: String
    var relativePath: String
    var filename: String
    var byteCount: Int64
    var modificationDate: Date
    var discoveredAt: Date
    var availability: PXECore.DiscoveredLibraryImageAvailability
    var lastSeenAt: Date
    var missingSince: Date?
    var identity: PXECore.LibrarySourceObservationIdentity?
    /// Normalized identity from PXECore; never reconstructed from display data.
    let observationFingerprintSHA256: String

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file)
    }

    init(core: PXECore.DiscoveredLibraryImage, sourceName: String) {
        id = core.id
        sourceID = core.sourceID
        self.sourceName = sourceName
        relativePath = core.relativePath
        filename = core.filename
        byteCount = core.byteCount
        modificationDate = core.modificationDate
        discoveredAt = core.discoveredAt
        availability = core.availability
        lastSeenAt = core.lastSeenAt
        missingSince = core.missingSince
        identity = core.identity
        observationFingerprintSHA256 = core.observationFingerprintSHA256
    }
}

struct StudioLibrarySourceListing: Sendable {
    var sources: [StudioLibrarySource]
    var discoveredImages: [StudioDiscoveredLibraryImage]
}

struct StudioLibraryTaxonomy: Sendable {
    var operations: [PXECore.CatalogOperation] = []
    var categories: [PXECore.ImageCategory]
    var tags: [PXECore.ImageTag]
    var categoryMemberships: [PXECore.ImageCategoryMembership]
    var tagMemberships: [PXECore.ImageTagMembership]

    static let empty = StudioLibraryTaxonomy(
        operations: [],
        categories: [],
        tags: [],
        categoryMemberships: [],
        tagMemberships: []
    )
}

enum StudioLibrarySourceFailurePhase: String, Sendable {
    case listing
    case saving
    case removing
    case scanning
    case reconciling
    case addingReference
}

struct StudioLibrarySourceFailure: Equatable, Sendable {
    let sourceID: UUID?
    let phase: StudioLibrarySourceFailurePhase
    let message: String
    let isRetryable: Bool
    let recoverySuggestion: String
}

struct StudioResolvedImageRemovalTarget: Hashable, Sendable {
    enum Ownership: String, Sendable {
        case metadata
        case pxeStudioManaged
        case userOwned

        init(core value: PXECore.RemovalTargetOwnership) {
            self = Ownership(rawValue: value.rawValue) ?? .metadata
        }

        var label: String {
            switch self {
            case .metadata: "Metadata"
            case .pxeStudioManaged: "PXE-managed"
            case .userOwned: "User-owned"
            }
        }
    }

    let target: String
    let ownership: Ownership
    let exists: Bool

    init(core: PXECore.ResolvedImageRemovalTarget) {
        target = String(describing: core.target)
        ownership = Ownership(core: core.ownership)
        exists = core.exists
    }
}

struct StudioImageRemovalPreflight: Sendable {
    let imageID: UUID
    let catalogRevision: UInt64
    let resolvedTargets: [StudioResolvedImageRemovalTarget]
    let blockers: [String]
    let managedCopyConsequence: PXECore.ManagedCopyRemovalConsequence?
    let confirmationToken: UUID?
    let expiresAt: Date?

    var canExecute: Bool { blockers.isEmpty && confirmationToken != nil }

    func canExecute(at date: Date) -> Bool {
        guard canExecute, let expiresAt else { return false }
        return date <= expiresAt
    }

    init(core preflight: PXECore.ImageRemovalPreflight) {
        imageID = preflight.imageID
        catalogRevision = preflight.catalogRevision
        resolvedTargets = preflight.resolvedTargets.map(StudioResolvedImageRemovalTarget.init)
        blockers = preflight.blockers
        managedCopyConsequence = preflight.managedCopyConsequence
        confirmationToken = preflight.confirmationToken
        expiresAt = preflight.expiresAt
    }

    func asCore() -> PXECore.ImageRemovalExecutionRequest {
        PXECore.ImageRemovalExecutionRequest(confirmationToken: confirmationToken ?? UUID())
    }

    init(
        imageID: UUID,
        catalogRevision: UInt64,
        resolvedTargets: [StudioResolvedImageRemovalTarget],
        blockers: [String],
        managedCopyConsequence: PXECore.ManagedCopyRemovalConsequence? = nil,
        confirmationToken: UUID?,
        expiresAt: Date?
    ) {
        self.imageID = imageID
        self.catalogRevision = catalogRevision
        self.resolvedTargets = resolvedTargets
        self.blockers = blockers
        self.managedCopyConsequence = managedCopyConsequence
        self.confirmationToken = confirmationToken
        self.expiresAt = expiresAt
    }
}
