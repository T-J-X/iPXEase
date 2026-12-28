import Foundation

public enum IPXERenderError: Error, Equatable, Sendable, CustomStringConvertible {
    case invalidPort(Int)
    case invalidIdentifier(String)
    case unsafeText(String)
    case invalidDestinationName(String)
    case invalidFirmwarePolicy
    case missingInitialRAMDisk

    public var description: String {
        switch self {
        case .invalidPort(let port): "Invalid HTTP port: \(port)"
        case .invalidIdentifier(let identifier): "Invalid iPXE identifier: \(identifier)"
        case .unsafeText(let value): "Unsafe text in iPXE script: \(value)"
        case .invalidDestinationName(let value): "Invalid wimboot destination name: \(value)"
        case .invalidFirmwarePolicy: "An iPXE menu entry requires a unique, non-empty firmware policy"
        case .missingInitialRAMDisk: "Linux boot entries require at least one initial RAM disk"
        }
    }
}

public struct HTTPServerEndpoint: Codable, Hashable, Sendable {
    public var address: IPv4Address
    public var port: Int

    public init(address: IPv4Address, port: Int = 8080) throws {
        guard (1...65_535).contains(port) else { throw IPXERenderError.invalidPort(port) }
        self.address = address
        self.port = port
    }

    public var origin: String { "http://\(address.rawValue):\(port)" }

    private enum CodingKeys: String, CodingKey { case address, port }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            address: values.decode(IPv4Address.self, forKey: .address),
            port: values.decode(Int.self, forKey: .port)
        )
    }

    public func url(for path: ManagedRelativePath) -> String {
        origin + "/" + path.components.map(Self.encodePathComponent).joined(separator: "/")
    }

    private static func encodePathComponent(_ component: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return component.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }
}

public struct IPXEMenuEntry: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var subtitle: String?
    public var allowedFirmware: [FirmwareMode]
    public var scriptPath: ManagedRelativePath

    public init(
        id: String,
        title: String,
        subtitle: String? = nil,
        allowedFirmware: [FirmwareMode] = FirmwareMode.allCases,
        scriptPath: ManagedRelativePath
    ) throws {
        try IPXEScriptRenderer.validateIdentifier(id)
        try IPXEScriptRenderer.validateText(title)
        if let subtitle { try IPXEScriptRenderer.validateText(subtitle) }
        guard !allowedFirmware.isEmpty,
              Set(allowedFirmware).count == allowedFirmware.count else {
            throw IPXERenderError.invalidFirmwarePolicy
        }
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.allowedFirmware = allowedFirmware
        self.scriptPath = scriptPath
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, subtitle, allowedFirmware, scriptPath
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            id: values.decode(String.self, forKey: .id),
            title: values.decode(String.self, forKey: .title),
            subtitle: values.decodeIfPresent(String.self, forKey: .subtitle),
            allowedFirmware: values.decodeIfPresent(
                [FirmwareMode].self,
                forKey: .allowedFirmware
            ) ?? FirmwareMode.allCases,
            scriptPath: values.decode(ManagedRelativePath.self, forKey: .scriptPath)
        )
    }
}

public struct WIMBootFile: Codable, Hashable, Sendable {
    public var source: ManagedRelativePath
    public var destinationName: String

    public init(source: ManagedRelativePath, destinationName: String) throws {
        guard !destinationName.isEmpty,
              destinationName.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-._".contains($0)) }) else {
            throw IPXERenderError.invalidDestinationName(destinationName)
        }
        self.source = source
        self.destinationName = destinationName
    }

    private enum CodingKeys: String, CodingKey { case source, destinationName }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            source: values.decode(ManagedRelativePath.self, forKey: .source),
            destinationName: values.decode(String.self, forKey: .destinationName)
        )
    }
}

public enum IPXEBootPayload: Codable, Hashable, Sendable {
    case linux(
        kernel: ManagedRelativePath,
        initrds: [ManagedRelativePath],
        arguments: [String]
    )
    /// A Linux path that asks signed iPXE to install the distribution's signed
    /// shim before booting its signed kernel. Server-side integrity evidence and
    /// retained firmware acceptance remain separate prerequisites.
    case secureBootLinux(
        kernel: ManagedRelativePath,
        initrds: [ManagedRelativePath],
        shim: ManagedRelativePath,
        arguments: [String]
    )
    case windows(
        wimboot: ManagedRelativePath,
        files: [WIMBootFile]
    )
    case chain(script: ManagedRelativePath)
}

