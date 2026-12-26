import AppKit
import Foundation

enum StudioAppIconVariant: String, Codable, CaseIterable, Identifiable, Sendable {
    case aurora
    case glacier
    case prism
    case midnight
    case pearl
    case ember

    static let defaultVariant: Self = .aurora

    var id: String { rawValue }

    var title: String {
        switch self {
        case .aurora: "Aurora"
        case .glacier: "Glacier"
        case .prism: "Prism"
        case .midnight: "Midnight"
        case .pearl: "Pearl"
        case .ember: "Ember"
        }
    }

    var assetName: String {
        switch self {
        case .aurora: "PXEaseIconAurora"
        case .glacier: "PXEaseIconGlacier"
        case .prism: "PXEaseIconPrism"
        case .midnight: "PXEaseIconMidnight"
        case .pearl: "PXEaseIconPearl"
        case .ember: "PXEaseIconEmber"
        }
    }

    init(from decoder: any Decoder) throws {
        let rawValue = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: rawValue) ?? Self.defaultVariant
    }
}

/// Changes the running Dock tile through AppKit, without changing the signed
/// bundle or its Finder icon. IPXease's scene reapplies the saved choice at launch.
@MainActor
enum StudioAppIconController {
    static func image(for variant: StudioAppIconVariant) -> NSImage? {
        NSImage(named: NSImage.Name(variant.assetName))
    }

    static func apply(_ variant: StudioAppIconVariant) {
        let image = image(for: variant)
        if image == nil {
            NSLog("IPXease could not load its bundled app icon variant: %@", variant.assetName)
        }
        // An incomplete bundle must not leave a previously selected variant
        // visible. The default resource, then AppKit's original icon, are safe.
        NSApplication.shared.applicationIconImage = image ?? self.image(for: .defaultVariant)
    }
}
