# Change Phase D (E) — Advanced Mode & Authoritative Swift DHCP Server

- Commit: (this phase)
- Date: 2026-08-16
- Program: PXEase in-app architecture; first-party pure Swift DHCP server implementation (RFC 2131/2132) and Advanced Mode toggle.

## What shipped

1. **Pure Swift DHCP Server Implementation**:
   - `DHCPPacket` encoder and decoder supporting standard RFC 2131 wire format (240-byte base header + magic cookie `0x63, 0x82, 0x53, 0x63` + TLV options).
   - `SwiftDHCPServer` actor implementing the full DHCP protocol state machine:
     - `DHCPDISCOVER` -> `DHCPOFFER` with IP pool allocation and PXE/iPXE boot options.
     - `DHCPREQUEST` -> `DHCPACK` with lease commitment (or `DHCPNAK` for out-of-pool requests).
     - `DHCPRELEASE` -> frees IP lease in real time.
     - `DHCPINFORM` -> configuration acknowledgment.
   - Client architecture detection (Option 93) automatically resolves `undionly.kpxe` for BIOS and `ipxe-unsigned.efi` for UEFI x64.
   - iPXE client detection (Option 175) chains directly to HTTP boot script (`http://<host>:8080/boot/menu.ipxe`).

2. **Advanced Mode Toggle**:
   - Added `isAdvancedModeEnabled` setting in `StudioAppModel` persisted to `UserDefaults`.
   - Added **Power Features** section in Settings -> Advanced with interactive toggle for power users.

## Files

- `Sources/PXECore/DHCPServerModels.swift`: Protocol models, message types, option codes, lease structure, and packet serializer/parser.
- `Sources/PXEServiceKit/SwiftDHCPServer.swift`: Authoritative DHCP server actor with IP pool manager and boot option resolver.
- `Tests/PXEServiceKitTests/SwiftDHCPServerTests.swift`: Comprehensive test suite (7/7 tests passed).
- `Sources/PXEStudioApp/StudioAppModel.swift`: Added `isAdvancedModeEnabled` property with preference persistence.
- `Sources/PXEStudioApp/StudioNativeSettingsView.swift`: Added Power Features section in Advanced tab.

## Verification

- `SwiftDHCPServerTests` (7/7 passed).
