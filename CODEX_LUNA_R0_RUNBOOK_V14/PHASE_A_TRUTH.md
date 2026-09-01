# Phase A saved-checkout truth

This is the historical read-only integration checkpoint supplied before V14
completion. It remains an entry provenance fact, not the final Pass 09 or
Build 98 identity.

## Observed checkpoint

| Field | Value |
|---|---|
| Checkout | `/Users/terry/Documents/PXE` |
| Branch | `master` |
| Local commit | `1b4afb398cd284a2f8182f135a943c890d173ba4` |
| Source tree | `cca910c08d1fba2478f1a96ce6391887d4744539` |
| Parent | `0c15280ec57794bb1bc5712ac661e9c88e2e3de9` |
| Commit subject | `chore(pass09): checkpoint Phase A runner integration` |
| Commit time | `2026-08-31T12:55:40+01:00` |
| Observed `origin/master` | `1b4afb398cd284a2f8182f135a943c890d173ba4` |
| Tracked/untracked state before V14 authorship resumed | clean, followed only by untracked `CODEX_LUNA_R0_RUNBOOK_V14/` |

The integration owner explicitly reported this checkpoint pushed before V14
work resumed. Fresh tasks must still fetch/read current state and record any
later divergence; this table must not be used as a substitute for task-entry
identity.

## What this checkpoint establishes

- the shared saved checkout and remote-tracking branch agreed at the observed
  boundary;
- the earlier uncommitted Phase A runner work had been checkpointed before V14
  documentation resumed;
- V14 can describe that boundary without absorbing an unknown dirty source
  tree.

## What it does not establish

- final Pass 09 source/document/evidence closure;
- a fresh Build 98 package or installed app/helper pair;
- S35 lifecycle closure;
- a replacement protected-SMB transaction;
- activation/sign-in/licensing, physical laptop, Secure Boot positive, soak,
  Pass 16, or R0 release.

Those facts are governed by `PASS09_FINAL_IDENTITY.env` after its dedicated
final attestation and by the Pass 10–16 checkpoints. Never replace the final
identity with this earlier checkpoint merely because it was current at V14
authorship.

## Phase A exit

The native Pass 09 Phase A refactor closed at source
`a99952844c2e9d1825a054200d3e35507fc82551`, tree
`6ec0b5fe14e622ead2b32f5620d04a3d95944128`, with the exact document and
evidence hashes attested centrally. This graduates the work to Pass 10; it does
not claim Build 98, installed lifecycle, protected-SMB replacement, physical
hardware, Secure Boot, account integration, soak, or release.
