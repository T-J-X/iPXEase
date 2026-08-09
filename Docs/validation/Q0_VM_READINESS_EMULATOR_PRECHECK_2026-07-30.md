# Q0 VM readiness pre-check (emulator-only)

Date (UTC): 2026-07-30T22:54:00Z (initial), 2026-07-30T22:52:00Z (script-runner),
2026-07-30T23:05:48Z (script-generated refresh), 2026-07-30T23:14:08Z (script-generated refresh),
2026-07-30T23:15:33Z (script-generated refresh), 2026-07-30T23:23:11Z (script-generated refresh),
2026-07-30T23:26:22Z (script-generated refresh),
2026-07-30T23:33:54Z (script-generated refresh), 2026-07-30T23:37:21Z (script-generated refresh), 2026-07-30T23:43:12Z (script-generated refresh),
2026-07-31T00:39:36Z (scripted local Ubuntu ISO boot smoke run), 2026-07-30T23:40:33Z (OVMF ISO smoke run),
2026-07-30T23:50:20Z (scripted q0-vm-readiness refresh), 2026-07-30T23:52:01Z (scripted q0-vm-readiness refresh with --iso-smoke),
2026-07-31T00:08:16Z (scripted q0-vm-readiness refresh with --no-vmnet --iso-smoke)
2026-07-31T00:06:59Z (scripted q0-vm-readiness refresh, --no-vmnet)
2026-07-31T00:16:33Z (scripted q0-vm-readiness refresh, --iso-smoke), 2026-07-31T00:19:33Z (scripted q0-vm-readiness refresh, --no-vmnet --iso-smoke), 2026-07-31T00:22:41Z (scripted q0-vm-readiness refresh, --iso-smoke with vmnet probe enabled), 2026-07-31T00:26:21Z (scripted q0-vm-readiness refresh, --iso-smoke with vmnet probe disabled)
Task: complete local VM-path smoke checks for Q0 prerequisites.

## Evidence root

`/Users/terry/Documents/PXE-Evidence/2026-07-30/q0-vm-readiness-from-tmp` (initial hand-run)  
`/Users/terry/Documents/PXE-Evidence/2026-07-30/q0-vm-readiness-script-run` (script-generated)
`/Users/terry/Documents/PXE-Evidence/2026-07-30/q0-vm-readiness-script-run-2` (script-generated)
`/Users/terry/Documents/PXE-Evidence/2026-07-30/q0-vm-readiness-defaultrun` (script-generated)
`/Users/terry/Documents/PXE-Evidence/2026-07-30/q0-vm-readiness-20260730T230548Z`
`/Users/terry/Documents/PXE-Evidence/2026-07-30/q0-vm-readiness-20260730T231408Z`
`/Users/terry/Documents/PXE-Evidence/2026-07-30/q0-vm-readiness-20260730T231533Z`
`/Users/terry/Documents/PXE-Evidence/2026-07-30/q0-vm-readiness-20260730T232311Z`
`/Users/terry/Documents/PXE-Evidence/2026-07-30/q0-vm-readiness-20260730T232610Z`
`/Users/terry/Documents/PXE-Evidence/2026-07-30/q0-vm-readiness-20260730T233354Z`
`/Users/terry/Documents/PXE-Evidence/2026-07-30/q0-vm-readiness-20260730T233721Z`
`/Users/terry/Documents/PXE-Evidence/2026-07-30/q0-vm-readiness-20260730T234312Z`
`/Users/terry/Documents/PXE-Evidence/2026-07-30/q0-vm-readiness-20260730T235020Z` (scripted refresh)
`/Users/terry/Documents/PXE-Evidence/2026-07-30/q0-vm-readiness-20260730T235201Z` (latest scripted refresh with `--iso-smoke`)
`/Users/terry/Documents/PXE-Evidence/2026-07-31/q0-ubuntu-iso-smoke-20260731T` (local ISO boot smoke run)
`/Users/terry/Documents/PXE-Evidence/2026-07-31/q0-uvm-iso-smoke-20260731T` (OVMF + ISO CD/DVD smoke run)
`/Users/terry/Documents/PXE-Evidence/2026-07-31/q0-vm-readiness-20260731T000659Z` (latest scripted refresh, `--no-vmnet`; SeaBIOS/OVMF user-net dry-run logs captured)
`/Users/terry/Documents/PXE-Evidence/2026-07-31/q0-vm-readiness-20260731T000816Z` (`--no-vmnet --iso-smoke`; SeaBIOS GRUB menu and OVMF user-net ISO mapping logs)
`/Users/terry/Documents/PXE-Evidence/2026-07-31/q0-vm-readiness-20260731T001633Z` (`--iso-smoke`; confirms vmnet permission boundary while keeping SeaBIOS/OVMF ISO smoke probes alive)
`/Users/terry/Documents/PXE-Evidence/2026-07-31/q0-vm-readiness-20260731T001933Z` (`--no-vmnet --iso-smoke`; SeaBIOS iPXE and OVMF EFI-shell/FS0 evidence preserved under pre-boot path)
`/Users/terry/Documents/PXE-Evidence/2026-07-31/q0-vm-readiness-20260731T002241Z` (`--iso-smoke`; vmnet attempt included and again blocked by privilege boundary, with SeaBIOS/OVMF user-net ISO smoke preserved)
`/Users/terry/Documents/PXE-Evidence/2026-07-31/q0-vm-readiness-20260731T002621Z` (`--no-vmnet --iso-smoke`; SeaBIOS/OVMF firmware-path and Ubuntu ISO smoke logs captured in non-privileged lane)

