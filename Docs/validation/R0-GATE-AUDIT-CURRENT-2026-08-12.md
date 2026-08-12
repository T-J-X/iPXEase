# R0 current gate audit — 2026-08-12

**Current authority:** `R0-ESR-2026-08-12-v4` in
`R0_EXECUTION_SCOPE_2026-08-12-v4.md`

**Repository state at audit:** clean current `HEAD` `c5a1a1d`; this is not a
package, installed, fresh-clone, or release-qualified candidate.
**Status:** R0 OPEN; Section 19.1 OPEN

## Current truth

- Stage 1 skill installation/supply-chain audit is complete. The plugin is
  enabled at revision `e9206b8c7765acc32d1929b3f21e4518bce15b65`, version
  `1.3.0`; current plugin-list, payload aggregate hash, and native/repository
  comparisons are retained in `XCODE_SKILLS_SUPPLY_CHAIN_EVIDENCE_2026-08-12.md`.
- Stage 2 UI baseline is complete as measurement only: 14 methods executed,
  9 PASS and 5 retained failures. The complete UI suite has no valid summary
  because it was interrupted. S06/S37 remain OPEN; the bundles predate the
  current Stage 4 work and do not prove current-tip 14/14.
- The current dynamic inventory is 706 non-UI declarations (21 integration,
  184 app, 412 service, 89 core), 14 ProductionLaunch UI methods, and 19
  ReleaseTooling tests. The exact current count is recorded in
  `TEST_INVENTORY_CURRENT_2026-08-12.md`. The retained ReleaseTooling result
  proves 19/19, while the complete current 706-declaration tree has not
  been rerun merely for reassurance.
- Current-tip Stage 4 focused evidence is retained separately. The latest
  commit-bound source-exit selection is 138/138 passed, 0 failed/skipped
  (15 Core + 57 ServiceKit + 66 StudioApp); it is a bounded subset, not
  full-tree or installed qualification. The selected source tree is committed
  at `c5a1a1d` and is bound to
  `/Users/terry/Documents/PXE-Evidence/2026-08-12/stage4-sourcelease-leasecache-20260812/Stage4SourceLeaseCommit-c5a1a1d.xcresult`
  with process exit 0 and public non-zero test counts.
- The default authenticated referenced-image preparation route now returns a
  `referenceInPlace` receipt after verifying the read-only descriptor,
  bookmark/resource identity, observation, digest, stable seal, and lease. It
  leaves the referenced catalog location and revision unchanged and does not
  create `Library/Images/<image>.iso`; the old `prepareReferencedISO` method is
  retained only for explicit managed-copy compatibility callers. This behavior
  is proved by the current Stage 4 runtime test. The commit-bound runtime
  selection also proves authenticated publication handoff, Stop release,
  fresh-runtime reconnect, shutdown revoke, durable `leaseRevoked` rejection
  after reopen, and disposable-cache prune. The broader installed/runtime
  sleep/relaunch and UI truth matrix remains open.
- Immediately before this audit update, two consecutive XcodeGen runs were
  deterministic: PBX `65b9f04f5e91045f9aadde8a82547c175e19ef13bc8ab3ec463df1fc15b24892`
  and shared scheme `b31cdfb46a24ac82332935aee6fc75649bbe941a1a4f1aea9c728315985114f9`;
  run/profile/test macro expansion all bind `PXEStudioApp`. Xcode's later
  post-test scheme normalization is recorded separately and is not treated as
  source-byte identity.
- Stage 4 SourceLease current-tip rerun is retained at
  `/Users/terry/Documents/PXE-Evidence/2026-08-12/stage4-sourcelease-current-ui-controls-20260812/SourceLeaseCurrentUIControls.xcresult`:
  process exit 0 and public top-level summary 129 total, 129 passed, 0
  failed, 0 skipped. It includes the real Foundation security-scoped
  bookmark reopen/read-only scan, measured resolved-volume identity,
  fail-closed volume mismatch before enumeration, source policy/release/
  replay/identity negatives, XPC capability routing, replay/conflict
  coverage, derived-cache creation/prune, source-byte preservation, and
  functional app-model state flow for Ask Every Time, Release access, and
  cache-prune presentation. The focused source-control result
  `/Users/terry/Documents/PXE-Evidence/2026-08-12/stage4-ui-source-controls-20260812/SourceControls.xcresult`
  is 23/23 passed. The
  separate migration/identity result
  `/Users/terry/Documents/PXE-Evidence/2026-08-12/stage4-identity-migration-20260812/Stage4IdentityMigration-v3.xcresult`
  is 17/17 passed, including v16→v17 access-policy/release defaults.
  The focused XPC/cache contract result
  `/Users/terry/Documents/PXE-Evidence/2026-08-12/stage4-xpc-prune-contract-20260812/XPCPruneContract.xcresult`
  is 52/52 passed, including typed prune request/response binding and
  zero-revision rejection.
- The retained authorized installed-state snapshot at
  `/Users/terry/Documents/PXE-Evidence/2026-08-12/privileged-snapshot-5af2431-20260812/`
  is read-only evidence only: it binds the previously installed app/daemon
  pair and shows no listener, but it is not current-tip UI/runtime proof. No
  new live capture, server/client transaction, lifecycle mutation,
  package/install, fresh-clone, or soak has been started after it.
- The S39 idle observer PID `58332` is stopped and invalidated by candidate
  churn. It is diagnostic pre-soak only; S39 is not in progress and must not
  restart until a final candidate/configuration is frozen and hash-bound.
- The two task-owned staged app processes PID `30201` and `33664` were
  terminated after exact path/code-identity checks; installed PID `17250` was
  not touched.
- The exact five OpenPGP fixture homes were validated and moved to the user
  Trash; the prior “no fixture homes remained” claim is corrected. Trash
  copies are recoverable and no user/nonfixture directory was removed.
- The Xcode security result is `PASS (subset: settings collection/filter)`;
  the raw external manifest's `project-result: PASS` wording is superseded by
  `XCODE_SECURITY_AUDIT_CLASSIFICATION_CORRECTION_2026-08-12.md` and must not
  be reused as a complete security PASS. `ENABLE_ENHANCED_SECURITY=NO`,
  `ENABLE_POINTER_AUTHENTICATION=NO`, and
  `ENABLE_SECURITY_COMPILER_WARNINGS=NO` remain open decisions for a later
  target-by-target skill workflow and owner review. No mutation was made.

## Stage order

**CURRENT:** Stage 4 reference-in-place SourceLease exit. The current source
lease/cache implementation, focused replay/concurrency/identity tests, and
app-facing truth checks are green in bounded beta-5 selections. The
authenticated runtime publication handoff, Stop release, reconnect, and
shutdown revoke path is also green in the commit-bound selection. Remaining
work is the full installed/runtime sleep/relaunch and UI truth matrix, plus
any named unavailable admin/UI Human Gate. The current worktree is not
package/install/fresh-clone/soak qualified.

**NEXT:** Stage 5 typed Boot/Install Customization Profiles, then Stage 6
vendor-neutral Rufus-WUE/driver catalog and qualified worker, then client and
network qualification, UI refinement, final regression/package/install/
fresh-clone, freeze, and only then the uninterrupted 24-hour soak.

**BLOCKED/HUMAN GATE:** none currently pending. Q1 live capture/admin and later
client/Windows/physical gates are named future Human Gates, not silently
skipped and not currently requested.

Current source/test work is not fresh-clone, package, installed, or final-soak
qualified. No gate is closed by this audit alone.
