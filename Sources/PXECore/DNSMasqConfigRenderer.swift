import Foundation

public enum DNSMasqConfigurationError: Error, Equatable, Sendable, CustomStringConvertible {
    case invalidInterfaceName(String)
    case serverOutsideSubnet(String)
    case serverIsNetworkOrBroadcast(String)
    case invalidTFTPRoot(String)
    case invalidPXEServiceName(String)
    case invalidServiceIdentity(String)
    case endpointAddressMismatch

    public var description: String {
        switch self {
        case .invalidInterfaceName(let name): "Invalid network interface name: \(name)"
        case .serverOutsideSubnet(let address): "Server address is outside the proxy subnet: \(address)"
        case .serverIsNetworkOrBroadcast(let address): "Server address is the subnet network or broadcast address: \(address)"
        case .invalidTFTPRoot(let root): "Invalid TFTP root: \(root)"
        case .invalidPXEServiceName(let name): "Invalid PXE service name: \(name)"
        case .invalidServiceIdentity(let name): "Invalid dnsmasq service identity: \(name)"
        case .endpointAddressMismatch: "HTTP endpoint and PXE server addresses must match"
        }
    }
}

public struct DNSMasqProxyConfiguration: Codable, Hashable, Sendable {
    public var interfaceName: String
    public var subnet: IPv4Subnet
    public var serverAddress: IPv4Address
    public var tftpRootPath: String
    public var httpEndpoint: HTTPServerEndpoint
    public var biosBootstrap: ManagedRelativePath
    public var uefiBootstrap: ManagedRelativePath
    public var uefiFallbackBootstrap: ManagedRelativePath?
    public var menuScript: ManagedRelativePath
    public var pxeServiceName: String
    public var logDHCP: Bool
    public var serviceUserName: String
    public var serviceGroupName: String
    /// The user-level data-plane lane (design Phase B): dnsmasq runs as the
    /// current user, so it neither drops privileges nor binds the privileged
    /// TFTP port. The user/group directives and `enable-tftp` are omitted.
    public var runsWithoutPrivileges: Bool
    /// The privileged-spawn user lane: the runner (root, unsandboxed) starts
    /// dnsmasq — the BPF socket the sandboxed app cannot open — and dnsmasq
    /// drops to the operator's account via these directives.
    public var dropUserName: String?
    public var dropGroupName: String?

    public var dropsToUserAccount: (userName: String, groupName: String)? {
        guard let dropUserName, let dropGroupName else { return nil }
        return (dropUserName, dropGroupName)
    }

    public init(
        interfaceName: String,
        subnet: IPv4Subnet,
        serverAddress: IPv4Address,
        tftpRootPath: String,
        httpPort: Int = 8080,
        biosBootstrap: ManagedRelativePath,
        uefiBootstrap: ManagedRelativePath,
        uefiFallbackBootstrap: ManagedRelativePath? = nil,
        menuScript: ManagedRelativePath,
        pxeServiceName: String = "IPXease",
        logDHCP: Bool = true,
        serviceUserName: String = "_pxestudio",
        serviceGroupName: String = "_pxestudio",
        runsWithoutPrivileges: Bool = false,
        dropsToUserAccount: (userName: String, groupName: String)? = nil
    ) throws {
        guard !interfaceName.isEmpty,
              interfaceName.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-._".contains($0)) }) else {
            throw DNSMasqConfigurationError.invalidInterfaceName(interfaceName)
        }
        guard subnet.contains(serverAddress) else {
            throw DNSMasqConfigurationError.serverOutsideSubnet(serverAddress.rawValue)
        }
        guard serverAddress != subnet.networkAddress,
              serverAddress != subnet.broadcastAddress else {
            throw DNSMasqConfigurationError.serverIsNetworkOrBroadcast(serverAddress.rawValue)
        }
        guard tftpRootPath.hasPrefix("/"),
              !tftpRootPath.contains("\0"),
              !tftpRootPath.contains("\r"),
              !tftpRootPath.contains("\n"),
              !tftpRootPath.contains("#"),
              !tftpRootPath.contains(",") else {
            throw DNSMasqConfigurationError.invalidTFTPRoot(tftpRootPath)
        }
        guard !pxeServiceName.isEmpty,
              !pxeServiceName.contains("\0"),
              !pxeServiceName.contains("\r"),
              !pxeServiceName.contains("\n"),
              !pxeServiceName.contains("\"") else {
            throw DNSMasqConfigurationError.invalidPXEServiceName(pxeServiceName)
        }
        if runsWithoutPrivileges {
            // The no-drop lane declares its identity explicitly empty; the
            // renderer then omits the directives entirely.
            guard serviceUserName.isEmpty, serviceGroupName.isEmpty,
                  dropsToUserAccount == nil else {
                throw DNSMasqConfigurationError.invalidServiceIdentity(
                    "\(serviceUserName):\(serviceGroupName)"
                )
            }
        } else if let dropsToUserAccount {
            guard !dropsToUserAccount.userName.isEmpty,
                  !dropsToUserAccount.groupName.isEmpty,
                  dropsToUserAccount.userName.utf8.allSatisfy({ $0 >= 32 && $0 < 127 }),
                  dropsToUserAccount.groupName.utf8.allSatisfy({ $0 >= 32 && $0 < 127 }),
                  dropsToUserAccount.userName.utf8.count <= 128,
                  dropsToUserAccount.groupName.utf8.count <= 128 else {
                throw DNSMasqConfigurationError.invalidServiceIdentity(
                    "\(dropsToUserAccount.userName):\(dropsToUserAccount.groupName)"
                )
            }
        } else {
            guard serviceUserName == "_pxestudio", serviceGroupName == "_pxestudio" else {
                throw DNSMasqConfigurationError.invalidServiceIdentity(
                    "\(serviceUserName):\(serviceGroupName)"
                )
            }
        }

