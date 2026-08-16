import Foundation

/// Deployment intent the on-device classifier suggests for the media
/// (design 13c). This is a suggestion tier only: the deterministic
/// classifier and its recipe/boot-critical-path rules remain the authority.
public enum GemmaDeploymentStyle: String, Codable, CaseIterable, Hashable, Sendable {
    case unknown
    case live
    case installer
    case netinstall
    case windowsInstaller
}

/// The on-device Gemma tier's evidence verdict (design 13c/13d output spec).
///
/// The verdict is produced from an `ISOEvidenceBundle` (the parser stays the
/// fact boundary) and is always validated against the deterministic rules
/// before use: kernel arguments must be safe renderable tokens and boot
/// modes must be supported by the observed El Torito / EFI facts. A verdict
/// never bypasses the deterministic classifier or grants publication
/// eligibility by itself.
public struct GemmaEvidenceVerdict: Codable, Hashable, Sendable, Equatable {
    public var family: OperatingSystemFamily
    public var edition: String?
    public var architecture: MachineArchitecture
    public var deploymentStyle: GemmaDeploymentStyle
    public var bootModes: Set<FirmwareMode>
    public var confidence: Double
    public var profileSuggestion: String?
    public var kernelArguments: [String]
    public var evidence: String?

    public init(
        family: OperatingSystemFamily,
        edition: String? = nil,
        architecture: MachineArchitecture,
        deploymentStyle: GemmaDeploymentStyle = .unknown,
        bootModes: Set<FirmwareMode> = [],
        confidence: Double,
        profileSuggestion: String? = nil,
        kernelArguments: [String] = [],
        evidence: String? = nil
    ) {
        self.family = family
        self.edition = edition
        self.architecture = architecture
        self.deploymentStyle = deploymentStyle
        self.bootModes = bootModes
        self.confidence = confidence
        self.profileSuggestion = profileSuggestion
        self.kernelArguments = kernelArguments
        self.evidence = evidence
    }
}
