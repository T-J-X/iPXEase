import Foundation

/// Typed response produced by the lazy-preparation backend for one opaque
/// catalogue selection route.
public enum BootCatalogueSelectionOutcome: Codable, Hashable, Sendable {
    /// Preparation has started or is still running. The client retries the
    /// same opaque selection route after the bounded delay.
    case preparing(retryAfterSeconds: Int)
    /// The exact cached/prepared payload is ready and has one immutable boot
    /// script. The identity is retained for backend cache-hit validation; it
    /// is never rendered into the client script.
    case loaded(
        identity: BootCataloguePayloadIdentity,
        bootScriptPath: ManagedRelativePath
    )
    /// Preparation or admission failed. The reason is shown and the client
    /// returns to the complete catalogue menu.
    case unavailable(reason: String)
}

/// Deterministic iPXE presentation for the lightweight catalogue seam. This
/// renderer owns no source access, preparation, payload cache, or publication
/// state; those remain behind the opaque per-entry selection route.
public enum BootCatalogueIPXERenderer {
    public static func renderMenu(
        endpoint: HTTPServerEndpoint,
        catalogue: BootCatalogueSnapshot,
        title: String = "IPXease",
        fallbackTimeoutMilliseconds: Int = 8_000,
        returnMenuPath: ManagedRelativePath? = nil
    ) throws -> String {
        try IPXEScriptRenderer.validateText(title)
        let returnMenuPath = try returnMenuPath ?? ManagedRelativePath("boot/menu.ipxe")
        let timeout = min(max(fallbackTimeoutMilliseconds, 0), 300_000)
        let entries = catalogue.orderedEntries

        var lines = [
            "#!ipxe",
            "",
            "iseq ${platform} pcbios && goto menu_pcbios ||",
            "iseq ${platform} efi && iseq ${buildarch} x86_64 && goto menu_uefi_x64 ||",
            "goto menu_unsupported",
            "",
            ":menu_pcbios",
        ]
        lines.append(contentsOf: renderMenuBody(
            title: title,
            entries: entries,
            firmware: .legacyBIOS,
            configuredDefault: catalogue.defaultEntry(for: .legacyBIOS),
            fallbackTimeoutMilliseconds: timeout
        ))
        lines.append(contentsOf: ["", ":menu_uefi_x64"])
        lines.append(contentsOf: renderMenuBody(
            title: title,
            entries: entries,
            firmware: .uefiX64,
            configuredDefault: catalogue.defaultEntry(for: .uefiX64),
            fallbackTimeoutMilliseconds: timeout
        ))
        lines.append(contentsOf: [
            "",
            ":menu_unsupported",
            "echo \(quote("IPXease: this firmware platform is not supported"))",
            "sleep 3",
            "goto local",
        ])

        for entry in entries where entry.isSelectable {
            guard let selectionPath = entry.selectionPath else { continue }
            lines.append("")
            lines.append(":\(entry.id)")
            lines.append(
                "chain \(endpoint.url(for: selectionPath)) || goto selection_failed"
            )
            // A successful child can return after the user chooses Local.
            // Stop here so the next profile label cannot run.
            lines.append("exit 0")
        }
        lines.append(contentsOf: [
            "",
            ":local",
            "exit 0",
            "",
            ":cancelled",
            "exit 0",
            "",
            ":selection_failed",
            "echo \(quote("Selection failed; returning to the IPXease catalogue")): ${errno}",
            "sleep 3",
            "chain \(endpoint.url(for: returnMenuPath)) || exit 1",
            "",
        ])
        return lines.joined(separator: "\n")
    }

