# S09 OpenPGP fixture cleanup — 2026-08-11

Bounded cleanup was performed before the execution-first test campaign.

- Scope: only processes whose command lines matched the task-owned `/tmp/pxease-*` fixture homes: OpenPGP fixture `gpg`, `gpg-agent`, `scdaemon`, and `expect` processes.
- Action: sent `TERM`, then bounded `KILL` only to matching residual PIDs.
- Result: no task-owned matching processes remained.
- Validated fixture homes: no `/tmp/pxease-*` directories remained after process cleanup; no unrelated processes or directories were touched.
- Follow-up orphan check: PID `53388` was the only remaining `/usr/bin/expect`; its
  stdout/stderr were open at the task-owned `/private/tmp/pxease-revoke-exp2.eQh5pW/expect.log`.
  That exact association was validated with `lsof` before the PID was terminated;
  no `expect` process remained afterward.

This is cleanup evidence only; it does not qualify S09 runtime signing claims.
