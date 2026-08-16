import Foundation
import PXECore

/// Exact runtime identity supplied to the publication boundary when a
/// retained qualification record is being evaluated. The default daemon has
/// no context and therefore cannot unlock any family. Callers must provide
/// every identity that the evidence contract binds; the context never derives
/// topology or toolchain identity from a display name or a mutable path.
public struct QualificationPublicationContext: Sendable, Equatable {
    public var providerID: String?
    public var providerManifestSHA256: String?
    public var recipeManifestSHA256: String
    public var appBuild: String
    public var helperBuild: String
    public var toolchainSHA256: String
    public var machineIdentifier: String
    public var topologySHA256: String
    public var installMode: PXECore.BootInstallMode
    public var driverSetSHA256: String?
    public var unattendedBundleSHA256: String?
    public var customRecipeSHA256: String?

    public init(
        providerID: String? = nil,
        providerManifestSHA256: String? = nil,
        recipeManifestSHA256: String,
        appBuild: String,
        helperBuild: String,
        toolchainSHA256: String,
        machineIdentifier: String,
        topologySHA256: String,
        installMode: PXECore.BootInstallMode = .manual,
        driverSetSHA256: String? = nil,
        unattendedBundleSHA256: String? = nil,
        customRecipeSHA256: String? = nil
    ) {
        self.providerID = providerID
        self.providerManifestSHA256 = providerManifestSHA256
        self.recipeManifestSHA256 = recipeManifestSHA256
        self.appBuild = appBuild
        self.helperBuild = helperBuild
        self.toolchainSHA256 = toolchainSHA256
        self.machineIdentifier = machineIdentifier
        self.topologySHA256 = topologySHA256
        self.installMode = installMode
        self.driverSetSHA256 = driverSetSHA256
        self.unattendedBundleSHA256 = unattendedBundleSHA256
        self.customRecipeSHA256 = customRecipeSHA256
    }

    /// Produces one dimension for every firmware variant explicitly declared
    /// by the inspected image. Secure Boot is a distinct UEFI dimension and
    /// can never inherit ordinary UEFI evidence.
    public func dimensions(
        for image: ManagedBootImage,
        generationID: UUID
    ) -> [PXECore.QualificationEvidenceDimensions] {
        let architecture: PXECore.MachineArchitecture = switch image.classification.architecture {
        case .x86_64: .x86_64
        case .arm64: .arm64
        case .unknown: .unknown
        }
        let dimensions = image.classification.supportedFirmware.compactMap { firmware -> PXECore.QualificationEvidenceDimensions? in
            let mappedFirmware: PXECore.FirmwareMode
            let secureBoot: Bool
            switch firmware {
            case .bios:
                mappedFirmware = .legacyBIOS
                secureBoot = false
            case .uefiX64:
                mappedFirmware = .uefiX64
                secureBoot = false
            case .secureBootX64:
                mappedFirmware = .uefiX64
                secureBoot = true
            }
            return PXECore.QualificationEvidenceDimensions(
                imageSHA256: image.sha256 ?? "",
                imageByteCount: image.byteCount,
                providerID: providerID,
                providerManifestSHA256: providerManifestSHA256,
                recipeID: image.classification.recipeID,
                recipeManifestSHA256: recipeManifestSHA256,
                appBuild: appBuild,
                helperBuild: helperBuild,
                toolchainSHA256: toolchainSHA256,
                generationID: generationID,
                firmware: mappedFirmware,
                secureBoot: secureBoot,
                machineIdentifier: machineIdentifier,
                topologySHA256: topologySHA256,
                clientArchitecture: architecture,
                installMode: installMode,
                driverSetSHA256: driverSetSHA256,
                unattendedBundleSHA256: unattendedBundleSHA256,
                customRecipeSHA256: customRecipeSHA256
            )
        }
        return dimensions.sorted { lhs, rhs in
            func rank(_ value: PXECore.QualificationEvidenceDimensions) -> Int {
                if value.firmware == .legacyBIOS { return 0 }
                return value.secureBoot ? 2 : 1
            }
            return rank(lhs) < rank(rhs)
        }
    }
}
