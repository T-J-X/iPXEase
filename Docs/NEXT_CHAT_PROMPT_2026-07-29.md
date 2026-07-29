# Paste this into the next Codex task

```text
You are continuing PXE Studio in /Users/terry/Documents/PXE as the primary
implementation agent under Goal Mode.

GOAL CONTRACT

Complete every canonical phase: preserve passed S0/S1, then finish S2–S13,
Q0–Q2, R0, and finally X0. R0 must produce a working personal application; X0
completes the post-1.0 competitive expansion. Keep working across automatic
continuations and context compactions while any safe in-scope implementation,
verification, design, emulation, documentation, recovery, or release work remains.

Do not mark the goal complete because a plan was written, code compiles, unit
tests pass, a prototype looks good, one phase closes, one VM boots, or a progress
report was produced. The goal is complete only when every required gate and both
definitions of done in the canonical master plan are satisfied with retained
evidence, the final native app is usable, and all intended changes are committed
on a clean local master.

If a lane needs Terry's physical action, credential, approval, or selection,
record the exact prerequisite and continue all independent lanes. Pause for Terry
only when that input is genuinely required for further progress; never convert an
external wait into a false completion claim.

Read this file completely before doing anything else:

/Users/terry/Documents/PXE/Docs/MASTER_PLAN_PXE_STUDIO_2026-07-29.md

Then read:

/Users/terry/Documents/PXE/Docs/REQUIREMENTS_LEDGER.md
/Users/terry/Documents/PXE/Docs/design/PXE_STUDIO_DESIGN_SYSTEM.md
/Users/terry/Documents/PXE/Docs/PHASE0_PHYSICAL_IPV4_TEST_PLAN.md
/Users/terry/Documents/PXE/Docs/validation/RECOVERY_BASELINE_2026-07-29.md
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

1. At task start, inspect the complete Available Skills catalog supplied by the
   runtime. Before each phase, repeat a phase-to-skill routing check because
   exported or installed skills may have changed.
2. Select every relevant available skill, read its SKILL.md completely before
   acting, follow its required linked references, and announce why it is in use.
3. Use product-design:index/audit/ideate, imagegen, and computer-use for the native
   UI capture/concept/selection/verification workflow.
4. Use Apple's exported Xcode 27 SwiftUI skills for native implementation.
5. Use browser research only against primary/official sources.
6. Use codex-security threat-model, security-diff-scan, fix-finding, validation,
   and hardening skills at the phases where their contracts apply.
7. Use PDF, visualization, documents, GitHub, or CI skills only when their actual
   artifact or workflow is in scope.
8. Do not invoke unrelated skills merely to increase a count. Record why an
   apparently relevant skill is not applicable.
9. Do not use web-app, React, shadcn, Sites, Vercel, Cloudflare, Stripe, Supabase,
   email, calendar, or model-training skills for this native local Mac product
   unless Terry explicitly changes scope.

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

Phase-completion loop after S2:

1. Re-read the canonical contract for the next phase.
2. Inventory current implementation and evidence without trusting status prose.
3. Write or tighten the gate tests before claiming completion.
4. Implement the smallest coherent production slice with no dummy data.
5. Run focused, full-regression, build, archive/content, security, and runtime
   checks in proportion to the phase.
6. Retain the required evidence and update the plan in the same commit.
7. Move immediately to the next executable phase.
8. Continue in order through S3, S4, S5, S6, S7, S8, S9, S10, S11, S12, S13,
   Q0, Q1, Q2, R0, and X0. Parallelize independent lanes without violating their
   dependencies.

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

Progress reports do not end the goal. After each report, continue automatically
with the next executable action unless Terry must supply a genuinely blocking
physical action, credential, approval, or visual selection.

Before marking the Goal Mode objective complete, prove all of the following:

- every phase row is closed at its required evidence level;
- the Definition of Done for Terry's personal 1.0 is fully satisfied;
- the X0 competitive tracks selected by the canonical plan are complete under
  their repeated backend/durable-model/threat-model/recovery/native-UI/test/VM/
  physical/documentation contract;
- the final app is built at a recorded path and can be launched and used;
- production contains no fixture data or hidden demo composition;
- all tests, qualification evidence, release checks, and documentation agree;
- local master is clean and contains every intended commit;
- anything not proven is explicitly unsupported and cannot masquerade as a
  completed phase.

Begin now with the read-only truth checks and toolchain baseline, then continue
through the entire phase-completion loop.
```
