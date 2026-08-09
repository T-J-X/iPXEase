# Current arm64 canonical gate — 2026-08-09

This is the verification record for the synchronized checkpoint
`8b80a1b` (the source checkpoint behind later documentation-only commits). It
is a local source/build gate, not PXE client qualification.

## Canonical source gate

Command:

```sh
DEVELOPER_DIR=/Applications/Xcode-27-beta-3.app/Contents/Developer \
  ARCHS=arm64 ./Scripts/check.sh
```

Retained log: `.build/validation/check-import-rebase.log` (local, ignored).

Result: exit 0. The serial SwiftPM products passed 19 + 167 + 369 + 77 =
632 tests. The same run completed the generated Xcode arm64 Debug build,
production-artifact fixture guard, and Q2 workflow structural smoke. The Q2
result validates only the required workflow files and paths; it does not prove
Windows Setup, Secure Boot, a client menu, or a physical boot.

## Non-privileged Q0 emulator probe

The exact Ubuntu 24.04.4 desktop ISO was used with
`Scripts/run-q0-vm-readiness.sh --iso-smoke --no-vmnet` and short bounded
timeouts. The probe was stopped cleanly and retained under
`.build/q0-current-02d32c9/` (local, ignored):

- SeaBIOS user-net reached iPXE firmware and the ISO smoke reached the Ubuntu
  boot menu. No PXEase server, PXE menu, installer marker, or reboot was
  present in this isolated user-net run.
- OVMF user-net reached the UEFI shell. The ISO smoke reported the firmware
  DVD boot entry as not found and then entered the internal shell; no PXEase
  menu or guest marker was observed.
- The bridged vmnet and packet-capture/physical paths were not attempted by
  this non-privileged probe.

This is emulator readiness evidence only. Q0/Q1/Q2, bridged data-plane,
unattended-install, Secure Boot, and physical ASUS-client evidence remain open.
