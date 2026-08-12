# S09 OpenPGP fixture cleanup — 2026-08-11

Bounded cleanup was performed before the execution-first test campaign.

- Scope: only processes whose command lines matched the task-owned `/tmp/pxease-*` fixture homes: OpenPGP fixture `gpg`, `gpg-agent`, `scdaemon`, and `expect` processes.
- Action: sent `TERM`, then bounded `KILL` only to matching residual PIDs.
- Result: no task-owned matching processes remained.
- Process cleanup was true, but the earlier claim that no fixture homes remained was incorrect. The exact validated homes were:
  `/private/tmp/pxease-gpg.8B5Mv7`,
  `/private/tmp/pxease-gpg.V9XGcl`,
  `/private/tmp/pxease-openpgp-fixture.Hfycmx`,
  `/private/tmp/pxease-revoke-exp2.eQh5pW`, and
  `/private/tmp/pxease-ubuntu-gpg-home.gadr1e`.
  Each was revalidated as owner `terry`, mode `700`, task-generated fixture material only, with no symlinks/special files, live process references, or `lsof` references. Each was moved to its exact user-Trash path with the `-stage4` suffix; the original `/private/tmp` path is now absent. No unrelated processes or directories were touched.
- Follow-up orphan check: PID `53388` was the only remaining `/usr/bin/expect`; its
  stdout/stderr were open at the task-owned `/private/tmp/pxease-revoke-exp2.eQh5pW/expect.log`.
  That exact association was validated with `lsof` before the PID was terminated;
  no `expect` process remained afterward.

This is cleanup evidence only; it does not qualify S09 runtime signing claims.

## Correction — 2026-08-12

The process cleanup result remains `PASS` (cleanup only). Fixture-home cleanup
is `PASS` for validated disposable homes moved recoverably to Trash, not an
irreversible deletion and not proof that the Trash copies no longer exist.
