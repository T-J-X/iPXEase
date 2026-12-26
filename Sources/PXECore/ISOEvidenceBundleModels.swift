import Foundation

/// Deterministic, bounded evidence bundle extracted from an ISO's header and
/// selected file prefixes, optionally enriched with source-bound Windows WIM
/// inspection facts. This is the ONLY input the on-device Gemma model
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

    /// Prepared Windows facts supplied by the service after it verifies the
    /// current ISO descriptor and the catalog's inspection digest. ISO text,
    /// filenames and model answers must never populate this field. It is
    /// advisory evidence, not boot or installation qualification.
    public struct WindowsInspectionEvidence: Codable, Hashable, Sendable {
        public let sourceSHA256: String
        public let sourceByteCount: Int64
        public let inspectionSHA256: String
        public let architecture: MachineArchitecture
        public let installBuild: Int
        public let installServicingBuild: Int
        public let setupBuild: Int?
        public let setupServicingBuild: Int?
        public let bootIndex: Int
        public let language: String
        /// The projection can omit complete names to stay within its budget.
        /// editionCount always reports the original inspected count.
        public let editionCount: Int
        public let editions: [String]

        public init(sourceSHA256: String, sourceByteCount: Int64,
                    inspectionSHA256: String, architecture: MachineArchitecture,
                    installBuild: Int, installServicingBuild: Int,
                    setupBuild: Int? = nil, setupServicingBuild: Int? = nil,
                    bootIndex: Int, language: String, editionCount: Int,
                    editions: [String]) {
            self.sourceSHA256 = sourceSHA256
            self.sourceByteCount = sourceByteCount
            self.inspectionSHA256 = inspectionSHA256
            self.architecture = architecture
            self.installBuild = installBuild
            self.installServicingBuild = installServicingBuild
            self.setupBuild = setupBuild
            self.setupServicingBuild = setupServicingBuild
            self.bootIndex = bootIndex
            self.language = language
            self.editionCount = editionCount
            self.editions = editions
        }

        /// Scalar bounds do not validate provenance. Only the service's
        /// descriptor/catalog bridge can establish the source binding.
        public var isBounded: Bool {
            func isDigest(_ value: String) -> Bool {
                value.utf8.count == 64 && value.utf8.allSatisfy {
                    (48...57).contains($0) || (97...102).contains($0)
                }
            }
            let languageParts = language.split(separator: "-", omittingEmptySubsequences: false)
            let validLanguage = language.utf8.count <= 32
                && languageParts.first.map { (2...8).contains($0.utf8.count)
                    && $0.utf8.allSatisfy { (65...90).contains($0) || (97...122).contains($0) } } == true
                && languageParts.dropFirst().allSatisfy { part in
                    (1...8).contains(part.utf8.count) && part.utf8.allSatisfy {
                        (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
                    }
                }
            return isDigest(sourceSHA256) && isDigest(inspectionSHA256) && sourceByteCount > 0
                && architecture == .x86_64
                && (10_240...Int(UInt32.max)).contains(installBuild)
                && (0...Int(UInt32.max)).contains(installServicingBuild)
                && setupBuild.map { (10_240...Int(UInt32.max)).contains($0) } != false
                && setupServicingBuild.map { (0...Int(UInt32.max)).contains($0) } != false
                && (setupServicingBuild == nil || setupBuild != nil)
                && (1...256).contains(bootIndex) && validLanguage
                && (1...64).contains(editionCount) && editions.count <= editionCount
                && Set(editions).count == editions.count
                && editions.allSatisfy { !$0.isEmpty && $0.utf8.count <= 255
                    && $0.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) } }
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
    /// extractor's bounded directory walk. The model may only reference indices
    /// into these lists; arbitrary paths are never accepted.
    public var kernelCandidates: [String]
    public var initrdCandidates: [String]
    public var windowsMedia: WindowsMediaEvidence
    public var windowsInspection: WindowsInspectionEvidence?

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
        windowsMedia: WindowsMediaEvidence = .none,
        windowsInspection: WindowsInspectionEvidence? = nil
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
        self.windowsInspection = windowsInspection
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
        case windowsInspection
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
            ) ?? .none,
            windowsInspection: try values.decodeIfPresent(
                WindowsInspectionEvidence.self, forKey: .windowsInspection
            )
        )
    }

    /// Set of deterministic, ground-truth evidence IDs present in this bundle.
    /// The model's cited `evidenceIDs` are strictly validated against this set.
    public var validEvidenceIDs: Set<String> {
        var ids: Set<String> = ["ev_volume_label", "ev_filename"]
        if elTorito.bios { ids.insert("ev_eltorito_bios") }
        if elTorito.uefi { ids.insert("ev_eltorito_uefi") }
        if windowsInspection != nil { ids.insert("ev_windows_wim_inspection") }
        for file in efiFiles { ids.insert("ev_efi_\(file)") }
        for (file, _) in interestingFiles { ids.insert("ev_file_\(file)") }
        for (i, _) in kernelCandidates.enumerated() { ids.insert("ev_kernel_\(i)") }
        for (i, _) in initrdCandidates.enumerated() { ids.insert("ev_initrd_\(i)") }
        for (i, _) in observedStrings.enumerated() { ids.insert("ev_str_\(i)") }
        return ids
    }
}
