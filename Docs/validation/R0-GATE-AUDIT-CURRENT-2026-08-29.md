# R0 current gate audit — 2026-08-29

**Current scope authority:** `R0_EXECUTION_SCOPE_2026-08-29-v5.md`
**Detailed Q1/Q2 record:** `../PXEASE_R0_Q1_Q2_COMPLETION_2026-08-29.md`
**Status:** Q1 `PASS`; Q2 attended `PASS`; Q2 unattended `PASS`; R0 `OPEN`

This current audit replaces the August 12/13 document as the active status
entry point. The earlier 1,000-plus-line audit remains historical evidence; its
old Stage 4/Pass 06 routing must not drive new work.

## Closed or accepted gates

### Q1 Linux

- Attended UEFI PXE, installer, local-disk reboot: `PASS`.
- Unattended product-published NoCloud route, automatic install, local-disk
  first boot, both guest markers, and cleanup: `PASS`.
- The retained post-run Python/QMP harness error is separately classified and
  read-only repaired. It is not hidden and does not relabel the guest result.

### Pass 07 / Q2 Windows protected SMB

- Immutable Build 95 package SHA-256:
  `48e33a588797dcd2b7e4dfabc9d52e08570139695f516e5ad919c3bba19b8899`.
- Exact Windows image: `B6F0B93D-374A-4E28-B4AF-5C02B5B1B49B`, ISO SHA-256
  `4f59662a96fc1da48c1b415d6c369d08af55ddd64e8f1c84e0166d9e50405d7a`,
  index 2 / `IoTEnterpriseS`.
- WinPE validated the protected source and local media binding. Windows Setup
  consumed `install.wim` from authenticated UNC and its media layout from the
  attached read-only local ISO.
- Installation passed the historical 5% / `0x8007003A` boundary, completed
  OOBE, reached the Administrator desktop, and shut down.
- Serial recorded one PXE boot and subsequent Windows Boot Manager local-disk
  starts; runtime health and exact cleanup passed.
- App evidence showed the protected share/lease, TCP 445, credential broker,
  active generation, and signed/encrypted read-only SMB3 verification as live.

Authoritative root:
`/Users/terry/Documents/PXE-Evidence/2026-08-29/pass07-windows-controlled-diagnostic-smb-build95-20260829T091817Z/`.

The unattended profile then completed its answer-file installation and first
logon without guest input, reached the usable Administrator desktop, and
recorded one iPXE start followed by two local Windows Boot Manager starts. Its
retained clean desktop screenshot is hash-bound in the detailed completion
record. Runtime protected-SMB health stayed `PASS` through the final observation.

Build 95 had no post-proof shutdown command. After the unattended route had
finished and the desktop had been observed, the operator selected Windows
shutdown. QEMU exited with status `0`; `cleanup.txt` records transaction,
TPM, SMB-state restoration, process/listener, and verification-mount cleanup
`PASS`; `post-stop-topology.txt` records `result: PASS`.

Unattended authoritative root:
`/Users/terry/Documents/PXE-Evidence/2026-08-29/pass07-windows-unattended-smb-build95-20260829T110140Z/`.

Pass 07/Q2 is closed. Current tooling adds a capture-only delayed shutdown and
fail-closed guest-exit contract so later unattended lanes close without the
post-success operator shutdown.

## Source cleanup candidate

An isolated candidate is modernizing the current Swift/Xcode/Rust code without
altering the installed Build 95 transaction. Its focused work includes:

- descriptor-anchored `pread` HTTP streaming in place of legacy NIO file APIs,
  preserving the validated descriptor and avoiding a path reopen;
- typed `protectedWindowsSMBReady` evidence and UI presentation that separates
  SMB readiness from HTTP-only throughput telemetry;
- modern SwiftUI `Tab`, `dropDestination`, overlay/background syntax;
- removal of no-op/dead presentation code and obsolete diagnostic wording;
- expanded range/chunk/HEAD, health-negative, and runner-binding regression
  coverage;
- an opt-in install-lane guest/QEMU exit contract that cleans up first and then
  fails a runtime-bound timeout instead of allowing it to resemble success;
- Rust formatting, clippy, and tests.

This candidate is not release-qualified until full regression, immutable package
build/install, attended repeat, unattended repeat, and cleanup all pass in that
order. Public deprecated compatibility shims remain where deleting them would
break source compatibility; unused production call sites are removed.

## Open gates

| Route | State | Required next evidence |
| --- | --- | --- |
| Pass 08 admission/recipe/Secure Boot/Gemma | Open | Exact multi-family/profile qualification authority, signed trust chain, and advisory-vs-authority proof |
| Pass 09 physical IPv4 | Open | Representative real-PC network boot/install outcome |
| Pass 10 lifecycle/S35 | Open | Final installed candidate helper/app lifecycle matrix |
| Pass 11 UI/accessibility | Open | Complete installed visual, keyboard, VoiceOver, motion and frame matrix |
| Pass 12 runtime/performance | Open | Condition-based startup refactor and measured safety/performance result |
| Pass 13 current tip | Open | Clean exact-tip full gate |
| Pass 14 frozen candidate | Open | Immutable package/install qualification |
| Pass 15 S39 soak | Open | Uninterrupted 24-hour retained result |
| Pass 16 final audit | Open | S40-S44, fresh clone, Section 19.1, claims, cleanup and freeze |

## Current limitations and claims boundary

- Q1/Q2 VM success is not physical-client, Secure Boot, broad driver, broad
  distro, legacy BIOS, ARM, or public distribution evidence.
- The network-throughput graph measures HTTP boot assets; it does not meter
  native SMB 445 traffic.
- The current server-start path takes roughly 146 seconds after preflight,
  dominated by a fixed 90-second SMB stabilization hold. This is accepted for
  the frozen Q2 transaction and is explicit Pass 12 refactor work.
- The final R0 status remains `OPEN` until the complete named gate catalogue and
  Section 19.1 are reconciled against the frozen candidate.
