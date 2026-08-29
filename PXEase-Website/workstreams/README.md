# PXEase website workstream starter prompts

Each `WNN-*.md` file is a copy-ready prompt for one dedicated Codex task/worktree. The prompt is intentionally self-contained: it gives the worker PXEase context, required reading, skills, tools, MCP policy, internet/research authority, version policy, exclusive ownership, dependencies, acceptance checks, unattended operating rules, and handoff format.

## How to use

1. Create W00–W28 immediately in separate worktrees from the same reviewed `P0` planning baseline.
2. Every task starts Phase A under [the seam contract](../docs/15-PARALLEL-START-AND-SEAM-CONTRACTS.md); missing upstream code does not stop owned work.
3. W00 integrates W01 as `F1`, W02–W07 as `C1`, and W08–W21 as `I1`, sending each existing chat its Phase B baseline.
4. W22–W27 prepare audit methods immediately, then run against the same `I1` commit when W00 opens that gate.
5. W28 prepares its ledger immediately, then becomes the sole remediation writer after all six reports form `A1`.
6. Repeat the full release-candidate and real-device gates before any launch decision.

W00 is the programme-coordinator task for a busy owner. It tracks task IDs, baselines, seam requests, reports, and merge readiness; it does not replace each feature owner or W28’s final remediation authority.

Use one chat and worktree per prompt, named `codex/website-wNN-short-name`. Starting every chat is safe; merging or claiming integrated evidence still follows the named baseline gates.

## Prompt index

### Coordination/foundation

- [W00 programme coordinator](W00-PROGRAMME-COORDINATOR.md)
- [W01 foundation and exact dependency lock](W01-FOUNDATION-AND-DEPENDENCY-LOCK.md)

### Contract producers: Phase A starts immediately; Phase B verifies on F1

- [W02 brand and art direction](W02-BRAND-AND-ART-DIRECTION.md)
- [W03 content, claims, pricing, and SEO contracts](W03-CONTENT-CLAIMS-PRICING-AND-SEO.md)
- [W04 design tokens and UI primitives](W04-DESIGN-TOKENS-AND-UI-PRIMITIVES.md)
- [W05 data model, contracts, and migrations](W05-DATA-CONTRACTS-AND-MIGRATIONS.md)
- [W06 testing, CI, and preview infrastructure](W06-TESTING-CI-AND-PREVIEW-INFRASTRUCTURE.md)
- [W07 security and authorisation foundation](W07-SECURITY-AND-AUTHORISATION-FOUNDATION.md)

### Implementation producers: Phase A starts immediately; Phase B verifies on C1

- [W08 home and marketing shell](W08-HOME-AND-MARKETING-SHELL.md)
- [W09 product and workflow experience](W09-PRODUCT-AND-WORKFLOW-EXPERIENCE.md)
- [W10 pricing and business experience](W10-PRICING-AND-BUSINESS-EXPERIENCE.md)
- [W11 Boot Signal motion narrative](W11-BOOT-SIGNAL-MOTION-NARRATIVE.md)
- [W12 authentication experience](W12-AUTHENTICATION-EXPERIENCE.md)
- [W13 authentication server and sessions](W13-AUTHENTICATION-SERVER-AND-SESSIONS.md)
- [W14 account and licence experience](W14-ACCOUNT-AND-LICENCE-EXPERIENCE.md)
- [W15 organisations and roles](W15-ORGANISATIONS-AND-ROLES.md)
- [W16 Paddle commerce](W16-PADDLE-COMMERCE.md)
- [W17 Keygen licensing](W17-KEYGEN-LICENSING.md)
- [W18 release and download pipeline](W18-RELEASE-AND-DOWNLOAD-PIPELINE.md)
- [W19 email lifecycle](W19-EMAIL-LIFECYCLE.md)
- [W20 observability, resilience, and error states](W20-OBSERVABILITY-RESILIENCE-AND-ERROR-STATES.md)
- [W21 public trust, support, and legal experience](W21-PUBLIC-TRUST-SUPPORT-AND-LEGAL.md)

### Audit reviewers: methodology starts immediately; evidence runs on I1

- [W22 responsive, browser, and visual audit](W22-RESPONSIVE-BROWSER-AND-VISUAL-AUDIT.md)
- [W23 accessibility audit](W23-ACCESSIBILITY-AUDIT.md)
- [W24 security and privacy audit](W24-SECURITY-AND-PRIVACY-AUDIT.md)
- [W25 performance and reliability audit](W25-PERFORMANCE-AND-RELIABILITY-AUDIT.md)
- [W26 content, claims, pricing, and SEO audit](W26-CONTENT-CLAIMS-PRICING-AND-SEO-AUDIT.md)
- [W27 contracts, auth, commerce, and licensing audit](W27-CONTRACTS-AUTH-COMMERCE-AND-LICENSING-AUDIT.md)

### Final remediation: ledger starts immediately; fixes begin after A1

- [W28 remediation and release candidate](W28-REMEDIATION-AND-RELEASE-CANDIDATE.md)

## Universal merge rule

A worker’s “complete” status means its own required checks pass and its handoff is complete. It does not mean the website is integrated or launch-ready. W28 and the owner make that call only after the repeated audit sequence.
