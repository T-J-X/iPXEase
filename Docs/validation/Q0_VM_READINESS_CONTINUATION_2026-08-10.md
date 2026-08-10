# Q0 VM readiness continuation — 2026-08-10

This is a bounded, user-net QEMU readiness probe from synchronized checkpoint
`cc990b0`. It is transport and firmware smoke evidence only; it is not PXEase
Q0/Q1/Q2 client qualification, unattended-install evidence, or physical PXE
evidence.

## Command and retained evidence

```sh
export PXE_Q0_EVIDENCE_ROOT=/Users/terry/Documents/PXE-Evidence/2026-08-10/q0-vm-readiness-continuation-cc990b0
export PXE_Q0_TIMEOUT_VMNET=6 PXE_Q0_TIMEOUT_SEABIOS=12
export PXE_Q0_TIMEOUT_OVMF=12 PXE_Q0_TIMEOUT_ISO_SMOKE=20
./Scripts/run-q0-vm-readiness.sh --iso-smoke --no-vmnet
```

Evidence root:
`/Users/terry/Documents/PXE-Evidence/2026-08-10/q0-vm-readiness-continuation-cc990b0`

The probe used the exact Ubuntu 24.04.4 desktop ISO recorded in the manifest:
6,655,619,072 bytes, SHA-256
`3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e`.

## Observed boundary

- SeaBIOS user-net reached the bundled iPXE ROM, then timed out after reporting
  no boot target. The ISO smoke path reached the Ubuntu GRUB menu.
- OVMF user-net reached its internal UEFI shell. Its ISO smoke path reported
  that the virtual DVD was not found and also entered the shell.
- Every QEMU process was bounded and interrupted by the script; no guest marker,
  reboot, PXEase HTTP/iPXE menu, installer/live entrypoint, or cleanup result
  was observed.
- `--no-vmnet` intentionally skipped the bridged probe. No physical client or
  packet capture was used.

The retained logs, manifest, and next-actions record are under the evidence
root. A real PXEase data-plane run on the declared interface is still required
before any Q0 claim.
