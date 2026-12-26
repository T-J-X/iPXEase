import Foundation
import PXECore

enum StudioWindowsDriverSourcePresentation {
    struct ProfileLink: Identifiable, Hashable, Sendable {
        let id: UUID
        let name: String
        let isEnabled: Bool
        let hasPreparedPackage: Bool

        var detail: String {
            let selection = hasPreparedPackage ? "Package attached" : "Inventory reference only"
            return isEnabled ? selection : "\(selection) · Profile disabled"
        }
    }

    static func linkedProfiles(sourceID: UUID, profiles: [StudioBootProfile]) -> [ProfileLink] {
        let links: [ProfileLink] = profiles.compactMap { profile in
            let hasPackage = profile.customization?.windowsDriverPayload?.sourceID == sourceID
            guard hasPackage || profile.customization?.driverSourceID == sourceID else { return nil }
            return ProfileLink(
                id: profile.id, name: profile.name,
                isEnabled: profile.isEnabled, hasPreparedPackage: hasPackage
            )
        }
        return links.sorted {
            let comparison = $0.name.localizedStandardCompare($1.name)
            return comparison == .orderedSame ? $0.id.uuidString < $1.id.uuidString : comparison == .orderedAscending
        }
    }

    static func sourceKind(_ kind: WindowsDriverSourceKind) -> String {
        switch kind {
        case .extractedDirectory: "Extracted folder"
        case .selfExtractingExecutable: "Executable package"
        }
    }

    static func disposition(_ disposition: WindowsDriverSourceDisposition) -> String {
        switch disposition {
        case .inventoryReady: "Inventory ready"
        case .requiresExtraction: "Extraction required"
        case .noDriverINF: "No INF package found"
        }
    }
}
