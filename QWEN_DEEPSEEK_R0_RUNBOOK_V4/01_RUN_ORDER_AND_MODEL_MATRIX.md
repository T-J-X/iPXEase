# Run Order and DeepSeek Model Matrix — V4

| Pass | Purpose | Model | Reasoning | Approval |
|---|---|---|---|---|
| 00 | Current-state, 49-row catalogue, tool/agent identity reconciliation | V4 Flash | High | Default; read-only by instruction |
| 01 | Q0 preflight + active Human Gate | V4 Pro | High | Default |
| 02 | Q0 SeaBIOS full transaction | V4 Pro | Max | Default |
| 03 | Q0 UEFI + Linux manual Q1 | V4 Pro | Max | Default |
| 04 | Linux unattended BIOS + UEFI | V4 Pro | Max | Default |
| 05 | Windows Q2 provider/WinPE/DISM/driver/Setup foundation | V4 Pro | Max | Default |
| 06 | Windows unattended UEFI + first boot | V4 Pro | Max | Default |
| 07 | S29 custom recipe + conditional S30 Secure Boot | V4 Pro | High → Max if needed | Default |
| 08 | S31/S32 physical IPv4; conditional S33/S34 | V4 Pro | Max | Default |
| 09 | S35 helper/app lifecycle | V4 Pro | Max | Default |
| 10 | S37 UI/accessibility/localization/Liquid Glass | V4 Pro | High → Max if stuck | Auto-edit for source; Default for installed/system work |
| 11 | Remaining macOS runtime + S38 performance | V4 Pro | High | Default |
| 12 | Complete current-tip regression | V4 Flash | High | **Auto-edit, not Auto** |
| 13 | Pre-soak frozen-candidate qualification and identity freeze | V4 Pro | Max | Default |
| 14 | S39 frozen 24-hour soak, with explicit begin Human Gate and resumable observer | V4 Flash | High | Default |
| 15 | Post-soak S40-S44, remote synchronization, immutable tag/freeze, Section 19.1 | V4 Pro | Max | Default; read-only first |

## Ordering rule

Passes 13–15 are intentionally strict:

1. **Pass 13 does not close S40–S44.** It creates and qualifies the exact
   release candidate that is eligible to enter the soak.
2. **Pass 14 closes only S39** after the explicit owner gate to keep the soak
   running.
3. **Pass 15 runs S40–S44 after the soak**, performs the required separate
   remote/fetch/push/merge/tag gates, and only then adjudicates Section 19.1.

No source, package, helper, configuration, dependency-lock, host/toolchain,
network-topology or other authority-defined candidate identity may change
between the Pass 13 freeze and the completion of Pass 15 unless the candidate
is invalidated and a new freeze/soak cycle begins.

## Model policy

### Flash High
Use for deterministic reading/testing/monitoring and evidence summarization.

### Pro High
Use for bounded implementation with a known architecture.

### Pro Max
Use for cross-layer failures and any pass where a false-positive completion
claim would be expensive: PXE client transactions, unattended installation,
Windows provider/DISM, physical qualification, helper lifecycle, candidate
freeze and final release adjudication.

## Escalation rule

If Flash discovers an architectural contradiction, stop mutation and continue
the pass with Pro Max in a fresh session bound to the same evidence state.

If Pro High is applying local patches without proving the root cause, escalate
to Max before widening the change.
