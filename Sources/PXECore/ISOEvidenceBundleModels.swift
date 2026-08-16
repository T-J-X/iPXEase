import Foundation

/// Deterministic, bounded evidence bundle extracted from an ISO's header and
/// selected file prefixes. This is the ONLY input the on-device Gemma model
/// sees (design 13c): the bytes are never handed to the model - the parser
/// produces these facts, and the model interprets them.
public struct ISOEvidenceBundle: Codable, Hashable, Sendable {
    public struct ElToritoEvidence: Codable, Hashable, Sendable {
        public var bios: Bool
        public var uefi: Bool

        public init(bios: Bool, uefi: Bool) {
            self.bios = bios
            self.uefi = uefi
        }
    }

    public var filename: String
    public var volumeLabel: String
    public var iso9660: Bool
    public var elTorito: ElToritoEvidence
    public var efiFiles: [String]
    public var interestingFiles: [String: String]
    public var observedStrings: [String]
    /// Deterministic kernel/initrd candidate paths discovered by the
    /// extractor's bounded directory walk. The model may cite one of these;
    /// the policy layer re-verifies existence at serve time.
    public var kernelCandidates: [String]
    public var initrdCandidates: [String]

    public init(
        filename: String,
        volumeLabel: String,
        iso9660: Bool,
        elTorito: ElToritoEvidence,
        efiFiles: [String],
        interestingFiles: [String: String],
        observedStrings: [String],
        kernelCandidates: [String] = [],
        initrdCandidates: [String] = []
    ) {
        self.filename = filename
        self.volumeLabel = volumeLabel
        self.iso9660 = iso9660
        self.elTorito = elTorito
        self.efiFiles = efiFiles
        self.interestingFiles = interestingFiles
        self.observedStrings = observedStrings
        self.kernelCandidates = kernelCandidates
        self.initrdCandidates = initrdCandidates
    }
}
