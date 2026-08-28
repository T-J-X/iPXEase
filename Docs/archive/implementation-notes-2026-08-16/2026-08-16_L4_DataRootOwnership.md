# Change Phase L4 — Data-root ownership (P4)

- Commit: `385393f`
- Date: 2026-08-16
- Program: PXEase in-app architecture (design 13c/13d)
- Preceded by: phase L3 (failure-insight producer)
- Evidence: `PXE-Evidence/2026-08-16/p4-data-root-ownership-*/`

## Why

When the data root is ABSENT, the daemon recreates it with the
daemon-process defaults (`root:staff drwxr-xr-x` in the privileged lane),
which breaks the user-privilege write lane — EACCES "You don't have
permission to save the file PXEase…". The live workaround was to
pre-create `PXEase` as `terry:staff drwx--x---` before the daemon's
"create if missing" fired. The create-with-intermediates path in the
one-shot migration lane (`migrateDataRoot` → `createDirectory(
withIntermediateDirectories: true)`) was the mechanism: as root it
recreated the operator's data root (and its `State`) under the daemon's
ownership, and only the copied FILES were adopted.

## What shipped

Phase-C ownership — the daemon takes ownership of the data root it
creates on the operator's behalf:

1. **In-session root-ensure lane** (`ServiceFilesystemPolicy.prepareRoots`):
   now takes `operatorUserID` (the start client's effective user
   identifier from `DaemonServiceRuntime.start`). The operator-visible
   roots this invocation CREATES — the data root, its Library, and its
   State directory — are adopted to the operator account with the
   service group; boundary modes stay; pre-existing roots are never
   re-adopted (the migration lane is the recovery path for legacy
   roots); adoption without the required privilege fails closed.

2. **Migration lane** (`migrateDataRoot`): the target root it creates and
   its State directory are adopted to `targetUserIdentifier` (the
   operator) with the phase-C group — the copied files already were; the
   created directories now follow the same contract.

## Verification

- ServiceIdentityTests 17/17 — new: `filesystemPolicyAdoptsCreatedRootsToOperator`
  (created roots operator-owned, boundary modes stable, repeated prepare
  never steals pre-existing roots), `filesystemPolicyOperatorAdoptionFailsClosedWithoutPrivilege`.
- RunnerSurfaceTests — new: `migrationAdoptsCreatedRootToOperator` drives
  the real migration lane against an absent target under a foreign-group
  parent; verifies the created `PXEase` + `State` carry the operator uid
  and the phase-C group via `lstat`, plus the operator-visible marker
  (this test fails on the pre-fix default ownership).
- PXEServiceKitTests: 531 tests — only the documented pre-existing
  failures remain (LocalHelperPackaging, MiniTFTP rebind flake + known
  issue; the dnsmasq diagnostic-tail subprocess test is intermittent and
  passes in isolation).

## Human gate / follow-ups

1. The next installer build carries the ownership adoption; after the
   install gate the operator can delete `PXEase` (or the fresh-root
   scenario recurs) and confirm the app's save lane no longer hits
   EACCES.
2. Follow-ups: build lane (`./Scripts/build-local-helper-installer.sh`),
   then the install gate.

**Operator confirmation (2026-08-16, after the RB7-HG-HELPER-ADMIN gate)**:
the new pair (`3fd56a17…`/`2cce4430…`) is installed and the operator
confirmed it is working — "all working" — including the post-gate live
checks (app launch, catalog load, no PXE server/QEMU running). The
fresh-root EACCES scenario (delete `PXEase`, save) remains an optional
operator test; the ownership adoption is live in the installed pair and
covered by the migration/policy tests.