    /// Renders the response served by one opaque selection route. An Unloaded
    /// first selection normally returns `.preparing`; a cache hit returns
    /// `.loaded`; every failure returns to the catalogue without inventing a
    /// payload path in the menu snapshot.
    public static func renderSelection(
        endpoint: HTTPServerEndpoint,
        entry: BootCatalogueEntry,
        outcome: BootCatalogueSelectionOutcome,
        returnMenuPath: ManagedRelativePath? = nil
    ) throws -> String {
        guard entry.isSelectable, let selectionPath = entry.selectionPath else {
            throw BootCataloguePresentationError.invalidValue(
                "An unavailable catalogue entry cannot render a selection response."
            )
        }
        try IPXEScriptRenderer.validateText(entry.title)
        let returnMenuPath = try returnMenuPath ?? ManagedRelativePath("boot/menu.ipxe")

        var lines = ["#!ipxe", ""]
        switch outcome {
        case .preparing(let retryAfterSeconds):
            guard (1...30).contains(retryAfterSeconds) else {
                throw BootCataloguePresentationError.invalidValue(
                    "The catalogue preparation retry delay must be between 1 and 30 seconds."
                )
            }
            lines.append("echo \(quote("Preparing \(entry.title)…"))")
            lines.append("sleep \(retryAfterSeconds)")
            lines.append(
                "chain \(endpoint.url(for: selectionPath)) || goto return_to_catalogue"
            )
            lines.append("exit 0")

        case .loaded(let identity, let bootScriptPath):
            guard case .profile(let profile) = entry.origin,
                  identity.profileID == profile.profileID,
                  identity.profileRevision == profile.revision,
                  identity.imageID == profile.media.imageID,
                  identity.sourceContentSHA256 == profile.media.contentSHA256 else {
                throw BootCataloguePresentationError.invalidValue(
                    "The selection cache hit is not bound to the exact catalogue entry."
                )
            }
            lines.append("echo \(quote("Loaded \(entry.title)"))")
            lines.append(
                "chain \(endpoint.url(for: bootScriptPath)) || goto return_to_catalogue"
            )
            lines.append("exit 0")

        case .unavailable(let reason):
            try IPXEScriptRenderer.validateText(reason)
            guard !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  reason.utf8.count <= 1_024 else {
                throw BootCataloguePresentationError.invalidValue(
                    "The catalogue selection failure reason is empty or too long."
                )
            }
            lines.append("echo \(quote("Unavailable: \(reason)"))")
            lines.append("sleep 3")
            lines.append("goto return_to_catalogue")
        }

        lines.append(contentsOf: [
            "",
            ":return_to_catalogue",
            "chain \(endpoint.url(for: returnMenuPath)) || exit 1",
            "",
        ])
        return lines.joined(separator: "\n")
    }

    private static func renderMenuBody(
        title: String,
        entries: [BootCatalogueEntry],
        firmware: FirmwareMode,
        configuredDefault: BootCatalogueEntry?,
        fallbackTimeoutMilliseconds: Int
    ) -> [String] {
        var lines = ["menu \(quote(title))"]
        for section in BootCatalogueCategory.allCases {
            lines.append("item --gap -- \(quote("=== \(section.title.uppercased()) ==="))")
            let sectionEntries = entries.filter { $0.category == section }
            if sectionEntries.isEmpty {
                lines.append("item --gap -- \(quote("  No entries"))")
                continue
            }
            for entry in sectionEntries {
                let supportsFirmware = entry.allowedFirmware.contains(firmware)
                if entry.isSelectable, supportsFirmware {
                    lines.append(
                        "item \(entry.id) \(quote("\(entry.title)  [\(entry.cacheState.title)]"))"
                    )
                    if let subtitle = entry.subtitle, !subtitle.isEmpty {
                        lines.append("item --gap -- \(quote("    \(subtitle)"))")
                    }
                } else {
                    let detail: String
                    if !supportsFirmware {
                        detail = firmware == .legacyBIOS
                            ? "Unavailable on Legacy BIOS"
                            : "Unavailable on UEFI x86-64"
                    } else {
                        detail = entry.statusDetail
                    }
                    lines.append(
                        "item --gap -- \(quote("  \(entry.title)  [Unavailable — \(detail)]"))"
                    )
                }
            }
        }
        lines.append("item --gap -- ------------------------------")
        lines.append("item local \(quote("Boot from local disk"))")

        let timeoutMilliseconds = configuredDefault?.timeoutSeconds
            .map { min(max($0 * 1_000, 0), 300_000) }
            ?? fallbackTimeoutMilliseconds
        var choose = "choose --timeout \(timeoutMilliseconds) --default \(configuredDefault?.id ?? "local")"
        choose += " selected || goto cancelled"
        lines.append(choose)
        lines.append("goto ${selected}")
        return lines
    }

    private static func quote(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
