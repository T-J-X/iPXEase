import Foundation
import PXECore

/// Pure core-to-studio presentation mappings shared by the XPC service lane and
/// the in-process control plane (in-app architecture, Phase A). These are the
/// stateless translations; retained state (throughput history, activity
/// projection) lives in each service's own adapter.
enum StudioSnapshotPresentation {
    static func adaptPhase(_ state: PXECore.ServiceState) -> StudioServerPhase {
        switch state {
        case .stopped: .offline
        case .starting: .starting
        case .running: .online
        case .stopping: .stopping
        case .degraded, .failed: .degraded
        }
    }

    static func adaptImage(_ image: PXECore.BootImage) -> StudioBootImage {
        let unqualifiedSecureBoot = image.secureBootPolicy != .unsupported
        let clientPublicationBlock = PXECore.BootClientPublicationPolicy.blockReason(
            for: image.operatingSystem.family
        )
        let readiness = adaptReadiness(image.status)
        let notes = image.statusMessage.map { [$0] } ?? []
        var qualificationNotes: [String] = []
        if let clientPublicationBlock {
            qualificationNotes.append(clientPublicationBlock.serviceMessage)
        }
        if unqualifiedSecureBoot {
            qualificationNotes.append("Secure Boot is not qualified; the bundled iPXE 2.0.0 first stage still depends on Microsoft UEFI CA 2011, so any Ready state applies only to the non-Secure-Boot path.")
        }
        return StudioBootImage(
            id: image.id,
            name: image.displayName,
            release: image.operatingSystem.release ?? "Unknown release",
            family: adaptFamily(image.operatingSystem.family),
            recipeID: image.recipeID,
            architecture: image.operatingSystem.architecture.rawValue.replacingOccurrences(of: "_", with: "-"),
            sizeBytes: image.byteCount,
            readiness: readiness,
            secureBoot: false,
            firmwareModes: image.supportedFirmware.map { mode in
                switch mode {
                case .legacyBIOS: "BIOS"
                case .uefiX64: "UEFI"
                }
            },
            supportedFirmware: image.supportedFirmware,
            kernelArguments: image.kernelArguments ?? [],
            checksum: image.sha256,
            importedAt: image.importedAt,
            note: notes.isEmpty ? nil : notes.joined(separator: " "),
            qualificationNote: qualificationNotes.isEmpty ? nil : qualificationNotes.joined(separator: " "),
            sourceFilename: image.sourceFilename,
            edition: image.operatingSystem.edition,
            metadata: image.metadata,
            isReferencedOnly: image.relativeISOPath == nil,
            assessment: image.assessment
        )
    }

    static func adaptProfile(_ profile: PXECore.BootProfile, imageNames: [UUID: String]) -> StudioBootProfile {
        StudioBootProfile(
            id: profile.id,
            name: profile.name,
            subtitle: imageNames[profile.imageID] ?? "Validated boot profile",
            imageID: profile.imageID,
            isEnabled: profile.isEnabled,
            isDefault: profile.isDefault,
            timeoutSeconds: profile.timeoutSeconds,
            firmware: profile.allowedFirmware.map(\.rawValue).joined(separator: " + "),
            sortOrder: profile.sortOrder,
            allowedFirmware: profile.allowedFirmware,
            kernelArguments: profile.kernelArguments,
            customScript: profile.customScript,
            installMode: profile.installMode,
            windowsSMBMode: profile.windowsSMBMode,
            automatedInstall: profile.automatedInstall,
            unattendedPayload: profile.unattendedPayload,
            customization: profile.customization,
            revision: profile.revision,
            createdAt: profile.createdAt,
            updatedAt: profile.updatedAt
        )
    }

    static func adaptService(
        _ service: PXECore.ServiceComponentSnapshot,
        kind: StudioServiceKind
    ) -> StudioServiceState {
        StudioServiceState(
            kind: kind,
            lifecycle: service.lifecycle,
            processIdentifier: service.processIdentifier,
            bindEndpoints: service.bindEndpoints,
            observedAt: service.observedAt,
            lastTransitionAt: service.lastTransitionAt,
            lastError: service.lastError,
            activeGeneration: service.activeGeneration,
            healthEvidence: service.healthEvidence,
            observationAvailability: .available
        )
    }

    static func unavailableService(kind: StudioServiceKind, observedAt: Date) -> StudioServiceState {
        StudioServiceState(
            kind: kind,
            lifecycle: .unavailable,
            processIdentifier: nil,
            bindEndpoints: [],
            observedAt: observedAt,
            lastTransitionAt: nil,
            lastError: "The helper did not include this service in its authoritative snapshot.",
            activeGeneration: nil,
            healthEvidence: [],
            observationAvailability: .unavailable
        )
    }

    static func coreKind(_ kind: StudioServiceKind) -> PXECore.ServiceComponentKind {
        switch kind {
        case .proxyDHCP: .proxyDHCP
        case .tftp: .tftp
        case .http: .http
        case .smb: .smb
        }
    }