        self.interfaceName = interfaceName
        self.subnet = subnet
        self.serverAddress = serverAddress
        self.tftpRootPath = tftpRootPath
        self.httpEndpoint = try HTTPServerEndpoint(address: serverAddress, port: httpPort)
        self.biosBootstrap = biosBootstrap
        self.uefiBootstrap = uefiBootstrap
        self.uefiFallbackBootstrap = uefiFallbackBootstrap
        self.menuScript = menuScript
        self.pxeServiceName = pxeServiceName
        self.logDHCP = logDHCP
        self.serviceUserName = serviceUserName
        self.serviceGroupName = serviceGroupName
        self.runsWithoutPrivileges = runsWithoutPrivileges
        self.dropUserName = dropsToUserAccount?.userName
        self.dropGroupName = dropsToUserAccount?.groupName
    }

    private enum CodingKeys: String, CodingKey {
        case interfaceName, subnet, serverAddress, tftpRootPath, httpEndpoint
        case biosBootstrap, uefiBootstrap, uefiFallbackBootstrap, menuScript, pxeServiceName, logDHCP
        case serviceUserName, serviceGroupName, runsWithoutPrivileges, dropUserName, dropGroupName
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let serverAddress = try values.decode(IPv4Address.self, forKey: .serverAddress)
        let endpoint = try values.decode(HTTPServerEndpoint.self, forKey: .httpEndpoint)
        guard endpoint.address == serverAddress else {
            throw DNSMasqConfigurationError.endpointAddressMismatch
        }
        let dropUserName = try values.decodeIfPresent(String.self, forKey: .dropUserName)
        let dropGroupName = try values.decodeIfPresent(String.self, forKey: .dropGroupName)
        let dropsToUserAccount: (userName: String, groupName: String)?
        if let dropUserName, let dropGroupName {
            dropsToUserAccount = (dropUserName, dropGroupName)
        } else {
            dropsToUserAccount = nil
        }
        try self.init(
            interfaceName: values.decode(String.self, forKey: .interfaceName),
            subnet: values.decode(IPv4Subnet.self, forKey: .subnet),
            serverAddress: serverAddress,
            tftpRootPath: values.decode(String.self, forKey: .tftpRootPath),
            httpPort: endpoint.port,
            biosBootstrap: values.decode(ManagedRelativePath.self, forKey: .biosBootstrap),
            uefiBootstrap: values.decode(ManagedRelativePath.self, forKey: .uefiBootstrap),
            uefiFallbackBootstrap: values.decodeIfPresent(ManagedRelativePath.self, forKey: .uefiFallbackBootstrap),
            menuScript: values.decode(ManagedRelativePath.self, forKey: .menuScript),
            pxeServiceName: values.decode(String.self, forKey: .pxeServiceName),
            logDHCP: values.decode(Bool.self, forKey: .logDHCP),
            serviceUserName: values.decodeIfPresent(String.self, forKey: .serviceUserName) ?? "_pxestudio",
            serviceGroupName: values.decodeIfPresent(String.self, forKey: .serviceGroupName) ?? "_pxestudio",
            runsWithoutPrivileges: values.decodeIfPresent(Bool.self, forKey: .runsWithoutPrivileges) ?? false,
            dropsToUserAccount: dropsToUserAccount
        )
    }
}

