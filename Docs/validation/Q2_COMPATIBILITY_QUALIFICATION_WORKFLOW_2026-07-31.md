# Q2 compatibility qualification workflow

Date (UTC): 2026-07-31

## Why

`Q2` is still the remaining compatibility gate with no end-to-end evidence yet. This
document introduces a deterministic local plan and evidence skeleton so the next
qualified VM/physical execution can be repeatable and fully auditable.

The workflow is driven by:

- [`Scripts/run-q2-compatibility-workflow.sh`](../Scripts/run-q2-compatibility-workflow.sh)
- this matrix and evidence-contract document
- existing phase-0 capture tooling: [`Scripts/run-phase0-evidence.sh`](../Scripts/run-phase0-evidence.sh)

## Q2 matrix target set

| Track | Capability | Firmware/NIC | Qualified asset | Exact evidence expectation |
|---|---|---|---|---|
| Q2-Linux | Linux installer/live path | x86_64 UEFI (`e1000`/`e1000e`) + SeaBIOS path as needed | `ubuntu-24.04.4-desktop-amd64` | Menu or installer/live entrypoint evidence with cleanup trace |
| Q2-Windows | Windows path + deterministic SMB | x86_64 UEFI (`e1000e`) | `windows11-ltsc2024-en-us-amd64-26100.1742-f6b14814.iso` | WinPE + Setup intent reached + SMB mount ownership cleanup |
| Q2-SB | Secure Boot chain + Linux recovery path | OVMF Secure Boot enabled | exact signed chain candidate + Ubuntu secureboot bundle | EFI chain provenance + intended entrypoint proof + rollback evidence |

## Canonical evidence root format

Use one deterministic root per run:

`/Users/terry/Documents/PXE-Evidence/<YYYY-MM-DD>/q2-run-<run-id>/`

Inside each run root, create:

- `manifest.txt` from `run-q2-compatibility-workflow.sh preflight`
- `q2-matrix-template.csv` (also written by `preflight` and `plan` commands)
- `q2-completion-manifest.json` from `run-q2-compatibility-workflow.sh validate`
- one folder per track:
  - `q2-linux/`
  - `q2-windows/`
  - `q2-sb/`
- each track folder contains:
  - `track-manifest.txt` (from this plan and command context)
  - packet capture or `capture-start` logs
  - serial/console snapshots
  - service traces (dnsmasq/daemon/shared-state)

## Recommended commands

```sh
./Scripts/run-q2-compatibility-workflow.sh matrix <run-root>
./Scripts/run-q2-compatibility-workflow.sh preflight <run-root>
./Scripts/run-q2-compatibility-workflow.sh plan <run-root>
  ./Scripts/run-q2-compatibility-workflow.sh track Q2-Linux <run-root>/q2-linux
  ./Scripts/run-q2-compatibility-workflow.sh track Q2-Windows <run-root>/q2-windows
  ./Scripts/run-q2-compatibility-workflow.sh track Q2-SB <run-root>/q2-sb
  # or one-command:
  ./Scripts/run-q2-compatibility-workflow.sh all <run-root>
```

To confirm a completed run root is structurally complete before attaching manual execution artifacts:

```sh
./Scripts/run-q2-compatibility-workflow.sh validate <run-root>
```

Validation writes a machine-readable status manifest at:

```text
<run-root>/q2-completion-manifest.json
```

containing:

- `run_root`
- `status` (`complete` or `incomplete`)
- `required_paths` (expected files)
- `missing_paths` (any missing required files)

Use `--root <dir>` once and reuse the same root across commands when running in
non-interactive lanes:

```sh
./Scripts/run-q2-compatibility-workflow.sh --root /Users/terry/Documents/PXE-Evidence/2026-07-31/q2-run-$(date -u +%Y%m%dT%H%M%SZ) plan
./Scripts/run-q2-compatibility-workflow.sh --root /Users/terry/Documents/PXE-Evidence/2026-07-31/q2-run-$(date -u +%Y%m%dT%H%M%SZ) all
```

## Q2 execution order and evidence contract

1. **Q2-Linux**
   - Execute compatibility proof for the Linux track first.
   - Required: firmware matrix entrypoint evidence + media + route + process trace + cleanup.
   - Record at least one pre/post service snapshot.

2. **Q2-Windows**
   - Only proceed after Linux track evidence is retained.
   - Required: SMB mount ownership and cleanup trace, WinPE/Setup entrypoint path, and no helper artifact leak.
   - Validate that recipe media remains exact and no fallback to unsupported recipe path occurs.

3. **Q2-SB**
   - Only after compatible firmware path is available.
   - Required: signed chain provenance (first stage + shim + payload), policy evidence, chain/entrypoint trace, and safe rollback.

If any track fails:

- Keep app capability state as Action Required for that track.
- Do not mark `supportsLinuxQualified`/`supportsWindowsQualified` as proven.
- Attach failure root-cause logs and recovery proof before retry.

## Evidence contract per track

### Q2-Linux

- Q2-Linux preflight manifest
- Exact `boot-cfg` and `script` artifacts used for qualification
- `PXEStudio` evidence (service snapshot before/after run, interface state, listener state)
- pcap showing DHCP + TFTP/HTTP discovery + entrypoint path
- stop-and-cleanup artifacts showing helper/service quiescence

### Q2-Windows

- session-scoped share creation trace (`--mount-read-only` style intent)
- WinPE bootstrap markers (exact `install.bat`, `winpeshl.ini`, and wimboot destination layout)
- Setup entrypoint evidence with cleanup trace before helper detach
- no stale SMB ACLs / mounts post-run

### Q2-SB

- firmware/chain matrix used (model + secureboot flags + ROM/DB set)
- exact chain provenance artifact IDs and checksums
- secure-boot path transcript (`PXEStudio` and guest observations)
- chain fallback reason if activation fails
- recovery state and rollback trace after the attempt

## Non-goals for this lane

- This runbook does not claim to perform Q1 physical bridge validation.
- It does not change app claims by itself.
- It does not substitute for physical/clean-Mac external blockers already documented for `R0`.

## Current status

- Workflow scaffold added locally in this continuation lane.
- The actual Q2 evidence matrix still needs manual execution on the declared
  hardware/firmware test profile to close the gate.

## Follow-up references

- `Docs/MASTER_PLAN_PXE_STUDIO_2026-07-29.md` section 8 (Q0/Q1/Q2 matrix)
- `Docs/validation/S9_WINDOWS_ORCHESTRATION_2026-07-29.md`
- `Docs/validation/S10_SECURE_BOOT_CHAIN_2026-07-29.md`
- `Docs/validation/Q1_PHASE0_EVIDENCE_WORKFLOW_2026-07-30.md`