    static func adaptAvailability(_ availability: PXECore.TelemetryAvailability) -> StudioObservationAvailability {
        switch availability {
        case .available: .available
        case .stale: .stale
        case .unavailable: .unavailable
        }
    }

    static func adaptDiagnostics(_ reports: [PXECore.DiagnosticReport]) -> [StudioDiagnosticCheck] {
        reports.flatMap { report in
            if report.findings.isEmpty {
                let id = report.kind == .fullPreflight ? report.kind.rawValue : "report-\(report.kind.rawValue)"
                return [StudioDiagnosticCheck(
                    id: id,
                    title: report.kind.rawValue,
                    detail: report.summary,
                    remediation: nil,
                    symbol: "stethoscope",
                    status: adaptDiagnosticStatus(report.status)
                )]
            }
            let findingIDPrefix = report.kind == .fullPreflight ? "" : "\(report.kind.rawValue)-"
            return report.findings.map { finding in
                StudioDiagnosticCheck(
                    id: "\(findingIDPrefix)\(finding.id)",
                    title: finding.title,
                    detail: finding.detail,
                    remediation: finding.remediation,
                    symbol: "stethoscope",
                    status: finding.severity == .error || finding.severity == .critical ? .failed : finding.severity == .warning ? .warning : .passed
                )
            }
        }
    }

    static func adaptFamily(_ family: PXECore.OperatingSystemFamily) -> StudioImageFamily {
        switch family {
        case .ubuntu: .ubuntu
        case .debian: .debian
        case .fedora: .fedora
        case .archLinux: .arch
        case .windows: .windows
        case .custom, .unknown: .custom
        }
    }

    static func adaptReadiness(_ readiness: PXECore.BootImageStatus) -> StudioImageReadiness {
        switch readiness {
        case .ready: .ready
        case .actionRequired: .actionRequired
        case .importing: .importing
        case .unsupported, .failed: .unsupported
        }
    }

    static func adaptStage(_ stage: PXECore.ClientSessionStage) -> StudioSessionStage {
        switch stage {
        case .discovered, .proxyDHCPOffered: .discovering
        case .tftpBootstrap: .chainloading
        case .ipxeMenu: .menu
        case .transferringAssets: .transferring
        case .installerStarted: .installer
        case .completed: .complete
        case .failed: .failed
        }
    }

    static func adaptDiagnosticStatus(_ status: PXECore.DiagnosticStatus) -> StudioDiagnosticStatus {
        switch status {
        case .passed: .passed
        case .warning, .unavailable: .warning
        case .failed: .failed
        }
    }

    static func adaptLibrarySourceListing(_ backend: PXECore.LibrarySourceListing) -> StudioLibrarySourceListing {
        let sourceNames = Dictionary(uniqueKeysWithValues: backend.sources.map { ($0.id, $0.name) })
        let sources = backend.sources.map(StudioLibrarySource.init(core:))
        let images = backend.images.map { StudioDiscoveredLibraryImage(core: $0, sourceName: sourceNames[$0.sourceID] ?? "Unknown source") }
        return StudioLibrarySourceListing(sources: sources, discoveredImages: images)
    }

    static func adaptSession(
        _ session: PXECore.ClientSession,
        imageNames: [UUID: String],
        profileNames: [UUID: String] = [:],
        now: Date
    ) -> StudioClientSession {
        let lastSeen = session.events.max(by: { $0.sequence < $1.sequence })?.timestamp
            ?? session.endedAt
            ?? session.startedAt
        return StudioClientSession(
            id: session.id,
            deviceName: session.client.hostName ?? session.client.vendor ?? "PXE client",
            manufacturer: session.client.vendor ?? "Unknown vendor",
            macAddress: session.client.macAddress.rawValue,
            ipAddress: session.client.ipAddress?.rawValue ?? "Awaiting address",
            firmware: session.client.firmware?.rawValue ?? "Unknown firmware",
            architecture: session.client.architecture.rawValue,
            imageName: session.imageID.flatMap { imageNames[$0] } ?? "Boot menu",
            imageID: session.imageID,
            profileName: session.profileID.flatMap { profileNames[$0] } ?? "No profile reported",
            profileID: session.profileID,
            deploymentRun: session.deploymentRun,
            stage: adaptStage(session.stage),
            bytesPerSecond: nil,
            bytesTransferred: session.bytesTransferred,
            startedAt: session.startedAt,
            endedAt: session.endedAt,
            lastSeen: lastSeen,
            events: session.events.sorted { $0.sequence < $1.sequence }.map {
                StudioSessionEvent(
                    id: $0.id,
                    date: $0.timestamp,
                    stage: adaptStage($0.stage),
                    message: $0.message
                )
            },
            failureInsight: session.failureInsight
        )
    }
}
