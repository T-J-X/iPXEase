# PXE Studio Goal Mode — start here

Use this page to start the long-running completion task. It separates the Goal
Mode objective, the task prompt, the files Codex needs, external prerequisites,
and the skill-routing contract.

## 1. Goal Mode objective

Paste this into the Goal Mode objective field:

```text
Complete PXE Studio from the recovered S0/S1 baseline through every remaining
canonical phase: S2–S13, Q0–Q2, R0, and then X0. Deliver a truthful, polished,
native SwiftUI macOS application that Terry can actually use to import verified
media, run PXE services safely, network-boot the declared VM and physical ASUS
paths, and reach each advertised installer/live/recovery entrypoint. Do not mark
this goal complete for plans, partial phases, precursor code, passing unit tests
alone, or a UI prototype. Completion requires every phase gate and the definitions
of done in Docs/MASTER_PLAN_PXE_STUDIO_2026-07-29.md, retained evidence, a clean
committed master, and a usable final application. Continue across automatic
turns/compactions, work on independent lanes when one lane is externally blocked,
and request Terry's intervention only for genuinely necessary physical,
credential, approval, or visual-selection steps.
```

Do not set a small token budget for this goal. It is a multi-phase implementation,
qualification, UI, physical-testing, and release programme.

## 2. Task prompt

Paste the entire contents of
[`NEXT_CHAT_PROMPT_2026-07-29.md`](NEXT_CHAT_PROMPT_2026-07-29.md)
as the first task message after enabling Goal Mode.

## 3. Files to attach

### When the task can access `/Users/terry/Documents/PXE`

No file attachment is technically required. Paste the task prompt and keep the
repository path available. Codex can read the canonical files directly, which
avoids stale attachment copies.

If the interface encourages attachments, attach exactly these six:

1. [`NEXT_CHAT_PROMPT_2026-07-29.md`](NEXT_CHAT_PROMPT_2026-07-29.md)
2. [`MASTER_PLAN_PXE_STUDIO_2026-07-29.md`](MASTER_PLAN_PXE_STUDIO_2026-07-29.md)
3. [`REQUIREMENTS_LEDGER.md`](REQUIREMENTS_LEDGER.md)
4. [`design/PXE_STUDIO_DESIGN_SYSTEM.md`](design/PXE_STUDIO_DESIGN_SYSTEM.md)
5. [`PHASE0_PHYSICAL_IPV4_TEST_PLAN.md`](PHASE0_PHYSICAL_IPV4_TEST_PLAN.md)
6. [`validation/RECOVERY_BASELINE_2026-07-29.md`](validation/RECOVERY_BASELINE_2026-07-29.md)

The prompt instructs Codex to read the live copies again before changing code.

### Useful supporting files Codex should read from the repository

- [`../README.md`](../README.md)
- [`Architecture.md`](Architecture.md)
- [`Development.md`](Development.md)
- [`Security.md`](Security.md)
- [`SERVICE_IDENTITY_RUNBOOK.md`](SERVICE_IDENTITY_RUNBOOK.md)
- [`product/DATA_AND_STORAGE_ARCHITECTURE.md`](product/DATA_AND_STORAGE_ARCHITECTURE.md)
- [`product/DOWNLOAD_PROVIDER_SPEC.md`](product/DOWNLOAD_PROVIDER_SPEC.md)
- [`product/RECIPE_PACK_SPEC.md`](product/RECIPE_PACK_SPEC.md)
- [`product/WIFI_IPV6_RESEARCH.md`](product/WIFI_IPV6_RESEARCH.md)
- [`design/PXE_STUDIO_VISUAL_AUDIT.md`](design/PXE_STUDIO_VISUAL_AUDIT.md)

Codex should load supporting files when their phase begins, rather than stuffing
all of them into the first context window.

### Do not attach

- the six ISO files;
- VM disks, packet captures, build products, or raw evidence bundles;
- the superseded July 26/28 plans, prompts, audits, or handoffs;
- private signing keys, passwords, notary credentials, recovery codes, serial
  numbers, or provisioning identifiers.

The ISOs stay at `/Users/terry/Documents/ISOS`. Evidence stays under
`/Users/terry/Documents/PXE-Evidence/`.

## 4. How the task learns and uses skills

The runtime's Available Skills catalog is authoritative and may change between
tasks. A static pasted list cannot grant a missing skill. The task prompt therefore
requires a fresh skill preflight at startup and before each phase:

1. inspect the skills supplied by the new task;
2. map the phase to every relevant available skill;
3. read each selected `SKILL.md` completely before acting;
4. follow its linked required references;
5. announce why the skill is being used;
6. record missing required skills and install/export them only through supported
   mechanisms;
7. do not invoke unrelated skills merely to inflate a count.

Expected routing:

| Work | Skills/capabilities to use when available |
|---|---|
| Native product audit and visual selection | `product-design:index`, `product-design:audit`, `product-design:ideate` |
| Three grounded visual directions/assets | `imagegen` plus Product Design context |
| Launching/capturing/testing the macOS app | `computer-use:computer-use` and native Xcode/XCUI tools |
| SwiftUI implementation | Apple's exported Xcode 27 SwiftUI skills |
| Current technical research | browser skill, restricted to official/primary sources |
| Phase threat models | `codex-security:threat-model` |
| Security-sensitive diffs | `codex-security:security-diff-scan` |
| Finding remediation and proof | `codex-security:fix-finding`, then `codex-security:validation` |
| Release hardening | `codex-security:propose-security-hardening` and targeted validation |
| PDF specifications | `pdf:pdf` only when an applicable PDF must be read |
| GitHub/CI | GitHub skills only if a remote operation or CI task is actually authorized |
| Diagrams/reports | visualization/document skills only when they materially improve an artifact |

Web-app, shadcn, React, Sites, Vercel, Cloudflare, Stripe, Supabase, email,
calendar, and unrelated AI-training skills do not apply to this native local Mac
application unless the product scope is deliberately changed. “Use all skills”
means all relevant skills, not every installed plugin.

After installing the matching Xcode, export Apple's current skills:

```sh
xcrun agent skills export --replace-existing \
  ~/Library/Developer/Xcode/CodingAssistant/codex/skills/__xcode
```

The task must re-run skill discovery after export.

## 5. What Codex may need from Terry

Most implementation can proceed autonomously. These gates can require direct user
participation or secrets that must not be pasted into source files:

- selecting one of the three grounded UI directions;
- approving helper installation in System Settings;
- putting the ASUS into its requested BIOS/UEFI network-boot mode;
- connecting the controlled wired topology to `en7`;
- confirming that no valuable client disk is attached before a boot test;
- providing access to Apple Developer ID/notarization credentials through the
  normal local keychain workflow;
- allowing the 24-hour soak to remain running;
- supplying any legitimately licensed media that is not already present.

Codex must continue every independent lane before pausing for one of these. It must
not mark the overall goal complete because an external step is waiting.

## 6. Completion meaning

There are two milestones:

1. **Working personal product — R0:** the native app is usable, truthful, polished,
   and accepted through its declared local, VM, physical, lifecycle, and release
   gates.
2. **Every phase complete — X0:** after R0, the scoped competitive expansion tracks
   are implemented and individually proven under the same backend, recovery,
   security, UI, VM/physical, and documentation contract.

A plan, report, screenshot, unit-test pass, unsigned build, or single VM boot is
progress—not completion.
