# PXEase supported-image matrix — 2026-08-09

This is the current evidence matrix, not a claim that every classified image is
qualified for PXE publication. A row is only `Qualified` when the media,
firmware path, declared entrypoint, and required network evidence are retained.

| Image or path | Local evidence | PXE/entrypoint evidence | Current disposition |
| --- | --- | --- | --- |
| Ubuntu 24.04.4 Desktop amd64 | ISO hash recorded; macOS 27 inspection, local managed publication, and local ISO smoke passed | No PXEase Q0/Q1 data-plane boot or installer/live entrypoint retained; an evidence-bound production publication gate is not yet implemented | Locally Ready; PXE qualification Action Required |
| Windows 11 IoT Enterprise LTSC 2024 x64 | Exact retained ISO passed read-only inspection, asset extraction, catalog reopen, and cleanup tests | No PXEase Q2 wimboot/WinPE or Setup-source boot retained; production client publication is blocked by family policy | Action Required; not qualified or advertised |
| Debian stable, Fedora Workstation/Server, and Arch monthly x86-64 | Detection/layout recipes and fixtures exist; no exact retained-media qualification is complete | No retained PXEase Q0/Q1 entrypoint evidence | Detection only; Action Required |
| Bazzite, CachyOS, Pop!_OS, and Nobara | Explicit derivative detection exists; no derivative inherits an upstream readiness claim | No retained PXEase Q0/Q1 entrypoint evidence | Detection only; Action Required |
| iPXE 2.0.0 BIOS/UEFI payloads | Pinned payloads and script/configuration contracts pass local tests | No bridged VM or physical firmware-to-menu capture retained | Staged; not qualified |
| iPXE Secure Boot chain | Provenance and signed child-payload metadata are modeled. The signing chain uses Microsoft Corporation UEFI CA 2011, whose certificate expired on 2026-06-27; an isolated OVMF run rejected the ISO before iPXE, without proving the exact rejection cause | No retained evidence proves a firmware-compatible first stage; no Q2-SB acceptance is retained | Disabled / Action Required |
| Automated Linux or Windows profiles | Contract types and negative capability tests exist | No completed delivery contract plus VM and physical proof | Disabled |

## Qualification rules

- Filename recognition never makes an image Ready.
- Local catalog readiness and end-to-end PXE qualification are separate states.
- Referenced-only media is visible but cannot be published until explicitly
  prepared into a verified managed copy.
- The app must keep unsupported, unverified, or incomplete paths out of the
  PXE menu and must not advertise automated mode for a placeholder contract.
- The retained exact media hashes and test logs are evidence of local media
  handling only; they do not replace Q0, Q1, Q2, or physical-client evidence.