(`Scripts/run-q0-vm-readiness.sh` creates new timestamped folders with the same file
format.)

The current-tree refresh is retained at
`/Users/terry/Documents/PXE-Evidence/2026-08-09/q0-vm-readiness-20260809T124542Z`.
It recorded QEMU 11.0.3, the active `en7` interface, the exact Ubuntu ISO hash
`3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e`, and
available OVMF firmware. SeaBIOS user-net reached iPXE; the ISO smoke reached
the Ubuntu GRUB selector. OVMF reached its EFI shell with the ISO exposed as
`FS0:` after the non-interactive DVD boot entry returned `Not Found`. This was
an emulator/user-network refresh only, with no PXEase service or PXEase client
data-plane evidence.

## Evidence files checked

- `manifest.txt`
- `logs/qemu-vmnet-bridged-e1000-en7.log`
- `logs/qemu-seabios-usernet-e1000-en7.log`
- `logs/qemu-ovmf-e1000e-usernet-en7.log`
- `logs/qemu-seabios-usernet-e1000-en7-iso.log`
- `logs/qemu-ovmf-e1000e-usernet-en7-iso.log`

## Probe results (ground truth)

- `QEMU emulator version`: `11.0.3`
- `en7` is present and has IPv4 `192.168.68.107/24`.
- Ubuntu official ISO hash currently matches expected (`3a4c9877...`).
- OVMF files (`edk2-i386-code.fd`, `edk2-i386-vars.fd`) are present under
  `/opt/homebrew/share/qemu/`.

### Q0 network backend probe

`vmnet-bridged` launch with `-netdev vmnet-bridged,id=net0,ifname=en7` fails in this environment:

> `cannot create vmnet interface: general failure (possibly not enough privileges)`

This is an external permission boundary, not a command/path typo.

A follow-on run at `23:33:54Z` reproduced the same permission boundary and also confirmed
the SeaBIOS and OVMF command families still reach expected emulator-level boot stages when
running under user networking. A further refresh at `23:37:21Z` confirmed the same bridge
permission boundary and again reached the SeaBIOS/OVMF user-net pre-boot conditions.

An additional local smoke run at `00:39:36Z` on `07/31/2026` mounted the verified Ubuntu
24.04.4 ISO directly as CD/DVD (`-boot d -cdrom`) under user networking and confirmed the
SeaBIOS/iPXE handoff followed by GRUB menu rendering in the emulator output, including
entrypoint to the default "Try or Install Ubuntu" selector.

A follow-on run at `23:40:33Z` on `07/30/2026` executed `qemu-system-x86_64` with
OVMF UEFI firmware, mapped the same Ubuntu ISO as CD/DVD media via `-boot d -cdrom`, and
confirmed that user-net boot reaches the UEFI shell with the DVD mapped as `FS0:`. The log
shows `BdsDxe` returning `Not Found` for DVD boot option `Boot0001`, then a fallback to EFI
Internal Shell before timeout, so ISO auto-boot was not observed in this non-interactive run.

A follow-on scripted refresh at `23:43:12Z` used `run-q0-vm-readiness.sh` and again confirmed:

- `vmnet-bridged` permission boundary persists;
- SeaBIOS `iPXE` user-net run still reaches expected pre-boot firmware path with no mounted
  installer media and no bootable device from the default user-net configuration;
- OVMF user-net run again reaches EFI shell and returns timeout/interrupt on
  `Ctrl-B` prompt, matching prior command-path viability in this environment.

A follow-on scripted run at `23:52:01Z` used `run-q0-vm-readiness.sh --iso-smoke` and added
paired SeaBIOS + OVMF CD/DVD smoke probes using `-boot d -cdrom` against the Ubuntu ISO,
writing both iso-specific logs and preserving prior SeaBIOS/OVMF user-net pre-boot checks.

A follow-on scripted run at `00:08:16Z` used `run-q0-vm-readiness.sh --no-vmnet --iso-smoke` and added:

- SeaBIOS user-net ISO dry-run reached iPXE boot path and presented the GRUB menu (`Try or Install Ubuntu`) within the timeout window.
- OVMF user-net ISO dry-run reached EFI interactive shell and exposed the DVD as `FS0:` in mapping, with `Boot0001` not found and fallback to internal shell.
- The new bundle at `/Users/terry/Documents/PXE-Evidence/2026-07-31/q0-vm-readiness-20260731T000816Z` includes `manifest.txt`, SeaBIOS+OVMF ISO logs, and helper metadata.

A follow-on scripted run at `00:06:59Z` used `run-q0-vm-readiness.sh --no-vmnet` and captured:

