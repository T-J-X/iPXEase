# PXEase R0 operator runbook V14

> **Historical Pass 09–10 operator packet.** Retained unchanged in purpose as evidence of the original campaign. Do not execute the archived runbook against current master. Start with the [current native workboard](../Docs/validation/SOFTWARE_COMPLETION_WORKBOARD_2026-10-10.md#current-native-queue) and [qualification handoff](../Docs/validation/CLOUD_NATIVE_HANDOFF_2026-12-26.md); locate the checkout using `git rev-parse --show-toplevel`.

- **State authority:** [`PASS09_FINAL_IDENTITY.env`](PASS09_FINAL_IDENTITY.env)
- **Entry state after strict `PASS_FINAL`:** `READY_FOR_PASS_10 / PASS09_FINALIZED`
- **Historical checkout:** `/Users/terry/Documents/PXE`
- **Branch:** `master` only
- **First new execution pass:** **Pass 10**

V14 was the operator packet for completing PXEase R0 after the accepted
Pass 00–09 work. It is intentionally not a replay packet. Start a fresh task at
Pass 10 only after the central identity is `FINALIZED` and strict validation
returns `PASS_FINAL`; then move forward only when the checkpoint for the
current pass is accepted.

The final Pass 09 source/document/evidence identity is centralized in
[`PASS09_FINAL_IDENTITY.env`](PASS09_FINAL_IDENTITY.env). Treat it as the only
V14 integration attestation: verify its Git relationships, immutable document
blobs, evidence-manifest hash, and remote-boundary ancestry before creating a
Build 98 identity. Never replace it with a nearby branch tip or build number.

## Start here

1. Work directly in the saved checkout at `/Users/terry/Documents/PXE`.
2. Verify `git branch --show-current` is `master`. Do not create a Codex
   worktree or feature branch and do not discard concurrent user changes.
3. Read, in order:
   - [`V14_AUTHORITY_INDEX.md`](V14_AUTHORITY_INDEX.md)
   - [`PASS09_FINAL_IDENTITY.env`](PASS09_FINAL_IDENTITY.env)
   - [`PHASE_A_TRUTH.md`](PHASE_A_TRUTH.md)
   - [`PASS_00_09_RECONCILIATION.md`](PASS_00_09_RECONCILIATION.md)
   - [`PASS_10_TO_16_ROUTE.md`](PASS_10_TO_16_ROUTE.md)
   - [`V14_CHECKPOINTS.md`](V14_CHECKPOINTS.md)
   - the selected file under [`FIRST_PROMPTS/`](FIRST_PROMPTS/)
   - the full cited V10 pass authority and every routed `SKILL.md`.
4. Create a **fresh task** for the selected pass. Use the corresponding prompt
   verbatim, adding only genuinely newer user instructions or immutable
   evidence.
5. Start with read-only identity, dirty-worktree, installed-state, listener,
   media, evidence-root, and disk-capacity checks. Run preflight before every
   Start action.
6. When a defect is found: identify the first failing boundary, fix the
   smallest root cause, and restart every affected validation or live
   operation in a fresh evidence root. Never continue a tainted run.
7. Close only the named checkpoint. Record exact `PASS`, `FAIL`, `BLOCKED`,
   `OPEN`, `NOT_RUN`, or `NOT_APPLICABLE` results; silence and inference are
   not evidence.

## Active route

| Pass | Goal | Non-negotiable boundary |
|---|---|---|
| 10 | Fresh Build 98 app/helper/package/install lifecycle and protected-SMB qualification | Unattended SMB first; retain the old unattended Windows image until replacement evidence is accepted |
| 11 | Installed-candidate UI, accessibility, layout, and appearance confirmation | Confirm the completed Pass 09 design; do not redesign it |
| 12 | Runtime correctness and measured performance | Preserve authorization, readiness, and rollback ordering |
| 13 | Clean current-tip qualification | No dirty-source attribution |
| 14 | Pre-soak account integration, frozen candidate, physical laptop, and Secure Boot qualification | Any source change returns to Pass 13 before freezing |
| 15 | S39 24-hour immutable-candidate soak | No patching or candidate substitution |
| 16 | S40–S44 post-soak audit, fresh clone, documentation closure, and final freeze | No patch-after-soak release claim |

Pass 10 supersedes any stale attended-first sequencing: the first protected-SMB
replacement transaction is unattended. Activation/sign-in/licensing and the
physical laptop remain deferred to Pass 14 immediately before the soak. Test
Boot remains disabled unless a separately reviewed, generic client-only
launcher is accepted by current authority.

## Validation and finalization

Before the dedicated identity attestation, run structural validation:

```sh
cd /Users/terry/Documents/PXE
bash CODEX_LUNA_R0_RUNBOOK_V14/validate_v14.sh
```

The truthful pre-attestation result is
`PASS_STRUCTURAL / PASS09_IDENTITY_PENDING_INTEGRATION`. After the env-only
attestation is committed and published, run the strict gate:

```sh
bash CODEX_LUNA_R0_RUNBOOK_V14/validate_v14.sh --require-final
```

Only `PASS_FINAL` authorizes Pass 10 entry. Integration-owner and
independent-check steps are retained in
[`INTEGRATION_OWNER_FINALIZATION.md`](INTEGRATION_OWNER_FINALIZATION.md).
`finalize_v14.sh` requires an explicit absolute output directory and packages
instructions only; it never creates or qualifies product Build 98.

## Scope and product distinction

This runbook governs the native macOS PXEase app rooted at this repository's
top level. `PXEase-Website/` is a separate web product folder that happens to
share the repository. Website-only commits, tests, and build artifacts are not
native-app qualification evidence and must not be folded into a native
candidate identity without an explicit authority decision.
