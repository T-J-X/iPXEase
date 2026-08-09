# Q0 VM readiness probe — 2026-08-10

The read-only user-net probe was run from synchronized checkout
`b822002c9792803d2efc483532a6d71b4d71462f` with QEMU 11.0.3 and the exact
Ubuntu 24.04.4 desktop ISO.

- Evidence root: `/Users/terry/Documents/PXE-Evidence/2026-08-10/q0-vm-readiness-current-aacb4ed`
- Retained wrapper log: `.build/validation/q0-vm-readiness-current-aacb4ed-20260810.log`
- ISO bytes: `6,655,619,072`
- ISO SHA-256: `3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e`
- Interface observed: active `en7`, `192.168.68.107/24`
- vmnet bridge probe: intentionally skipped; no privilege or physical-network
  result is claimed.

The SeaBIOS user-net probes reached iPXE firmware; the ISO smoke reached the
Ubuntu GRUB menu. The OVMF user-net probes entered the UEFI shell; the ISO
smoke reported that the configured virtual DVD was not found. Every probe was
cleanly interrupted at its bounded timeout. No PXEase listener, iPXE menu,
guest installer/live marker, reboot, or client Q0/Q1 verdict was observed.

This advances emulator readiness only. It is not PXE data-plane qualification,
Ubuntu unattended-install evidence, Secure Boot evidence, or physical ASUS
acceptance. The retained result remains transport/firmware smoke, with the
bridged capture and real PXEase service path still open.
