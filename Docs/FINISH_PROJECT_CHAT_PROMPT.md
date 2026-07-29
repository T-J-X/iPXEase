# Paste this into the next Codex chat

> **Superseded:** use
> [`NEXT_CHAT_PROMPT_2026-07-29.md`](NEXT_CHAT_PROMPT_2026-07-29.md). This prompt
> names stale branches, worktrees, baselines, and starting phases.

You are finishing the PXE Studio project in /Users/terry/Documents/PXE. Work as the
primary implementation agent and keep going phase by phase while safe in-scope
repository work remains.

First, read this file completely:

/Users/terry/Documents/PXE/Docs/MASTER_PLAN_IVENTOY_KILLER_2026-07-28.md

Treat that plan as the canonical source of truth. Older handoffs are historical
references and may contain stale baselines or completion claims.

Current integrated baseline:

- branch: master
- required ancestor: eff139c44a8f948b5a0f190fe6dfc15d2f102fff
- codex/commit-a-recovery-20260726 is already integrated
- never merge codex/commit-a-detached-safety-20260726
- do not merge codex/commit-b-ui-20260726 wholesale and do not cherry-pick either
  of its remaining commits; selected validator content requires a new scoped commit
- preserve all dirty worktrees and unrelated user changes

Goal:

Finish PXE Studio as a truthful, production-quality, native macOS PXE appliance
that can credibly beat iVentoy on safety, observability, recovery, and Mac user
experience. Implement the complete 1.0 plan, then the competitive expansion where
repository work and test infrastructure can be completed. Do not use fake data in
the shipping application. Do not claim VM, physical, signing, notarization, or
Secure Boot success without real evidence.

Non-negotiable constraints:

1. Keep the UI native SwiftUI/AppKit. Do not introduce React, Electron, or a web
   replacement.
2. ProductionStudioService is the ordinary app composition. Move all demo/fixture
   services and fixture records to test support or a separately compiled visual
   harness that cannot link into the release app.
3. The daemon is the authoritative writer and source for service state, catalog,
   operations, profiles, sessions, telemetry, settings, audit, and readiness.
4. Unknown/unavailable/stale/unsupported are real states. Never turn missing data
   into zero, Ready, healthy, or a fabricated record.
5. Every visible control must work against a real contract or be removed/disabled
   with an honest reason.
6. Every mutation needs a typed RPC, durable operation phase, recovery, tests, and
   UI outcome.
7. Preserve user work. Never clean/reset/delete another worktree.
8. Use apply_patch for hand edits. Keep commits small, semantic, and reversible.
9. Update the master plan progress ledger with evidence as gates close.

Begin with read-only verification:

    cd /Users/terry/Documents/PXE
    git status --short --branch
    git rev-parse HEAD
    git log --graph --decorate --oneline --all --max-count=80
    git worktree list --porcelain
    git merge-base --is-ancestor eff139c44a8f948b5a0f190fe6dfc15d2f102fff HEAD
    git log --oneline eff139c44a8f948b5a0f190fe6dfc15d2f102fff..HEAD
    rg --files -g AGENTS.md -g SKILL.md

The worktree list does not reveal dirty files. Before any edit, commit, branch
change, cleanup, or rebase, run these read-only checks and inspect every result:

    git -C /Users/terry/Documents/PXE status --porcelain=v2 --branch --untracked-files=all
    git -C /Users/terry/.codex/worktrees/3549/PXE status --porcelain=v2 --branch --untracked-files=all
    git -C /Users/terry/.codex/worktrees/497a/PXE status --porcelain=v2 --branch --untracked-files=all
    git -C /Users/terry/.codex/worktrees/4cd2/PXE status --porcelain=v2 --branch --untracked-files=all
    git -C /Users/terry/.codex/worktrees/9210/PXE status --porcelain=v2 --branch --untracked-files=all
    git -C /Users/terry/.codex/worktrees/9a84/PXE status --porcelain=v2 --branch --untracked-files=all
    git -C /Users/terry/.codex/worktrees/b7ed/PXE status --porcelain=v2 --branch --untracked-files=all
    git -C /Users/terry/.codex/worktrees/bcad/PXE status --porcelain=v2 --branch --untracked-files=all
    git -C /Users/terry/Documents/PXE-audit status --porcelain=v2 --branch --untracked-files=all
    git -C /Users/terry/Documents/PXE-commit-a-recovery status --porcelain=v2 --branch --untracked-files=all
    git -C /Users/terry/Documents/PXE-integration status --porcelain=v2 --branch --untracked-files=all
    git -C /Users/terry/Documents/PXE-product status --porcelain=v2 --branch --untracked-files=all
    git -C /Users/terry/Documents/PXE-ui status --porcelain=v2 --branch --untracked-files=all
    git -C /Users/terry/Documents/PXE-worktrees/commit-b-ui status --porcelain=v2 --branch --untracked-files=all

If HEAD is not exactly eff139c plus the canonical plan commit, inspect every
commit and diff in eff139c..HEAD before proceeding. Do not change branches or
clean files until you understand all worktree state.

Then implement Phase 0 in this exact order:

1. Add a failing production adapter/daemon integration test for the removal RPC
   mismatch. Repair the typed response, correlation, idempotent retry, and
   snapshot refresh.
