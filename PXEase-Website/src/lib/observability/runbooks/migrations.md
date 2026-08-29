# Migration or schema drift incident

## Signal

Use migration identity, environment, result, lock duration, and drift status. Do not attach database URLs, credentials, row values, query parameters, or dumps.

## First safe actions

1. Stop application rollout and further migration execution.
2. Preserve the failed database and migration logs as access-controlled evidence.
3. Check transactional rollback status and compatibility of the currently serving application.
4. Keep readiness false if required schema invariants are not proven.

## Recovery and evidence

Follow the migration owner’s reviewed forward-fix or rollback procedure; never improvise destructive DDL. Re-run expand/contract and rollback tests against an isolated copy, then record migration hash, release identity, UTC times, and verification results.
