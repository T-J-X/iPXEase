# PXEase supported-image matrix — 2026-08-09

This is the current evidence matrix, not a claim that every classified image is
qualified for PXE publication. A row is only `Qualified` when the media,
firmware path, declared entrypoint, and required network evidence are retained.

| Image or path | Local evidence | PXE/entrypoint evidence | Current disposition |
| --- | --- | --- | --- |
| Ubuntu 24.04.4 Desktop amd64 | ISO hash recorded; macOS 27 inspection and local ISO smoke passed | No PXEase Q0/Q1 data-plane boot or installer/live entrypoint retained | Action Required; not qualified |
| Windows 11 IoT Enterprise LTSC 2024 x64 | Exact retained ISO passed read-only inspection, asset extraction, catalog reopen, and cleanup tests | No PXEase Q2 wimboot/WinPE or Setup-source boot retained | Action Required; not qualified |
| iPXE 2.0.0 BIOS/UEFI payloads | Pinned payloads and script/configuration contracts pass local tests | No bridged VM or physical firmware-to-menu capture retained | Staged; not qualified |
| iPXE Secure Boot chain | Provenance and signed child-payload metadata are modeled | Firmware trust-chain acceptance is unverified; Q2-SB is not executed | Disabled / Action Required |
| Automated Linux or Windows profiles | Contract types and negative capability tests exist | No completed delivery contract plus VM and physical proof | Disabled |

## Qualification rules

- Filename recognition never makes an image Ready.
- Referenced-only media is visible but cannot be published until explicitly
  prepared into a verified managed copy.
- The app must keep unsupported, unverified, or incomplete paths out of the
  PXE menu and must not advertise automated mode for a placeholder contract.
- The retained exact media hashes and test logs are evidence of local media
  handling only; they do not replace Q0, Q1, Q2, or physical-client evidence.