2. Add composition/archive tests proving ordinary Debug, Release, archive, and
   installed builds cannot select or contain LocalStudioService/visualFixture.
   Move all fixtures out of PXEStudioApp. Make disconnected/empty production truth
   the default.
3. Reproduce the ISO ledger failure at
   Sources/PXEServiceKit/DiskImageMounter.swift:179-188 in isolation. Inspect
   ownership, ACLs, permissions, extended attributes, atomic replacement, and
   test-process sandbox behavior. Fix the proven cause while preserving atomic
   durability and 0600 privacy, then restore the full package suite to green.
4. Add authoritative per-service state and render absent telemetry unavailable.
   Delete adapter-inferred health and synthetic rates; the full event/session
   pipeline belongs to Phase 3.
5. Suppress hard-coded Secure Boot/Windows claims and correct swallowed
   source-refresh errors. Full Secure Boot qualification belongs to Phase 10.
6. If durable operation journaling and generation-atomic publication are not
   implemented immediately, disable production mutations that can commit and
   then lie or expose mixed generations. Show an honest capability reason.
7. Add the missing app/UI/daemon-contract test targets and truthful state tests.

After Phase 0, implement XPC/identity/ACL foundations, catalog migrations,
operations/events, and atomic publication in their canonical owning phases. Back
up the untouched starting catalog before any automatic migration step, including
version 1 before version 1 to 2, and preserve/migrate the separate management
database, owner, and audit rows.

Known baseline commands:

Direct package build:

    /Applications/Xcode-27-beta-3.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift build --product PXEStudio

Direct package tests while the local beta Xcode/xcrun mismatch exists:

    SDKROOT=/Applications/Xcode-27-beta-3.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk DYLD_FRAMEWORK_PATH=/Applications/Xcode-27-beta-3.app/Contents/Developer/Platforms/MacOSX.platform/Developer/Library/Frameworks DYLD_LIBRARY_PATH=/Applications/Xcode-27-beta-3.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib /Applications/Xcode-27-beta-3.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --parallel

Universal unsigned development build:

    /Applications/Xcode-27-beta-3.app/Contents/Developer/usr/bin/xcodebuild -project PXEStudio.xcodeproj -scheme "PXE Studio" -configuration Debug -derivedDataPath .build/xcode-master-plan-check build "ARCHS=arm64 x86_64" ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO

The normal /usr/bin/swift path currently fails because the selected Xcode 27 beta
mixes arm64e xcrun with arm64 libxcrun. Do not weaken project build rules to hide
that external toolchain defect. The full project has passed an arm64-only unsigned
Debug build. A universal build reached the x86_64 link step but failed because
this beta installation contains arm64-only Swift compatibility and clang runtime
archive members. Install a complete stable Xcode before universal qualification;
do not drop x86_64 product support to accommodate the beta.

Execution method:

- Create a concise plan mapped to the canonical phases.
- Use subagents for bounded independent audits/implementations, but personally
  inspect and integrate every result.
- For each slice, reproduce or add the failing test first, implement the smallest
  complete fix, run narrow and full tests, inspect the app if user-facing, run
  git diff --check, then commit.
- Keep one integration line and do not accumulate an unreviewed mega-diff.
- Re-read the canonical plan before beginning each new phase.
- If a backend contract is missing, implement it before designing around fake UI
  state.

Native redesign requirements:

- Use the existing screenshots only as layout references: they visibly contain
  fabricated data and the minimum-size capture was inconclusive. If concepts need
  fixtures, use only the separately compiled, visibly labeled visual harness.
  Final comparisons must use production composition in the same disconnected or
  real-daemon state and identical viewport sizes.
- Create three distinct native Mac “Control Room 2.0” visual concepts and compare
  them at identical minimum, intermediate, standard, and ultrawide window sizes
  before broad UI buildout.
- Prefer table-first information density, restrained graphite/cyan/indigo,
  semantic status, fewer cards, one primary Start/Stop action, and a contextual
  inspector that collapses when irrelevant.
- Implement all routes, Library Sources/Downloads/Recipe Packs, the global
  Operations center, inspector, menu-bar popover, Settings, onboarding, sheets,
  alerts, and confirmations against real contracts.
- Replace the monolithic global store/busy flag with feature-scoped typed state and
  per-operation command state so unrelated work remains interactive.
- Verify loading, empty, disconnected, stale, partial failure, permission,
  unsupported, busy, error, large-data, keyboard, VoiceOver, increased contrast,
  reduced transparency/motion, light/dark appearance, largest text, long strings,
  pseudolocalization, and continuous-resize states.
- Add UI automation and screenshot regression coverage.

Completion behavior:

- Do not stop after writing another plan.
- Do not stop after Phase 0 if further safe in-repository phases can be completed.
- Continue through architecture, persistence, telemetry, profiles, sources,
  recipes, downloads, Windows, UI, lifecycle, hardening, automation, and release
  preparation.
- When hardware, credentials, or a real network is the only blocker, finish the
  code and exact runbook, mark that evidence gate blocked in the ledger, and move
  to the next independent phase.
- Never fabricate a successful boot, client, health reading, test result,
  signature, or release credential.

At each handoff report:

- current commit and worktree state
- phases and acceptance gates completed
- tests/builds run with exact results
- screenshots or runtime evidence for UI work
- blockers that truly require hardware, credentials, or a user decision
- the next exact implementation slice

The project is finished only when the definition-of-done checklist in the master
plan is satisfied with reproducible evidence.
