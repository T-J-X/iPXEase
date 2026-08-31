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

    /// Exact Windows setup-media path facts observed by the bounded ISO9660
    /// directory parser. These flags report presence only; no WIM, BCD, SDI,
    /// or boot-manager payload bytes are read to populate them.
    public struct WindowsMediaEvidence: Codable, Hashable, Sendable {
        public var sourcesBootWIM: Bool
        public var bootBCD: Bool
        public var bootSDI: Bool
        public var bootManager: Bool

        public init(
            sourcesBootWIM: Bool = false,
            bootBCD: Bool = false,
            bootSDI: Bool = false,
            bootManager: Bool = false
        ) {
            self.sourcesBootWIM = sourcesBootWIM
            self.bootBCD = bootBCD
            self.bootSDI = bootSDI
            self.bootManager = bootManager
        }

        public static let none = WindowsMediaEvidence()
    }

    public var filename: String
    public var volumeLabel: String
    public var iso9660: Bool
    public var elTorito: ElToritoEvidence
    public var efiFiles: [String]
    public var interestingFiles: [String: String]
    public var observedStrings: [String]
    /// Deterministic kernel/initrd candidate paths discovered by the
    /// extractor's bounded directory walk. The model may only reference indices
    /// into these lists; arbitrary paths are never accepted.
    public var kernelCandidates: [String]
    public var initrdCandidates: [String]
    public var windowsMedia: WindowsMediaEvidence

    public init(
        filename: String,
        volumeLabel: String,
        iso9660: Bool,
        elTorito: ElToritoEvidence,
        efiFiles: [String],
        interestingFiles: [String: String],
        observedStrings: [String],
        kernelCandidates: [String] = [],
        initrdCandidates: [String] = [],
        windowsMedia: WindowsMediaEvidence = .none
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
        self.windowsMedia = windowsMedia
    }

    private enum CodingKeys: String, CodingKey {
        case filename
        case volumeLabel
        case iso9660
        case elTorito
        case efiFiles
        case interestingFiles
        case observedStrings
        case kernelCandidates
        case initrdCandidates
        case windowsMedia
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            filename: try values.decode(String.self, forKey: .filename),
            volumeLabel: try values.decode(String.self, forKey: .volumeLabel),
            iso9660: try values.decode(Bool.self, forKey: .iso9660),
            elTorito: try values.decode(ElToritoEvidence.self, forKey: .elTorito),
            efiFiles: try values.decode([String].self, forKey: .efiFiles),
            interestingFiles: try values.decode([String: String].self, forKey: .interestingFiles),
            observedStrings: try values.decode([String].self, forKey: .observedStrings),
            kernelCandidates: try values.decodeIfPresent([String].self, forKey: .kernelCandidates) ?? [],
            initrdCandidates: try values.decodeIfPresent([String].self, forKey: .initrdCandidates) ?? [],
            windowsMedia: try values.decodeIfPresent(
                WindowsMediaEvidence.self,
                forKey: .windowsMedia
            ) ?? .none
        )
    }

    /// Set of deterministic, ground-truth evidence IDs present in this bundle.
    /// The model's cited `evidenceIDs` are strictly validated against this set.
    public var validEvidenceIDs: Set<String> {
        var ids: Set<String> = ["ev_volume_label", "ev_filename"]
        if elTorito.bios { ids.insert("ev_eltorito_bios") }
        if elTorito.uefi { ids.insert("ev_eltorito_uefi") }
        for file in efiFiles { ids.insert("ev_efi_\(file)") }
        for (file, _) in interestingFiles { ids.insert("ev_file_\(file)") }
        for (i, _) in kernelCandidates.enumerated() { ids.insert("ev_kernel_\(i)") }
        for (i, _) in initrdCandidates.enumerated() { ids.insert("ev_initrd_\(i)") }
        for (i, _) in observedStrings.enumerated() { ids.insert("ev_str_\(i)") }
        return ids
    }
}