public struct IPXEBootEntry: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var payload: IPXEBootPayload

    public init(id: String, title: String, payload: IPXEBootPayload) throws {
        try IPXEScriptRenderer.validateIdentifier(id)
        try IPXEScriptRenderer.validateText(title)
        switch payload {
        case .linux(_, let initrds, _), .secureBootLinux(_, let initrds, _, _):
            if initrds.isEmpty { throw IPXERenderError.missingInitialRAMDisk }
        case .windows, .chain:
            break
        }
        self.id = id
        self.title = title
        self.payload = payload
    }

    private enum CodingKeys: String, CodingKey { case id, title, payload }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            id: values.decode(String.self, forKey: .id),
            title: values.decode(String.self, forKey: .title),
            payload: values.decode(IPXEBootPayload.self, forKey: .payload)
        )
    }
}

public enum IPXEScriptRenderer {
    /// Render a capture-scoped BIOS entry for legacy NIC ROMs that omit the
    /// optional iPXE Menu/Choose command set. The first PXEase-owned object is
    /// still acquired over HTTP; this mode simply follows the authoritative
    /// capture default instead of pretending an interactive menu exists.
    public static func renderLegacyCaptureMenu(
        endpoint: HTTPServerEndpoint,
        entries: [IPXEMenuEntry],
        defaultEntryID: String?
    ) throws -> String {
        guard let defaultEntryID,
              let entry = entries.first(where: { $0.id == defaultEntryID }),
              entry.allowedFirmware.contains(.legacyBIOS) else {
            let noProfileMessage = quote("IPXease: no compatible capture profile")
            return [
                "#!ipxe",
                "",
                "echo \(noProfileMessage)",
                "exit 0",
                "",
            ].joined(separator: "\n")
        }
        let bootMessage = quote("IPXease: booting capture default")
        return [
            "#!ipxe",
            "",
            "echo \(bootMessage)",
            "chain \(endpoint.url(for: entry.scriptPath)) || goto failed",
            "exit 0",
            "",
            ":failed",
            "echo Boot failed: ${errno}",
            "exit 1",
            "",
        ].joined(separator: "\n")
    }