public enum DNSMasqConfigRenderer {
    public static func render(_ configuration: DNSMasqProxyConfiguration) -> String {
        var lines = [
            "# Generated by IPXease. Manual changes are overwritten.",
            "port=0",
            "no-resolv",
            "no-hosts",
            "no-poll",
        ]
        if configuration.runsWithoutPrivileges {
            // The sandboxed user lane: no drop directives, and no ICMP raw
            // socket (the sandbox denies it).
            lines.append("no-ping")
        } else if let dropsToUserAccount = configuration.dropsToUserAccount {
            // The privileged-spawn user lane: the runner starts dnsmasq as
            // root and dnsmasq drops to the operator's account.
            lines.append("user=\(dropsToUserAccount.userName)")
            lines.append("group=\(dropsToUserAccount.groupName)")
            lines.append("no-ping")
        } else {
            lines.append("user=\(configuration.serviceUserName)")
            lines.append("group=\(configuration.serviceGroupName)")
        }
        lines.append(contentsOf: [
            "interface=\(configuration.interfaceName)",
            "bind-dynamic",
            "dhcp-range=\(configuration.subnet.networkAddress.rawValue),proxy,\(configuration.subnet.netmask.rawValue)",
            "dhcp-vendorclass=set:pxe,PXEClient",
            "dhcp-match=set:ipxe,175",
            "dhcp-match=set:bios,option:client-arch,0",
            "dhcp-match=set:efi64,option:client-arch,7",
            "dhcp-match=set:efi64,option:client-arch,9",
        ])
        // The user-level lanes serve proxyDHCP and HTTP only; the privileged
        // TFTP port belongs to the mini-TFTP runner (design Phase C).
        if configuration.runsWithoutPrivileges || configuration.dropsToUserAccount != nil {
            // nothing: TFTP stays off
        } else {
            lines.append(contentsOf: [
                "enable-tftp",
                "tftp-no-blocksize",
                "tftp-root=\(configuration.tftpRootPath)",
            ])
        }
        lines.append(contentsOf: [
            "dhcp-boot=tag:ipxe,\(configuration.httpEndpoint.url(for: configuration.menuScript)),,\(configuration.serverAddress.rawValue)",
            "dhcp-boot=tag:!ipxe,tag:bios,\(configuration.biosBootstrap.rawValue),,\(configuration.serverAddress.rawValue)",
            "dhcp-boot=tag:!ipxe,tag:efi64,\(configuration.uefiBootstrap.rawValue),,\(configuration.serverAddress.rawValue)",
            "pxe-service=tag:ipxe,x86PC,\"\(configuration.pxeServiceName)\",\(configuration.httpEndpoint.url(for: configuration.menuScript))",
            "pxe-service=tag:ipxe,X86-64_EFI,\"\(configuration.pxeServiceName)\",\(configuration.httpEndpoint.url(for: configuration.menuScript))",
            "pxe-service=tag:!ipxe,tag:bios,x86PC,\"\(configuration.pxeServiceName)\",\(configuration.biosBootstrap.rawValue)",
            "pxe-service=tag:!ipxe,tag:efi64,X86-64_EFI,\"\(configuration.pxeServiceName)\",\(configuration.uefiBootstrap.rawValue)",
        ])
        if let fallback = configuration.uefiFallbackBootstrap {
            lines.append("pxe-service=tag:!ipxe,tag:efi64,X86-64_EFI,\"\(configuration.pxeServiceName) (compatibility)\",\(fallback.rawValue)")
        }
        if configuration.logDHCP {
            lines.append("log-dhcp")
        }
        lines.append("log-async=25")
        lines.append("log-facility=-")
        lines.append("")
        return lines.joined(separator: "\n")
    }
}
