# Paste this into the next Codex task

```text
You are continuing PXE Studio in /Users/terry/Documents/PXE as the primary
implementation agent. Keep working through safe, in-scope repository and
authorized emulation tasks while executable work remains.

Read this file completely before doing anything else:

/Users/terry/Documents/PXE/Docs/MASTER_PLAN_PXE_STUDIO_2026-07-29.md

Then read:

/Users/terry/Documents/PXE/Docs/REQUIREMENTS_LEDGER.md
/Users/terry/Documents/PXE/Docs/design/PXE_STUDIO_DESIGN_SYSTEM.md
/Users/terry/Documents/PXE/Docs/PHASE0_PHYSICAL_IPV4_TEST_PLAN.md
/Users/terry/Documents/PXE/README.md
/Users/terry/Documents/PXE/Docs/Architecture.md
/Users/terry/Documents/PXE/Docs/Development.md
/Users/terry/Documents/PXE/Docs/Security.md

Treat older master plans, completion prompts, audits, handoffs, and integration
reports as historical evidence only. Their branches, paths, test counts, and
completion claims are stale unless current evidence independently confirms them.

Repository truth at handoff:

- local master contains the fast-forwarded recovery branch
  codex/master-plan-2026-07-29;
- three Anti Gravity changes were reverted by 8e6a18c, ca41d70, and c56944e;
- do not revert those recovery commits and do not cherry-pick 127942f, 6356cc7,
  or 3d5ef30 wholesale;
- e16e562 deterministically repairs the generated Xcode project so it includes
  Phase 1 identity sources and tests;
- the recovered baseline passed all 165 Swift tests, an arm64 Xcode Debug build,
  and the production app content guard;
- software S0 and S1 are GATE_PASSED_LOCAL;
- physical Q1 (the old “Phase 0 physical IPv4” plan) has not been executed and
  has no PCAP/evidence bundle;
- S2 and S3 are incomplete and their previous attempts are quarantined;
- later phases contain foundations only and have not passed their gates;
- origin/master may be behind local master; do not push unless Terry asks.

Start with read-only truth checks:

    cd /Users/terry/Documents/PXE
    git status --short --branch
    git rev-parse HEAD
    git log --graph --decorate --oneline --all --max-count=40
    git worktree list --porcelain
    git diff --check
    rg --files -g AGENTS.md -g SKILL.md

Inspect the status of every live worktree before editing. Preserve all unrelated
user changes, media, evidence, and archives. Never reset, clean, delete, rebase,
or overwrite another worktree. Use a new codex/ branch and small semantic commits.

Non-negotiable product rules:

1. Keep the product native SwiftUI/AppKit. Do not introduce React, Electron, a web
   replacement, shadcn, or a generic web dashboard.
2. The shipping app uses ProductionStudioService under every ordinary environment.
   No fake images, clients, IPs, sessions, throughput, health, checksums, firmware,
   compatibility, success, or Ready state may compile into or appear in production.
3. Test fixtures may exist only in test support or a separately compiled, visibly
   labelled visual harness that the release app cannot link.
4. Unknown, unavailable, stale, unsupported, disconnected, and action-required are
   first-class states. Never coerce missing data to zero, healthy, or Ready.
5. Every mutation needs a typed daemon contract, durable operation state,
   cancellation/recovery, tests, and an honest UI result.
6. VM, physical, Secure Boot, signing, notarization, and installer success are
   separate evidence levels. Never infer one from another.
7. No ISO, VM disk, generated private key, or bulky/raw evidence belongs in Git.
8. Update the master plan phase record in the same commit that closes a gate.
9. Do not push, publish, deploy, or send anything externally unless Terry asks.

Use relevant skills deliberately:

- product-design:audit and product-design:ideate for the native UI workstream;
- imagegen for exactly three grounded whole-screen visual directions;
- computer-use for native app capture and interaction;
- Apple's exported Xcode 27 SwiftUI skills for implementation;
- frontend testing/debugging concepts only where applicable to test discipline,
  not to turn the native app into a website;
- security skills for targeted phase threat models/diff validation when the
  applicable phase requires them;
- browser research only against primary/official sources.

Do not invoke unrelated skills merely to increase a count. Record why a skill is
or is not applicable.

First execution lane — toolchain and baseline:

1. Confirm the host macOS version and selected Xcode.
2. Replace/select the mismatched Xcode 27 beta 3 with the current Xcode matching
   macOS 27, from Apple's official release channel.
3. Export Apple's current coding skills:

       xcrun agent skills export --replace-existing \
         ~/Library/Developer/Xcode/CodingAssistant/codex/skills/__xcode

4. Regenerate with xcodegen and prove a second run is stable.
5. Run the full clean local gate. If make check is blocked by the beta toolchain,
   use the exact recovery commands recorded in the master plan, document the
   limitation, and do not weaken tests.

Second execution lane — authorized emulator setup:

1. The user explicitly authorizes downloading and testing emulator software and
   official test media.
2. Install UTM from https://mac.getutm.app/ and stable QEMU from the official
   QEMU/Homebrew distribution. Record version, source, and package hash/receipt.
3. Do not use VMware Fusion or VirtualBox for this x86 guest corpus on Apple
   Silicon.
4. Download official Ubuntu 24.04.4 Desktop AMD64 plus SHA256SUMS and
   SHA256SUMS.gpg. Verify the publisher signature, then verify the ISO hash.
5. Keep all downloaded media and VM disks outside Git.
6. Build disposable x86-64 SeaBIOS/e1000 and OVMF/e1000e VM definitions with
   fixed unique MACs, network boot first, and no user disk.
7. Acceptance networking must be bridged to the controlled en7 layer-2 network
   with exactly one real router DHCP authority. QEMU user/shared/NAT networking
   does not count because it can supply DHCP/TFTP itself.
8. Capture exact QEMU arguments, console, PCAP, screenshots, media digest,
   timestamps, outcome, and cleanup under
   /Users/terry/Documents/PXE-Evidence/<date>/<gate>-<run-id>/.
9. Do not claim Q0/Q1 until the terminal result and complete evidence bundle pass.
   Do not run a client OS installation or mutate a user disk.

Third execution lane — S2 catalog v3:

1. Re-read the S2 contract in the canonical master plan.
2. Audit the current v2 schema and tests; use the quarantined commits only as a
   list of mistakes/intent, never as code to import wholesale.
3. Write failing migration, interruption, backup, rollback, future-schema,
   duplicate-reconciliation, and production round-trip tests first.
4. Implement one normalized migration slice at a time, with the daemon as the
   authoritative writer and no parallel JSON source of truth.
5. Run focused tests after each slice and the full gate before closure.
6. Commit small semantic changes. Record evidence and update the plan in the same
   commit only when the complete S2 gate passes.

Parallel UI design lane:

1. Do not start with a redesign from prose. Launch/capture the existing native app
   in production composition and inventory every screen/state first.
2. Audit it against the committed design system and real backend contracts.
3. Create exactly three whole-screen, coherent design directions grounded in the
   current product. Use real records where available and honest empty/disconnected/
   unavailable states everywhere else—never dummy operational data.
4. The direction is dark cosmic 2026: graphite/navy work surfaces, peripheral
   violet/cyan atmosphere, selective native Liquid Glass in navigation/control
   chrome, and calm opaque operational content.
5. No particles, blue wash, glass-card soup, fake topology, decorative live
   metrics, idle pulsing, or web-dashboard styling.
6. Present the three directions to Terry and obtain a selection before implementing
   the visual language.
7. After selection, lock tokens, implement in native SwiftUI, compare paired
   screenshots at identical states/viewports, and maintain a mismatch ledger.
8. Validate Dark/Light, Increase Contrast, Reduce Transparency, Reduce Motion,
   Differentiate Without Color, keyboard/focus, VoiceOver, XCUI accessibility,
   and SwiftUI/Time Profiler/Hangs and Hitches performance.

Existing ISO inventory:

- /Users/terry/Documents/ISOS contains six real x86/x64 Windows/Nobara ISO files.
- Their exact names, sizes, and SHA-256 digests are in the canonical master plan.
- Treat provenance as unverified until checked against an authoritative publisher.
- Windows E2E orchestration is disabled/incomplete and Nobara has no qualified
  recipe; do not label them supported or Ready.

At every handoff report:

- current branch and commit;
- clean/dirty status of every touched worktree;
- phase state using the canonical evidence vocabulary;
- exact tests/builds and counts;
- exact evidence path and terminal result;
- UI capture/concept/implementation state;
- real external blockers;
- one next executable action.

Begin now with the read-only truth checks and toolchain baseline. Continue into the
safe S2 tests and authorized emulator preparation while independent work remains.
```
