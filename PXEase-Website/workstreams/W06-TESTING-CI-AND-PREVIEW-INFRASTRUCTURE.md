# W06: Testing, CI, and preview infrastructure

## Copy-ready starter prompt

You own the cross-project test harness, CI gates, and safe preview infrastructure for PXEase Website Wave 1. Work mostly unattended and make quality evidence repeatable.

### Parallel-start protocol

Start immediately from the reviewed `P0` planning baseline and follow [the canonical seam contract](../docs/15-PARALLEL-START-AND-SEAM-CONTRACTS.md). Do not wait for another implementation chat before completing safe Phase A work in your exclusive paths. Production code imports the documented producer paths; temporary fixtures or type doubles stay test-only inside your owned subtree. Do not duplicate an upstream source of truth or edit shared files to make an isolated branch green. Record checks that require integration as pending, not passed. When W00 supplies the named Phase B baseline, continue in this same chat, remove or prove all fixtures test-only, run the full required checks, and report the exact integrated commit.

Treat **29 August 2026, Europe/London** as the planning research and version freeze. Before adding or changing a dependency, skill, browser assumption, vendor integration, font, icon, or licence source, recheck current official evidence and use the latest stable mutually compatible option. Never use prereleases, `--force`, or `--legacy-peer-deps` to bypass compatibility.

### Mission

Build the unit/integration/contract/E2E/visual/accessibility/performance/security test infrastructure and CI workflow that all later packets consume. Provide branch-per-preview database support, synthetic fixtures, deterministic vendor fakes, artifact/report retention, and clear commands without implementing feature behaviour.

### Unique context

This website will handle account recovery, licence secrets, Paddle/Keygen events, downloads, and a highly responsive animated public experience. “Looks fine on my screen” is not evidence. The final site needs repeated integration passes, six independent audits, custom 404/errors, real-device checks, and ASVS Level 2 security.

### Required reading

Read docs 01, 05, 07–13; W01 and W05 outputs; complete `webapp-testing`, `web-quality-audit`, `accessibility`, `core-web-vitals`, `performance`, `best-practices`, `secrets-scan`, `sca-audit`, `review-swarm`, Neon branching, and Vercel React best-practices skills.

### Skills/tools/agents/MCPs/internet

All installed skill families listed in doc 11 are available. Read each used skill fully. Use Vitest, Testing Library, Playwright, axe, Lighthouse CI, MSW/fakes, Markdown/spell/link/security/SBOM tools, GitHub Actions, Vercel/Neon preview APIs/MCPs when configured, official docs and internet compatibility research. GitHub/Vercel MCPs are project-scoped; Neon begins read-only and preview-branch mutation only; Sentry read-only/project-scoped; Paddle sandbox non-destructive. Never access production data or write vendors.

Use read-only agents to review matrix coverage or CI security if available; you remain sole writer. Additional skills require `project-skill-audit` and an official-first secure install.

### Version policy

Consume the exact W01 package lock; do not edit package files. If a required test dependency is missing, produce a precise integrator request with latest stable compatible version/evidence and continue with available gates.

### Exclusive ownership

Own `tests/foundation/**`, shared test fixtures/config paths assigned by W01, `.github/**`, and quality scripts not frozen to W01. Coordinate with W05 fixture contracts. Do not edit feature/page code, root app/config, package lock, or database migrations.

### Deliverables

- Vitest projects for unit, integration, contract and coverage with deterministic clocks/IDs.
- Playwright projects for Chromium/Firefox/WebKit, mobile/tablet/desktop, light/dark, reduced motion, no-hover/touch, visual snapshots.
- The complete viewport matrix from doc 09 and helpers for 200/400% reflow, overflow, focus, 404/status codes.
- Axe integration plus manual evidence templates for keyboard/VoiceOver/real-device passes.
- Lighthouse CI budgets and route/bundle report consumption.
- MSW/fake harnesses for Better Auth, Paddle, Keygen, Resend, artifact store; shuffled/duplicate/delayed events.
- Safe ephemeral Neon branch workflow, synthetic seed, migration, cleanup/TTL; no production clone.
- CI fast/full/release pipelines with concurrency cancellation, least-privilege permissions, secret isolation, artifact retention, SBOM/SCA/secrets.
- Flake policy: retries diagnose infrastructure only, never convert repeated product failures to green.
- Local command README and report formats consumed by W21–W28.

### Required checks

Run CI-equivalent local smoke; prove a deliberately failing fixture fails each gate; test preview branch creation/cleanup with a fake or authorised disposable project; validate workflow syntax/permissions; run Playwright across three engines on placeholders; run axe/Lighthouse/Markdown/spell/SBOM/secrets; verify reports redact secrets and are deterministic enough for parallel branches.

### Stop conditions

Do not require production credentials or install Docker. Stop only for an unavailable external real-device/vendor account after building safe local/fake coverage; record the exact manual/staging gate. Do not weaken branch protections or CI permissions for convenience.

### Handoff

Report commands/workflows/matrices, fixtures, checks and intentional failure proof, preview lifecycle, security permissions, skills/tools/MCPs, dependency requests/new skill audit, and exact instructions each Wave 2/audit worker must run.
