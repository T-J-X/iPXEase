# PXEase supported-image matrix — 2026-08-29

This is the current evidence matrix. It supersedes the live-status claims in
`SUPPORTED_IMAGE_MATRIX_2026-08-09.md`; that earlier file remains a historical
record of the pre-qualification state.

`Qualified` is intentionally narrow. It means the exact media, firmware,
publication, entrypoint, guest outcome, and cleanup listed here have retained
evidence. It does not automatically cover physical hardware, Secure Boot,
different media revisions, another architecture, or an untested driver set.

| Image or path | Retained end-to-end evidence | Current disposition |
| --- | --- | --- |
| Ubuntu 24.04.4 Desktop amd64 | Q1 attended UEFI PXE/install/local reboot: `/Users/terry/Documents/PXE-Evidence/2026-08-22/pass04-s21-s22-attended-uefi-cocoa-httpfix-5c5084e-20260822T214326Z/`. Q1 unattended NoCloud install/first boot/markers/cleanup: `/Users/terry/Documents/PXE-Evidence/2026-08-23/pass05-linux-ubuntu-zero-touch-20260823T041741Z/` plus the read-only repair root. Exact ISO SHA-256 `3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e`. | `Qualified` for the retained QEMU UEFI attended and unattended routes. Physical-client, Secure Boot, other firmware/NICs, and other Ubuntu releases remain separate. |
| Windows 11 IoT Enterprise LTSC 2024 x64, release 26100.1742 | Exact ISO `B6F0B93D-374A-4E28-B4AF-5C02B5B1B49B`, 5,144,817,664 bytes, SHA-256 `4f59662a96fc1da48c1b415d6c369d08af55ddd64e8f1c84e0166d9e50405d7a`; WIM index 2 / `IoTEnterpriseS`. Protected authenticated-SMB attended install, local-disk reboots, Administrator desktop, shutdown, and cleanup passed in `/Users/terry/Documents/PXE-Evidence/2026-08-29/pass07-windows-controlled-diagnostic-smb-build95-20260829T091817Z/`. The unattended answer-file route, local-disk reboots, Administrator desktop, normal QEMU exit, and cleanup passed in `/Users/terry/Documents/PXE-Evidence/2026-08-29/pass07-windows-unattended-smb-build95-20260829T110140Z/`. | `Qualified` for the exact retained QEMU UEFI attended and unattended protected-SMB routes. Do not generalize to physical hardware, Secure Boot, another Windows build, BIOS, ARM, or an untested storage/NIC driver. |
| Debian stable, Fedora Workstation/Server, and Arch monthly x86-64 | Detection/layout recipes and fixtures exist; no exact retained media has completed the full current qualification route. | Detection only; Action Required. |
| Bazzite, CachyOS, Pop!_OS, and Nobara | Derivative detection exists. A derivative never inherits an upstream qualification claim. | Detection only; Action Required. |
| iPXE BIOS/UEFI payloads | The retained Q1/Q2 UEFI routes prove the exact UEFI data plane used by those runs. Other payload/firmware combinations remain bound to their own evidence requirements. | Qualified only as part of the exact retained routes; no blanket firmware or physical-client claim. |
| iPXE Secure Boot chain | Provenance and signed-child metadata are modeled. No current complete-chain, current-certificate, physical or OVMF acceptance record closes the Secure Boot route. | Disabled / Action Required; Pass 08 work. |
| Automated Linux profiles | The exact Ubuntu profile `964DFC34-D43A-4BF3-8347-663F17E2979C` completed its retained product-published NoCloud route. | Qualified for that exact image/profile/recipe binding only. |
| Automated Windows profiles | The exact protected-SMB profile `C3C96D96-E455-43FD-B45C-B6351AD553FD` and hash-bound answer bundle completed the retained unattended route. | Qualified for that exact image/profile/answer binding only. |

## Qualification rules

- Filename recognition, parsing, local mounting, or a unit test never makes an
  image end-to-end qualified.
- A qualified result is immutable to its image hash, profile, recipe/answer
  bundle, package, firmware, network path, guest resources, and evidence root.
- Referenced-only media remains read-only and cannot be published until the
  applicable preparation and source-identity checks pass.
- The app must keep unsupported, stale, unverified, or incomplete routes out of
  the active client menu.
- QEMU evidence does not imply physical-client compatibility. UEFI evidence does
  not imply legacy BIOS or Secure Boot compatibility.
- A completed attended route does not imply unattended completion, and vice
  versa. Each lane keeps its own profile and evidence root.