- SeaBIOS user-net dry-run with `iPXE` startup and expected no-bootable-device exit path.
- OVMF user-net dry-run with EFI shell entry and media not-auto-booted within timeout.
- The new bundle at `/Users/terry/Documents/PXE-Evidence/2026-07-31/q0-vm-readiness-20260731T000659Z` with `manifest.txt`, `logs/qemu-seabios-usernet-e1000-en7.log`, and `logs/qemu-ovmf-e1000e-usernet-en7.log` for reuse before authorization-dependent vmnet testing.

A follow-on scripted run at `00:16:33Z` used `run-q0-vm-readiness.sh --iso-smoke` and added:

- `vmnet-bridged` probe still fails with permission boundary:
  `cannot create vmnet interface: general failure (possibly not enough privileges)`.
- SeaBIOS user-net ISO smoke reached iPXE and rendered GRUB menu flow (`Try or Install Ubuntu`) within timeout.
- OVMF user-net ISO smoke reached EFI shell with `FS0:` mapping and `Boot0001` not found fallback to internal shell.
- New bundle path: `/Users/terry/Documents/PXE-Evidence/2026-07-31/q0-vm-readiness-20260731T001633Z`.

A follow-on scripted run at `00:19:33Z` used `run-q0-vm-readiness.sh --no-vmnet --iso-smoke` and added:

- SeaBIOS user-net dry-run retained expected iPXE boot sequence, with GRUB menu render and DVD boot timeout behavior in this environment.
- OVMF user-net dry-run reached EFI interactive shell with `FS0:` mapping and fallback behavior.
- New bundle path: `/Users/terry/Documents/PXE-Evidence/2026-07-31/q0-vm-readiness-20260731T001933Z`.

A follow-on scripted run at `00:22:41Z` used `run-q0-vm-readiness.sh --iso-smoke` and added:

- `vmnet-bridged` again failed with the privilege boundary (`cannot create vmnet interface`).
- SeaBIOS user-net ISO smoke retained `iPXE` + GRUB flow.
- OVMF user-net ISO smoke retained `FS0:` mapping and EFI shell fallback behavior.
- New bundle path: `/Users/terry/Documents/PXE-Evidence/2026-07-31/q0-vm-readiness-20260731T002241Z`.

A follow-on scripted run at `00:26:21Z` used `run-q0-vm-readiness.sh --no-vmnet --iso-smoke` and added:

- `vmnet-bridged` probe was intentionally skipped.
- SeaBIOS user-net ISO smoke retained `iPXE` and GRUB menu flow (`Try or Install Ubuntu`).
- OVMF user-net ISO smoke again reached EFI interactive shell with `FS0:` mapping and `Boot0001` not found fallback.
- New bundle path: `/Users/terry/Documents/PXE-Evidence/2026-07-31/q0-vm-readiness-20260731T002621Z`.

### Q0 emulator-path probes

- SeaBIOS + `e1000` with user networking reaches iPXE and exits in expected pre-boot path (no normal boot media, no menu asset yet), confirming command-level viability.
- OVMF + `e1000e` with user networking + ISO CD/DVD reaches UEFI shell with media mapped as `FS0:`, confirming firmware boot plumbing and media exposure in this environment.

## Next action for completion

1. Run `Scripts/run-q0-vm-readiness.sh` from an authorized environment that can
   start vmnet devices.
   - For reproducibility and to include ISO smoke logs, use:
     `./Scripts/run-q0-vm-readiness.sh --iso-smoke`.
2. Once bridge creation succeeds, proceed with the full PHASE0 physical/VM capture
   chain and record menu/kernel/initrd/source evidence for Q0-C.

## Current checkpoint refresh — `ee36633` (2026-08-09)

The exact Ubuntu 24.04.4 desktop ISO was re-fetched to the configured path after
the local copy was absent and verified against the Ubuntu-published digest:

```text
path: /Users/terry/Documents/ISOS/ubuntu-24.04.4-desktop-amd64.iso
bytes: 6655619072
sha256: 3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e
```

Two bounded `--no-vmnet --iso-smoke` runs were retained for the current
checkpoint:

- `/Users/terry/Documents/PXE-Evidence/2026-08-09/q0-vm-readiness-ubuntu244-20260809T2003Z`
  (8-second firmware probes, 12-second ISO probes).
- `/Users/terry/Documents/PXE-Evidence/2026-08-09/q0-vm-readiness-ubuntu244-long-20260809T2005Z`
  (5-second firmware probes, 30-second ISO probes).

The SeaBIOS ISO path reached iPXE, configured user-net `10.0.2.15`, and
rendered the Ubuntu GRUB selector. OVMF exposed the CD filesystem as `FS0:` but
returned `Boot0001 ... Not Found` and fell back to its EFI shell before the
bounded timeout. These are firmware/media handoff observations only: no
PXEase listener, PXEase menu, installer/live entrypoint, guest marker, or
cleanup result was exercised. vmnet bridging, Q0 data-plane capture, Q1/Q2,
and physical ASUS boot therefore remain open.
