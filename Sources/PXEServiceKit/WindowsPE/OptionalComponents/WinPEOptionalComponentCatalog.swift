import Foundation

/// Native Swift metadata for Microsoft ADK WinPE optional-component identities.
/// PXEase never republishes or substitutes Microsoft's CAB payloads: callers
/// must supply exact, hash-bound ADK artifacts under a declared source root.
public struct WinPEOptionalComponentCatalog: Sendable {
    private let descriptorsByID: [WinPEOptionalComponentID: WinPEOptionalComponentDescriptor]

    public init(descriptors: [WinPEOptionalComponentDescriptor]) throws {
        let pairs = descriptors.map { ($0.id, $0) }
        guard Dictionary(grouping: pairs, by: \.0).values.allSatisfy({ $0.count == 1 }) else {
            throw WinPEOptionalComponentError.invalidDescriptor("duplicate identifier")
        }
        descriptorsByID = Dictionary(uniqueKeysWithValues: pairs)
        for descriptor in descriptors {
            for dependency in descriptor.dependencies where descriptorsByID[dependency] == nil {
                throw WinPEOptionalComponentError.unknownComponent(dependency.rawValue)
            }
        }
    }

    public var descriptors: [WinPEOptionalComponentDescriptor] {
        descriptorsByID.values.sorted { $0.id < $1.id }
    }

    public func descriptor(for id: WinPEOptionalComponentID) throws -> WinPEOptionalComponentDescriptor {
        guard let descriptor = descriptorsByID[id] else {
            throw WinPEOptionalComponentError.unknownComponent(id.rawValue)
        }
        return descriptor
    }

    public static let microsoftADK: Self = try! Self(descriptors: [
        descriptor("WinPE-WMI", localization: .languagePackOptional, purpose: "Windows Management Instrumentation support."),
        descriptor("WinPE-NetFX", dependencies: ["WinPE-WMI"], purpose: ".NET support for WinPE automation."),
        descriptor("WinPE-Scripting", purpose: "Windows Script Host support."),
        descriptor("WinPE-PowerShell", dependencies: ["WinPE-WMI", "WinPE-NetFX", "WinPE-Scripting"], purpose: "PowerShell support in WinPE."),
        descriptor("WinPE-DismCmdlets", dependencies: ["WinPE-PowerShell"], purpose: "PowerShell DISM cmdlets."),
        descriptor("WinPE-StorageWMI", dependencies: ["WinPE-WMI"], purpose: "Storage management WMI providers."),
        descriptor("WinPE-SecureStartup", dependencies: ["WinPE-WMI"], purpose: "BitLocker and TPM startup tooling."),
        descriptor("WinPE-EnhancedStorage", purpose: "Enhanced-storage device support."),
        descriptor("WinPE-HTA", purpose: "HTML Application host support."),
        descriptor("WinPE-MDAC", purpose: "Microsoft Data Access Components."),
        descriptor("WinPE-Dot3Svc", purpose: "IEEE 802.1X wired-network support."),
        descriptor("WinPE-RNDIS", localization: .neutralOnly, purpose: "Remote NDIS network-device support."),
        descriptor("WinPE-PPPoE", purpose: "Point-to-Point Protocol over Ethernet support."),
        descriptor("WinPE-FMAPI", localization: .neutralOnly, purpose: "File-management API support."),
        descriptor("WinPE-PlatformID", localization: .neutralOnly, purpose: "Platform identification support."),
        descriptor("WinPE-WDS-Tools", purpose: "Windows Deployment Services client tooling."),
        descriptor("WinPE-Setup", purpose: "Core Windows Setup support."),
        descriptor("WinPE-Setup-Client", dependencies: ["WinPE-Setup"], purpose: "Windows client Setup support."),
        descriptor("WinPE-Setup-Server", dependencies: ["WinPE-Setup"], purpose: "Windows Server Setup support."),
        descriptor("WinPE-LegacySetup", dependencies: ["WinPE-Setup"], purpose: "Legacy Windows Setup compatibility."),
        descriptor("WinPE-SRT", purpose: "Windows recovery and startup-repair support."),
        descriptor("WinPE-Rejuv", purpose: "Windows recovery reset support."),
        descriptor("WinPE-WinReCfg", purpose: "Windows Recovery Environment configuration support."),
    ])

    private static func descriptor(
        _ rawID: String,
        dependencies: [String] = [],
        localization: WinPEComponentLocalization = .languagePackOptional,
        purpose: String
    ) -> WinPEOptionalComponentDescriptor {
        try! WinPEOptionalComponentDescriptor(
            id: WinPEOptionalComponentID(rawValue: rawID)!,
            dependencies: Set(dependencies.map { WinPEOptionalComponentID(rawValue: $0)! }),
            localization: localization,
            purpose: purpose
        )
    }
}
