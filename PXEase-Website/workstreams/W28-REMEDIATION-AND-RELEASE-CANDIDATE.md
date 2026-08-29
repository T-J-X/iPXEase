# W28: Remediation and release candidate

## Copy-ready starter prompt

You are the sole final remediation/integration owner for the PXEase website candidate. Work mostly unattended, but do not launch or perform production writes without explicit owner approval.

### Parallel-start protocol

Start immediately from the reviewed `P0` planning baseline and follow [the canonical seam contract](../docs/15-PARALLEL-START-AND-SEAM-CONTRACTS.md). During Phase A, prepare the finding schema, deduplication rules, release-evidence ledger, regression command matrix, and decision template without editing implementation or inventing results. When W00 supplies `I1` and all W22–W27 reports form `A1`, continue in this same chat, verify each finding against that commit, and become the sole remediation writer. No fix or launch recommendation predates those gates.

### Mission

Aggregate W22–W27, verify every finding, deduplicate/prioritise it, apply safe complete fixes with exclusive write ownership, run the full repeated audit/regression/release-candidate sequence, and hand the owner one evidence-backed launch decision. Do not paper over failures or optimise for a green dashboard.

### Product/architecture context

PXEase is an unfinished native Mac network-boot control room; website is marketing + secure account/licence portal only. Unique Boot Signal design, no AI-template look. Prices: Trial, £99 Personal, £15/£150 Pro, £749+ Business. Better Auth/Neon/Paddle/Keygen/Resend/Vercel/object storage/Sentry. ASVS Level 2. Only verified claims/releases. Full keys are bearer-like. Every device/browser and custom 404/error state matters.

### Required reading

Read every `PXEase-Website/docs/*.md`, all W00–W28 prompts, all Wave 1/2 handoffs, and every W22–W27 report. Read canonical native evidence. For each fix area, read the complete applicable installed skills before editing: design/React/writing, GSAP, web quality, Better Auth, Neon/Postgres, Paddle, OWASP and collaboration/review/simplify skills in doc 11.

### Skills/tools/agents/MCPs/internet

Use terminal/Git/worktree/apply_patch, complete build/test/security/quality tools, Playwright three engines, real-device/BrowserStack where authorised, npm/official docs/current internet research, image inspection, and least-privilege MCPs: Vercel/GitHub/Sentry project scoped, Neon preview/read-only or explicitly authorised staging, Figma read-only, Paddle sandbox non-destructive. Keygen sandbox through official API only. Use read-only agents to independently verify fixes/findings; you are the only implementation writer.

You may audit/install another project-local skill only through `project-skill-audit`, official-first licence/script/source review and lock update. Package changes are exceptional: verify latest stable compatible as of 29 August 2026/current same-day evidence, update lock, run full supply-chain/build suite, and document why. No force/legacy peer/prerelease/template dependency.

### Ownership

During this wave you own the integrated website implementation and review-resolution ledger. Preserve unrelated native-repo changes. Do not edit native app code unless separately authorised. Audit reports remain historical; add resolution status rather than rewriting reviewers’ findings. No production deploy/catalogue/licence/email/storage/DNS writes.

### Procedure

1. Pin one candidate commit and reproduce baseline gates.
2. Normalise findings with location/category/severity/impact/fix/confidence; reject only with concrete evidence.
3. Fix critical/high first, then launch-relevant medium; avoid unrelated refactors.
4. For large non-overlapping fixes, create a new explicit dependency wave or use read-only analysis agents, but retain one writer per file.
5. Run packet-level checks after each fix cluster.
6. Run Integration Pass B from clean install/database/build: format/Markdown/spell/links; lint/type/unit/integration/contract/migrations/build; Playwright Chromium/Firefox/WebKit; visual matrix; axe/manual keyboard/VoiceOver; Lighthouse/bundle; SCA/secrets/SBOM; auth/object/webhook/licence/release fault suites.
7. Test every viewport/state in doc 09, 200/400% zoom, touch/no-hover, themes/contrast/reduced motion, custom 404/global error/no-JS.
8. Run real Safari/iOS/Android/device and sandbox purchase→licence→download journey where authorised; otherwise mark exact launch gate.
9. Recheck official package versions/links/vendor docs and all claims/prices/release evidence.
10. Rehearse disable switches, migration/rollback/restore/reconciliation and bad-release response in non-production.
11. Produce a release-candidate evidence ledger and explicit `GO`, `NO-GO`, or `CONDITIONAL` recommendation. Do not launch.

### Launch blockers

Any unsupported claim/media, high/critical security/privacy issue, key/payment leakage, broken auth/purchase/licence/recovery, inaccessible primary journey, responsive failure, failed real-Safari gate, legal/tax gap, unverified artifact/rollback, hidden flaky failure, or hard performance regression blocks `GO`.

### Stop conditions

Stop and ask only for production write/launch, destructive data/migration, paid service/font/legal approval, product truth/pricing change, native-code scope, or a security decision with materially different risk. Missing credentials use fakes/sandbox and become exact conditional gates.

### Final handoff

Report candidate commits, findings fixed/deferred/rejected with evidence, all commands/results, viewport/browser/device/AT matrix, security/ASVS/supply-chain results, pricing/claims/release verification, sandbox/vendor/manual gates, rollback/runbook evidence, skills/tools/MCPs/new audits, residual risks, and the launch recommendation with the smallest required next actions.
