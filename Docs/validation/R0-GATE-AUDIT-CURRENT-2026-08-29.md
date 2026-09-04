# R0 current gate audit — 2026-08-29

**Current scope authority:** `R0_EXECUTION_SCOPE_2026-08-29-v5.md`
**Detailed Q1/Q2 record:** `../PXEASE_R0_Q1_Q2_COMPLETION_2026-08-29.md`
**Status:** Q1 `PASS`; Q2 attended `PASS`; Q2 unattended `PASS`; Pass 10/S35 `PASS`; R0 `OPEN`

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

## Installed post-Q2 hardening baseline

Build 97 is the installed post-Q2 source/tooling baseline. It does not replace
Build 95's attended or unattended live evidence and does not reopen Q2. Its
exact source commit is
`ea59617430ae392c22ecef9e7f3f249de5b08a5c`; its immutable package is
`PXEStudio-local-helper-0.1.0-97-20260829T150437Z.pkg`, SHA-256
`c5639bffbc3852285bfbeb268286732db4e02d218785b5c1ca974a1cb4ae33c5`.

The completed post-pass work includes:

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
- correct runner-only snapshot composition, so the app no longer asks the
  runner surface for unsupported catalog metadata or service-event commands;
- current-layout data-root detection and transactional migration rollback, so
  an initialized `Library/catalog.sqlite3` plus `State` root is not mistaken
  for legacy data.

The exact Swift 6.4/Xcode 27 beta 6 qualification passed 968 tests plus one
known expected macOS-beta mini-TFTP issue, with zero failed or skipped tests.
The whole package independently passed payload, script, architecture, code-sign,
peer-pair, permission, and receipt checks. The installed offline app then ran
for more than 15 minutes with 2 images, 7 profiles, no QEMU or TCP 445
listener, and zero `migrateDataRoot`, `listCatalogMetadata`,
`listServiceEvents`, or `runnerOnly` errors.

Build 97 evidence:

- `/Users/terry/Documents/PXE-Evidence/2026-08-29/build97-swift64-ea59617-20260829T150037Z/`
- `/Users/terry/Documents/PXE-Evidence/2026-08-29/build97-package-ea59617-20260829T150424Z/`
- `/Users/terry/Documents/PXE-Evidence/2026-08-29/build97-installed-smoke-ea59617-20260829T151242Z/`

This is package/install/offline-startup evidence, not a second Windows client
qualification and not the final R0 release candidate. Later passes must qualify
their own affected live dimensions. Public deprecated compatibility shims
remain where deleting them would break source compatibility; unused production
call sites are removed.

## Subsequent Pass 10 checkpoint — 2026-09-02

Build 116 now provides the fresh installed protected-SMB replacement result for
the exact Pass 10 candidate. The unattended Windows transaction reached first
logon, serial evidence showed the post-install Windows Boot Manager path, and
QEMU/TPM/SMB transaction cleanup completed `PASS` with no remaining
transaction-owned processes, listeners, verification mounts, or new SMB role
accounts. The complete record is [`PASS10_RESULT_2026-09-02.md`](PASS10_RESULT_2026-09-02.md).

This closes the fresh Q2/SMB replacement lane.

## Pass 10 / S35 final closeout — 2026-09-04

The separate installed lifecycle campaign is now also `PASS`, closing CP10 for
the same exact Build 116 candidate. Direct observations include exact package
and installed-byte equality, non-root denial, root installation identity,
post-reboot runner persistence, cold authenticated readiness, two complete
preflight/Start/Online/Image Library/Stop cycles, both supported Quit paths,
clean stopped-state persistence and 238 focused tests. Destructive lifecycle
rows use a separately labelled, byte-for-byte component-equivalence inheritance
from the retained Build 103 matrix; they are not misreported as direct Build
116 tamper/uninstall runs.

The complete disposition is
[`PASS10_S35_FINAL_2026-09-04.md`](PASS10_S35_FINAL_2026-09-04.md). Pass 11 is
the next active gate for the accepted installed candidate.

## Forward gate ledger

| Route | State | Required next evidence |
| --- | --- | --- |
| Pass 08 admission/recipe/Secure Boot/Gemma | Open | Exact multi-family/profile qualification authority, signed trust chain, and advisory-vs-authority proof |
| Pass 09 physical IPv4 | Open | Representative real-PC network boot/install outcome |
| Pass 10 lifecycle/S35 | **PASS / CLOSED** | Exact Build 116 result and final S35 matrix retained; continue with Pass 11 |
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
