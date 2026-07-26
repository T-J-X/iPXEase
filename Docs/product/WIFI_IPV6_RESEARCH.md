# Wi-Fi PXE and IPv6 research

Status: capability research only. PXE Studio implements neither Wi-Fi PXE nor IPv6 PXE/HTTP Boot.

## Current product capability states

| Capability | State | Evidence boundary |
|---|---|---|
| Wired IPv4 proxyDHCP/TFTP/iPXE/HTTP | Supported/primary implementation foundation | No VM or physical end-to-end boot has completed. |
| Firmware Wi-Fi boot | Experimental/unknown on target | The exact ASUS model, firmware menu, wireless chipset, and preboot driver have not been recorded. |
| UEFI HTTP Boot | Experimental | UEFI defines IPv4/IPv6 HTTP Boot, but the target firmware and PXE Studio server path are unproved. |
| IPv6 PXE/netboot6 | Experimental/unsupported | Current models, dnsmasq rendering, endpoints, diagnostics, and tests are IPv4-only. |
| iPXE wireless after wired bootstrap | Experimental | iPXE has wireless settings/drivers, but hardware and security compatibility are highly device-specific. |

The UEFI 2.11 network chapter defines PXE Base Code, netboot6 DHCPv6 options, and HTTP Boot over an underlying firmware network interface. This specifies mechanisms, not a guarantee that a particular laptop firmware exposes Wi-Fi or HTTP Boot. See [UEFI 2.11 network protocols](https://uefi.org/specs/UEFI/2.11/24_Network_Protocols_SNP_PXE_BIS.html).

ASUS documentation is model-specific. ASUS support material commonly describes Ethernet PXE/network-stack options, and some firmware exposes IPv4/IPv6 PXE/HTTP toggles, but this is not evidence for the owner's laptop or for preboot Wi-Fi. See [ASUS PXE enablement guidance](https://www.asus.com/us/support/faq/1052166/). The exact model manual and current firmware settings must be captured before changing capability state.

iPXE exposes `ssid` and `key` settings and includes 802.11/WPA components, but the project's hardware list explicitly contains expected/unconfirmed devices and driver-specific coverage. Compatibility must be proven against the target adapter PCI/USB identifiers and the exact built iPXE payload. See the [iPXE settings reference](https://ipxe.org/cfg) and [iPXE hardware-driver inventory](https://ipxe.org/appnote/hardware_drivers).

## Required target evidence

1. Record exact ASUS model/SKU, BIOS/UEFI version, wireless chipset PCI/USB IDs, wired adapter IDs, and Secure Boot state.
2. Photograph/export firmware Network Stack and boot-option pages. Determine whether options are Ethernet PXE, IPv4/IPv6 HTTP Boot, or genuine WLAN boot.
3. If firmware WLAN exists, record supported authentication: open, WPA2-Personal, WPA3, 802.1X/EAP, certificate storage, hidden SSID, and regulatory-band limits.
4. Confirm the firmware exposes the wireless adapter through SNP/PXE/HTTP protocols before an OS driver loads.
5. Capture DHCPv4, DHCPv6, TFTP, HTTP, DNS, and neighbour-discovery packets on an isolated test network. Do not infer IPv6 from an IPv4 boot.
6. For iPXE wireless, identify the native driver, build options, association result, supported cipher/authentication, DHCP/IPv6 configuration, and whether credentials can be handled without unsafe persistence.
7. Test wired bootstrap followed by wireless only as a separate experiment. It may be useful for bulk transfer, but does not meet “firmware Wi-Fi PXE” and adds link/address handoff complexity.

## IPv6/HTTP design implications

IPv6 is not a flag on the current IPv4 proxy service. It requires typed IPv6 addresses/subnets, DHCPv6/netboot6 option rendering, router-advertisement and address-source decisions, bracketed URL handling, DNS policy, firewall diagnostics, listener binding, client capability negotiation, tests, and clear authority separation from the existing router. iPXE IPv6 availability also depends on its build configuration.

UEFI HTTP Boot may use DHCP extensions to discover a Boot URI or a firmware-provisioned URI. A future PXE Studio mode must determine whether the router can remain the only address authority while PXE Studio supplies only boot discovery, and must prove that behavior under capture. HTTPS introduces firmware CA/time limitations and is not automatically more interoperable.

## Promotion gates

- **Firmware Wi-Fi — Experimental:** only after the firmware exposes WLAN boot and association succeeds on the isolated network.
- **UEFI HTTP Boot — Experimental:** only after the exact client downloads a PXE Studio-controlled EFI payload over the selected IPv4/IPv6 path.
- **IPv6 PXE — Supported:** only after address-authority, DHCPv6/ProxyDHCPv6, URL, firewall, iPXE, sleep/wake, and physical tests pass with packet evidence.
- **Unsupported on this client:** use when firmware or adapter lacks the required preboot protocol/driver.

Until those gates pass, UI and documentation must show wired IPv4 as primary and label Wi-Fi/HTTP Boot/IPv6 as experimental or unsupported.

