# Q0 VM readiness smoke — `cad9ca2` — 2026-08-10

Command:

```sh
./Scripts/run-q0-vm-readiness.sh --no-vmnet --iso-smoke \
  --seabios-timeout 10 --ovmf-timeout 10 --smoke-timeout 12
```

The probe used QEMU 11.0.3, the active wired interface `en7`, and the exact
Ubuntu 24.04.4 Desktop ISO (SHA-256
`3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e`,
6,655,619,072 bytes). The source hash recorded in the evidence manifest is
`cad9ca2ba25bf43918f00740f39c5c8c9c956d1e`.

## Observed

- SeaBIOS user-net ISO smoke reached iPXE and the Ubuntu GRUB “Try or Install
  Ubuntu” menu before the bounded timeout.
- The UEFI user-net ISO smoke could not find the virtual DVD and entered the
  OVMF internal shell.
- The network-only SeaBIOS probe reached iPXE but had no PXEase HTTP menu
  source, as expected without a running PXEase data plane.

Evidence logs are retained in:
`/Users/terry/Documents/PXE-Evidence/2026-08-10/q0-vm-readiness-20260810T010515Z/`
and the wrapper log is
`.build/validation/q0-current-3c7ff12-20260810.log`.

This is firmware/ISO transport smoke only. No PXEase client menu, guest
marker, reboot, installer entrypoint, Q0/Q1/Q2 qualification, bridged packet
capture, physical boot, unattended completion, or Secure Boot acceptance is
claimed.
