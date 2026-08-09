# Ubuntu unattended NoCloud VM preflight — 2026-08-09

This record covers an isolated local VM experiment for the Ubuntu unattended
adapter. It is deliberately not a PXEase Q0/Q1 qualification record: the
guest was booted directly from retained Ubuntu media with a temporary host
HTTP server, not through PXEase's ProxyDHCP, TFTP, iPXE menu, or published
generation.

## Input and isolation

- Media: Ubuntu 24.04.4 Desktop amd64 ISO.
- ISO SHA-256: `3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e`.
- Guest disk: a newly created 40 GiB qcow2 under the ignored `.build/vm/`
  validation area; no host disk was attached to the guest.
- Network: QEMU user networking only; the guest fetched NoCloud data from the
  temporary host HTTP endpoint at `10.0.2.2:3003`.
- Configuration files were kept out of source control. Their retained hashes
  are recorded here without copying configuration bytes or credentials into
  this document:
  - `meta-data` SHA-256: `29bbd8c3aa4c87003bc9555792215e123cf2c2c2a0adf3818bd40d0f8d319236`
  - `user-data` SHA-256: `5e7dcb43c2f67aa2c33579327688e7b3cce1b1789f988a024ac190212135cf18`

## Observed result

The guest fetched both `meta-data` and `user-data`, proving that the
documented NoCloud transport and kernel datasource arguments reached the
isolated guest. The serial log then remained in the Ubuntu Desktop live
environment and showed an Ubuntu login prompt; it did not produce the
configured `/var/lib/pxease/qualification-marker` or a verified post-install
reboot during this checkpoint. After the live run was stopped cleanly, the
resulting qcow2 was booted disk-only in a second isolated check. SeaBIOS
reached “Booting from Hard Disk...” but no guest boot or marker followed. The
guest therefore does not prove an unattended installation, installer
entrypoint, PXE data plane, or recovery path.

Retained local evidence:

- `.build/vm/ubuntu-autoinstall-q1-20260809/serial.log`
- `.build/vm/ubuntu-autoinstall-q1-20260809/meta-data`
- `.build/vm/ubuntu-autoinstall-q1-20260809/user-data` (private; never log or
  commit its credentials)
- `.build/vm/ubuntu-autoinstall-q1-20260809/ubuntu.qcow2` (ignored transient
  guest disk)

As a follow-up smoke check, the retained ISO was booted directly with QEMU
user networking and no host disk. The arm64 host reached the Ubuntu 24.04.4
GRUB menu (`Try or Install Ubuntu`) from the ISO; after the bounded 35-second
serial run no guest login, installer completion marker, NoCloud marker, or
reboot was observed. QEMU was then interrupted cleanly. This confirms only
that the ISO handoff reaches firmware/GRUB, not an installed guest or PXEase
data-plane path.

Follow-up evidence:

- `.build/validation/ubuntu-vm-smoke-20260809/manifest.txt`
- `.build/validation/ubuntu-vm-smoke-20260809/serial.log`

## Bounded Q0 firmware/ISO readiness rerun

At the current source checkpoint `e1678f172b5c7b3021a2e1617edefe486b2ab015`,
the read-only `Scripts/run-q0-vm-readiness.sh --no-vmnet --iso-smoke` probe
was rerun with 12-second firmware dry-runs and 20-second ISO smoke runs.
The retained bundle is:

- `/Users/terry/Documents/PXE-Evidence/2026-08-09/q0-vm-readiness-local-final/`
- matching wrapper log: `.build/validation/q0-vm-readiness-local-final.log`

SeaBIOS reached iPXE and the Ubuntu ISO reached the GRUB `Try or Install
Ubuntu` menu. OVMF reached its EFI shell and exposed the CD-ROM mapping, but
did not produce a retained Ubuntu boot entry during the bounded run. All four
processes were interrupted by the probe timeout and stopped cleanly. This is
firmware/media readiness evidence only; it contains no PXEase ProxyDHCP/TFTP
menu delivery, packet capture, guest installer marker, reboot, or qualification
verdict.

A separate default-probe run also attempted the vmnet-bridged `en7` path. QEMU
reported `cannot create vmnet interface: general failure (possibly not enough
privileges)` and exited 1; the user-network SeaBIOS/OVMF dry-runs then stopped
at their bounded timeouts. The retained bridge-attempt bundle is
`/Users/terry/Documents/PXE-Evidence/2026-08-09/q0-vmnet-attempt-final/`.
This confirms the current host privilege boundary and does not count as a
bridged PXE run.

## Shipping disposition

Ubuntu automated publication remains disabled. The production menu continues
to require retained Q0/Q1 evidence bound to the exact image, recipe assets,
firmware path, declared installer/live entrypoint, and cleanup result. This
experiment is useful adapter transport evidence only; it does not unlock the
Interactive/Unattended choice or advance the Ubuntu client-publication gate.
