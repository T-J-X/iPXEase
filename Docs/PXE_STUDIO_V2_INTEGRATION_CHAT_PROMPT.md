# PXE Studio integration/verification chat prompt

> **Superseded:** use
> [`NEXT_CHAT_PROMPT_2026-07-29.md`](NEXT_CHAT_PROMPT_2026-07-29.md). The prompt
> below names historical branches and worktrees and must not be pasted as current
> instructions.

Copy the following into a new Codex chat:

```text
PXE Studio integration/verification assignment

Repository context:
- Original repository: /Users/terry/Documents/PXE
- Audited baseline commit: 3070c70283e575a536afbadbd01bba6700c3a8ff
- Audit branch/worktree used for documentation: codex/audit-handoff-20260726 at /Users/terry/Documents/PXE-audit
- Parallel UI worktree: /Users/terry/Documents/PXE-ui
- Parallel product/backend worktree: /Users/terry/Documents/PXE-product

Before changing anything, establish the current repository root, branch, HEAD, worktree status, remotes, and the exact committed refs the user wants integrated. Do not inspect, overwrite, or depend on uncommitted state in another worktree. Do not merge or rebase an unspecified branch. Preserve unrelated user changes.

Read these documents completely:
1. Docs/MASTER_HANDOFF_PXE_STUDIO_V2.md
2. Docs/PXE_STUDIO_IMPLEMENTATION_AUDIT.md
3. Docs/REQUIREMENTS_LEDGER.md
4. Docs/PHASE0_PHYSICAL_IPV4_TEST_PLAN.md
5. Docs/audit/2026-07-26/INTERIM_AUDIT_CHECKPOINT.md
6. Docs/audit/2026-07-26/SECURITY_TRIAGE.md
7. README.md, Docs/Architecture.md, Docs/Development.md, Docs/Security.md

Frozen evidence that must remain explicit:
- The baseline repository was clean at commit 3070c70283e575a536afbadbd01bba6700c3a8ff.
- ./Scripts/check.sh succeeded at that baseline.
- The universal arm64/x86_64 Debug app built.
- All 55 repository tests passed.
- No VM or physical client has reached an iPXE menu or installer through PXE Studio.
- No Windows installation, Secure Boot boot, Wi-Fi/IPv6 PXE test, release-signed helper acceptance, notarization, or physical ASUS PXE run has occurred.
- The project is a substantial implementation foundation, not an end-to-end proven PXE server.

Security discovery is closed for this phase. Preserve the thirteen-candidate product triage; do not launch new discovery, create new candidates, run production XPC floods/stress/exhaustion/hostile-LAN tests, or inflate the findings. cand-authz-remove remains High but did not demonstrate a LAN route, arbitrary host write/delete, or root execution. cand-xpc-inflight is Low security/Medium reliability with no measured DoS. cand-iso-readiness requires manual Phase 0 media/asset discipline.

Mission:
1. Inspect only the explicit committed integration inputs and summarise their diffs against the chosen integration base.
2. Resolve overlaps while preserving the audited product truth, proxy-only safety, XPC/authentication boundaries, cleanup behavior, and user data.
3. Do not claim parallel-branch UI/product work exists until its commit is actually integrated and verified.
4. Validate the required document paths and keep the capitalised Docs/ root.
5. Run tests proportionate to changed files. For any production/configuration change run swift test, ./Scripts/check.sh, and git diff --check. Record exact results.
6. Do not execute the physical Phase 0 test without explicit user authorization. If authorised later, follow Docs/PHASE0_PHYSICAL_IPV4_TEST_PLAN.md exactly and stop at the Ubuntu installer/live entrypoint without disk mutation.
7. After Phase 0 evidence is reviewed, implement the first safe V2 slice exactly as bounded in the master handoff: persistent LibrarySource, SQLite V1→V2 migration, one app-bookmarked folder, manual non-recursive .iso discovery, discovered-image display, preserved managed import, deterministic tests, and no boot behavior change.
8. Keep arbitrary ISOs, derivatives, Windows, Secure Boot, Wi-Fi, and IPv6 evidence-based and recipe/path-specific. Do not upgrade support claims from source or unit tests.

For the first V2 slice, report:
- branch and commit before/after;
- exact files/symbols/schema/API changed;
- migration/backup/rollback behavior;
- bookmark authority boundary and proof it is not exposed to the root daemon snapshot;
- scanner containment/resource bounds and reconciliation behavior;
- proof existing managed catalogue and BootScriptPublisher output are unchanged;
- focused and full test/build results;
- remaining gaps and the next safe acceptance step.

Do not push or create a remote unless the user explicitly asks.
```
