# Q1 phase-0 evidence workflow

Date (UTC): 2026-07-30

## Why

This document captures a reusable evidence workflow for the next phase (`Q1`) execution:

- baseline preflight snapshot,
- optional packet capture around manual PXE boot steps,
- and post-action snapshots that align with Q0/Q1 evidence expectations.

The workflow is driven by a new helper script:

- [`Scripts/run-phase0-evidence.sh`](../Scripts/run-phase0-evidence.sh)

## Script modes

```sh
./Scripts/run-phase0-evidence.sh [options] preflight [evidence_root]
./Scripts/run-phase0-evidence.sh [options] snapshot <label> [evidence_root]
./Scripts/run-phase0-evidence.sh [options] capture-start [evidence_root]
./Scripts/run-phase0-evidence.sh [options] capture-stop [evidence_root]
./Scripts/run-phase0-evidence.sh [options] full [evidence_root]
```

Supported options:

- `--interface <name>` (default `en7`)
- `--capture-name <name>` (default `phase0-en7`)
- `--root <dir>` to force evidence destination
- `--no-sudo` when running tcpdump without privileged capture (useful for dry-run evidence collection)

When run in an interactive terminal with normal sudo access (omit `--no-sudo`), the
script still records readiness explicitly. If sudo is denied or packet-capture access
is blocked, capture output will show `capture-ready: false` and `capture-start-failed`.

You can pass `--root` before the subcommand as a shorthand if you want to avoid
repeating the same root path per subcommand.

## Recommended flow (non-authority environment)

```sh
./Scripts/run-phase0-evidence.sh preflight /Users/terry/Documents/PXE-Evidence/2026-07-30/phase0-run-01
./Scripts/run-phase0-evidence.sh capture-start /Users/terry/Documents/PXE-Evidence/2026-07-30/phase0-run-01
./Scripts/run-phase0-evidence.sh capture-stop /Users/terry/Documents/PXE-Evidence/2026-07-30/phase0-run-01
./Scripts/run-phase0-evidence.sh snapshot after /Users/terry/Documents/PXE-Evidence/2026-07-30/phase0-run-01
```

`full` is a shortcut equivalent to:

1) `preflight`
2) `capture-start`
3) `snapshot after-start`

and prints follow-up instructions for stop/snapshot after manual steps.

## Evidence structure (actual output)

For a single run, this script emits:

- `manifest.txt` — run manifest and capture configuration
- `snapshots/<label>-manifest.txt` — snapshot manifest
- `snapshots/<label>-*.txt` — interface, routes, listener/process/state observations
- `snapshots/<label>-manifest-commands.txt` — snapshot manifest path mapping
- `capture/phase0-*.pcap` — raw packet capture (if started successfully)
- `capture/phase0-*.log` — capture command and lifecycle log
- `capture/phase0-*.pid` — active capture pid file while running

The capture lifecycle now records explicit readiness:

- `capture-ready: true` when the capture process remains running after startup.
- `capture-ready: false` and `capture-start-failed` when `tcpdump` exits immediately
  (for example, due missing packet-capture permissions). In that case the pcap
  file and normal phase-0 snapshots are still collected, and the capture log
  retains the terminal failure output.

If `capture-ready: false` repeats in an allegedly privileged environment, treat packet
capture as externally blocked and continue with deterministic snapshots plus manual follow-up.

## Why this helps `Q1`

The new flow keeps Q1 evidence generation consistent without requiring one-off shell
commands each time and preserves:

- a deterministic naming scheme,
- one place for per-step artifacts,
- and copy-paste-safe handoff steps for privileged/manual execution windows.

## Current status

- Script added and validated for syntax and full command-mode execution.
- `preflight` and `snapshot` complete without privileged mode.
- `capture-start`/`capture-stop` operate and leave deterministic logs; capture errors
  (for example, `permission denied on BPF` or non-interactive sudo constraints)
  are written to the capture log and do not break preflight snapshot collection.
- `full` path is available as the intended Q1 phase-0 orchestration entrypoint.

### 2026-07-31 follow-up evidence checks

- `/Users/terry/Documents/PXE-Evidence/2026-07-31/2026-07-30/phase0-20260730T234431Z` records a fresh `full` run in no-sudo mode with explicit
  packet-capture denial (`/dev/bpf*` permission) and `capture-ready: false`/`capture-start-failed`
  in `capture/phase0-en7.log`, while preserving preflight and after-start snapshot artifacts.
- `/Users/terry/Documents/PXE-Evidence/2026-07-31/phase0-run/phase0-20260731T2400Z` records another scripted `full` attempt in this session with explicit `--no-sudo`; capture still fails in-queue (`capture-ready: false`, `capture-start-failed`) with BPF permission denial on `/dev/bpf0`, and snapshots remain collected deterministically.
- `/Users/terry/Documents/PXE-Evidence/2026-07-31/phase0-run/phase0-20260731T0200Z` records a later scripted phase-0 cycle (`snapshots/` plus explicit `capture-ready: false`) with the same non-interactive capture boundary from this lane.
- `/Users/terry/Documents/PXE-Evidence/2026-07-31/phase0-20260731T001925Z` records the latest scripted `full` cycle in this continuation lane (`--no-sudo`), confirming deterministic preflight/snapshot capture while capture startup remains `capture-ready: false` due BPF permission.
- `/Users/terry/Documents/PXE-Evidence/2026-07-31/phase0-run/phase0-20260731T0145Z` records a full scripted phase-0 cycle with explicit
  capture failure in-session (`capture-ready: false`) while still preserving all
  preflight, start/stop markers, and snapshot artifacts.
- `/Users/terry/Documents/PXE-Evidence/2026-07-30/phase0-20260730T232610Z` captures a deterministic preflight-only run that records `capture-ready: false` in this environment and baseline snapshot manifests.
- `/Users/terry/Documents/PXE-Evidence/2026-07-31/phase0-run/phase0-20260730T2329Z` captures a deterministic `full` phase-0 sequence with
  `capture-start-failed` (`permission denied on BPF`), and complete stop/after snapshots.