    public static func renderMenu(
        endpoint: HTTPServerEndpoint,
        entries: [IPXEMenuEntry],
        title: String = "IPXease",
        defaultEntryID: String? = nil,
        timeoutMilliseconds: Int = 8_000
    ) throws -> String {
        try validateText(title)
        let identifiers = Set(entries.map(\.id))
        if let defaultEntryID {
            try validateIdentifier(defaultEntryID)
            guard identifiers.contains(defaultEntryID) else {
                throw IPXERenderError.invalidIdentifier(defaultEntryID)
            }
        }
        let boundedTimeout = min(max(timeoutMilliseconds, 0), 300_000)

        let biosEntries = entries.filter { $0.allowedFirmware.contains(.legacyBIOS) }
        let uefiEntries = entries.filter { $0.allowedFirmware.contains(.uefiX64) }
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
            entries: biosEntries,
            configuredDefaultEntryID: defaultEntryID,
            timeoutMilliseconds: boundedTimeout,
            emptyMessage: "No BIOS-compatible boot profiles are enabled."
        ))
        lines.append(contentsOf: ["", ":menu_uefi_x64"])
        lines.append(contentsOf: renderMenuBody(
            title: title,
            entries: uefiEntries,
            configuredDefaultEntryID: defaultEntryID,
            timeoutMilliseconds: boundedTimeout,
            emptyMessage: "No UEFI x86-64-compatible boot profiles are enabled."
        ))
        lines.append(contentsOf: ["", ":menu_unsupported"])
        lines.append(contentsOf: renderMenuBody(
            title: title,
            entries: [],
            configuredDefaultEntryID: defaultEntryID,
            timeoutMilliseconds: boundedTimeout,
            emptyMessage: "This firmware platform is not supported."
        ))

        for entry in entries {
            lines.append("")
            lines.append(":\(entry.id)")
            lines.append("chain \(endpoint.url(for: entry.scriptPath)) || goto failed")
            // A returned selection must never enter the next profile.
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
            ":failed",
            "echo Boot failed: ${errno}",
            "prompt --key 0x197e --timeout 10000 Press F12 to return to the menu || exit 1",
            "chain \(endpoint.origin)/boot/menu.ipxe",
            "",
        ])
        return lines.joined(separator: "\n")
    }

    private static func renderMenuBody(
        title: String,
        entries: [IPXEMenuEntry],
        configuredDefaultEntryID: String?,
        timeoutMilliseconds: Int,
        emptyMessage: String
    ) -> [String] {
        var lines = ["menu \(quote(title))"]
        if entries.isEmpty {
            lines.append("item --gap -- \(quote(emptyMessage))")
        } else {
            for entry in entries {
                lines.append("item \(entry.id) \(quote(entry.title))")
                if let subtitle = entry.subtitle, !subtitle.isEmpty {
                    lines.append("item --gap -- \(quote("  " + subtitle))")
                }
            }
        }
        lines.append("item --gap -- ------------------------------")
        lines.append("item local \(quote("Boot from local disk"))")

        var choose = "choose --timeout \(timeoutMilliseconds)"
        if let configuredDefaultEntryID {
            let defaultEntryID = entries.contains { $0.id == configuredDefaultEntryID }
                ? configuredDefaultEntryID
                : "local"
            choose += " --default \(defaultEntryID)"
        }
        choose += " selected || goto cancelled"
        lines.append(choose)
        lines.append("goto ${selected}")
        return lines
    }

    public static func renderBootScript(
        endpoint: HTTPServerEndpoint,
        entry: IPXEBootEntry
    ) throws -> String {
        var lines = ["#!ipxe", "", "echo \(quote("Booting " + entry.title + "…"))"]
        switch entry.payload {
        case .linux(let kernel, let initrds, let arguments):
            lines.append(contentsOf: try renderLinuxPayload(
                endpoint: endpoint,
                kernel: kernel,
                initrds: initrds,
                shim: nil,
                arguments: arguments
            ))

        case .secureBootLinux(let kernel, let initrds, let shim, let arguments):
            lines.append(contentsOf: try renderLinuxPayload(
                endpoint: endpoint,
                kernel: kernel,
                initrds: initrds,
                shim: shim,
                arguments: arguments
            ))

        case .windows(let wimboot, let files):
            lines.append("kernel \(endpoint.url(for: wimboot)) || goto failed")
            for file in files {
                lines.append(
                    "initrd --name \(file.destinationName) \(endpoint.url(for: file.source)) \(file.destinationName) || goto failed"
                )
            }
            lines.append("boot || goto failed")

        case .chain(let script):
            lines.append("chain \(endpoint.url(for: script)) || goto failed")
        }
        lines.append(contentsOf: [
            "exit 0",
            "",
            ":failed",
            "echo Boot failed: ${errno}",
            "sleep 3",
            "chain \(endpoint.origin)/boot/menu.ipxe",
            "",
        ])
        return lines.joined(separator: "\n")
    }

    private static func renderLinuxPayload(
        endpoint: HTTPServerEndpoint,
        kernel: ManagedRelativePath,
        initrds: [ManagedRelativePath],
        shim: ManagedRelativePath?,
        arguments: [String]
    ) throws -> [String] {
        guard !initrds.isEmpty else { throw IPXERenderError.missingInitialRAMDisk }
        for argument in arguments { try validateArgument(argument) }
        let initrdNames = initrds.enumerated().map { index, path in
            safeDestinationName(path.lastComponent, fallback: "initrd\(index)")
        }
        let renderedArguments = (["initrd=\(initrdNames.joined(separator: ","))"] + arguments)
            .joined(separator: " ")
        var lines = ["kernel \(endpoint.url(for: kernel)) \(renderedArguments) || goto failed"]
        for (initrd, name) in zip(initrds, initrdNames) {
            lines.append("initrd --name \(name) \(endpoint.url(for: initrd)) || goto failed")
        }
        if let shim {
            lines.append("shim \(endpoint.url(for: shim)) || goto failed")
        }
        lines.append("boot || goto failed")
        return lines
    }

    package static func validateIdentifier(_ identifier: String) throws {
        guard !identifier.isEmpty,
              identifier.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-._".contains($0)) }) else {
            throw IPXERenderError.invalidIdentifier(identifier)
        }
    }

    package static func validateText(_ text: String) throws {
        guard !text.contains("\0"), !text.contains("\r"), !text.contains("\n") else {
            throw IPXERenderError.unsafeText(text)
        }
    }

    private static func validateArgument(_ argument: String) throws {
        guard isSafeKernelArgument(argument) else {
            throw IPXERenderError.unsafeText(argument)
        }
    }

    /// iPXE tokenizes commands on whitespace and treats standalone `;`, `&&`,
    /// `||`, and `#...` tokens as control flow. It does not provide shell-style
    /// quoting, so every typed kernel argument must already be one printable
    /// ASCII token before it is rendered into a command line.
    package static func isSafeKernelArgument(_ argument: String) -> Bool {
        !argument.isEmpty
            && argument.utf8.count <= 1_024
            && argument.utf8.allSatisfy({ (0x21...0x7e).contains($0) })
            && argument != ";"
            && argument != "&&"
            && argument != "||"
            && !argument.hasPrefix("#")
    }

    private static func quote(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    private static func safeDestinationName(_ name: String, fallback: String) -> String {
        guard !name.isEmpty,
              name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-._".contains($0)) }) else {
            return fallback
        }
        return name
    }
}
