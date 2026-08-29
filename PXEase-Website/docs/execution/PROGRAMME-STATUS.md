# IPXEase website programme status

<!-- cspell:words IPXEase ipxease tsgolint Turbopack -->

## Snapshot authority

- Snapshot date: 29 August 2026, Europe/London.
- Project: `IPXEase Website` (`20d78c74-bae0-4795-8742-7dcd29fcca1e`).
- Saved project path: `/Users/terry/Documents/PXE/PXEase-Website`.
- Immutable planning baseline `P0`: `275b000c155a097966ef8503d9f633d9c84f308a` from `codex/website-p0`.
- Coordinator branch: `codex/website-w00-programme-coordinator`.
- Owner naming override: the canonical product and app name is `IPXEase`, superseding the `PXEase` name in P0. The old token may remain only in immutable repository/worktree paths, branch metadata, commit history, or source citations needed for traceability.
- `Codex` is prohibited from shipped/runtime source, product content, identifiers, comments, fixtures, snapshots, and generated assets. Existing `codex/*` branch names, task metadata, and `.codex/worktrees` paths are coordination infrastructure, not product code.
- Domain policy: retain `pxease.com` only as the frozen external infrastructure host until the owner supplies a controlled replacement domain; do not invent or assume `ipxease.com`. Internal product namespaces use `IPXEase`/`ipxease`.
- All W00-W28 worktrees were independently checked at the exact `P0` commit with no tracked or untracked changes before implementation began.
- All task hosts are `local`. All W01-W28 tasks are existing user-owned tasks; do not create replacements.
- Public release state remains `prelaunch`. Native local tests, helper operation, generated menus, and historical captures do not prove a customer release or broad client compatibility.

## Baseline ledger

| Baseline | Exact commit | Environment | Status | Required evidence |
| --- | --- | --- | --- | --- |
| `P0` | `275b000c155a097966ef8503d9f633d9c84f308a` | local planning worktrees | accepted | reviewed plan, prompts, skill lock, and seam contract |
| `F1` | pending | pending | not established | W01 narrow commit integrated; clean install, dependency graph, lint, type, unit, build, security and foundation smoke pass |
| `C1` | pending | pending | not established | W02 -> W03 -> W04 -> W05 -> W07 -> W06 integrated on F1 with contract gate green |
| `I1` | pending | pending | not established | W08-W21 integrated by declared risk clusters with the complete implementation gate green |
| `A1` | pending | pending | not established | W22-W27 reports all test the same exact I1 commit and environment |
| `RC1` | pending | pending | not established | W28 remediation and repeated Integration Pass B evidence |

No later baseline is implied by a worker-local pass. The exact integrated commit and environment must be written here before a Phase B wake-up is sent.

## Live task registry

`Last credible checks` records evidence independently observed by W00, not unverified worker prose. Phase A implementation packets remain in progress; the audit/remediation packets listed as awaiting `I1` have only completed candidate-gated methodology or ledger work and do not constitute `A1`.

| Packet | Existing task ID | Worktree | Branch / base | Parallel status | Packet commit | Last credible checks | Blocker |
| --- | --- | --- | --- | --- | --- | --- | --- |
| W00 | `01a04c96-bd33-7b72-8f8f-ae0b3935150e` | `/Users/terry/.codex/worktrees/f85f/PXE/PXEase-Website` | `codex/website-w00-programme-coordinator` / P0 | `phase_a_in_progress` | `1b5b43226686ac7f95821a9244bb741e4b3a5483` through `5e61923` | P0/clean check; mandated architecture/native/ownership reading complete; registry, Oxc, naming, and implementation-review checkpoints committed | none |
| W01 | `01a04c97-37ef-70b3-bf43-569f7989ef3e` | `/Users/terry/.codex/worktrees/db15/PXE/PXEase-Website` | `codex/website-w01-foundation` / P0 | `phase_a_complete_awaiting_baseline` | `fdd2744acad4ef48983089aa6a5b0e9b795065c2` | exact P0 parent and 31 owned files; clean tree; official Node checksum and npm integrity; clean `npm ci` with only approved lifecycle scripts; exact graph/peer/engine checks; format, Markdown, spelling, type-aware Oxlint, strict TypeScript, tests, Turbopack/webpack builds, bundle, source/build secrets, browser smoke, SCA and 1,405-component SBOM reproduced under Node 26.8.1/npm 12.0.2 | integrate and rerun before naming `F1` |
| W02 | `01a04c97-3792-7d20-84a9-8f29fc7d471f` | `/Users/terry/.codex/worktrees/408e/PXE/PXEase-Website` | `codex/website-w02-brand-art-direction` / P0 | `phase_a_complete_awaiting_baseline` | `216522f85c3f1cd2e82d4bd2e40304c210380fc2` through `aa530c2b0ec142b69ca06263e87a6804b20983f4` | exact P0 ancestry; 51 files confined to owned paths; clean tree; diff, XML/security, 26/26 manifest, source hash, raster dimensions, naming, accessibility/API, Markdown, and visual-icon checks reproduced | integrate after `F1`; package-backed type/Oxlint/component/build gates pending |
| W03 | `01a04c97-35b8-7b10-aadc-f03d23f153f8` | `/Users/terry/.codex/worktrees/2bf6/PXE/PXEase-Website` | `codex/website-w03-content-truth` / P0 | `phase_a_complete_awaiting_baseline` | `3bd8e3f931cf9124addf2ce485a35f14687f6281` through `0608352ae85e385fad18294b792084073dcd53a6` | exact P0 ancestry; 28 owned files plus narrow corrections; clean tree; diff, 21-file syntax, route/claim/native-truth, pricing, naming, MDX/Markdown, legal/release/media fail-closed, and canonical-domain checks reproduced | integrate after `F1`; exact package tests and DNS/deployment validation pending; downstream W09 adapter correction does not alter the producer contract |
| W04 | `01a04c97-35b8-7b10-aadc-f0567945fbaa` | `/Users/terry/.codex/worktrees/8e8e/PXE/PXEase-Website` | detached at P0; create `codex/website-w04-*` before commit | `phase_a_in_progress` | pending | P0/clean check; active locked-skill resolution only | none |
| W05 | `01a04c97-37ef-70b3-bf43-5653cf55686f` | `/Users/terry/.codex/worktrees/622d/PXE/PXEase-Website` | detached at P0; create `codex/website-w05-*` before commit | `phase_a_in_progress` | pending | P0/clean check; active schema/skill preflight only | none |
| W06 | `01a04c97-37ef-70b3-bf43-566bf8d8fd86` | `/Users/terry/.codex/worktrees/9b25/PXE/PXEase-Website` | detached at P0; create `codex/website-w06-*` before commit | `phase_a_in_progress` | pending | P0/clean check; active test-infrastructure preflight only | none |
| W07 | `01a04c97-37ef-70b3-bf43-56bf542a8bb0` | `/Users/terry/.codex/worktrees/8030/PXE/PXEase-Website` | detached at P0; create `codex/website-w07-*` before commit | `phase_a_in_progress` | pending | P0/clean check; active security-reference preflight only | none |
| W08 | `01a04c97-37cf-70a0-a73f-655de013dc41` | `/Users/terry/.codex/worktrees/5654/PXE/PXEase-Website` | detached at P0; create `codex/website-w08-*` before commit | `phase_a_in_progress` | pending | P0/clean check; active seam/skill preflight only | none |
| W09 | `01a04c97-7609-7203-840d-001dd3c335dd` | `/Users/terry/.codex/worktrees/d069/PXE/PXEase-Website` | `codex/website-w09-product-workflow` / P0 | `phase_a_correction_required` | `0191d874a3b8aeab5226b95bd03b25bbd6fcc2c1` through `d268838972b2a10537f649f24cb258169a0a4b61` | exact P0 ancestry; 25 owned files; clean tree; import correction, diff, evidence tests, formatting, naming, asset/import, fixture-isolation, and token-seam checks reproduced | direct W03 path is fixed, but W09's presentation model indexes fields absent from the actual W03 assembled documents; owner-scoped adapter and real-producer test required |
| W10 | `01a04c97-7421-79b1-b436-5c2d0a14dd32` | `/Users/terry/.codex/worktrees/7cc6/PXE/PXEase-Website` | `codex/website-w10-pricing-business` / P0 | `phase_a_correction_required` | `b61287bcfe047b4910bba9ae0b1baa4adf65bde0` | exact P0 parent; 32 files confined to owned routes/subtree; clean tree; diff, 19 isolated tests, formatting, naming, direct producer, price/authority, locale, checkout, and responsive-source checks reproduced | W03 now owns the missing transfer/support/procurement rows at `0608352`; W10 must remove its duplicate hard-coded rows and rerun producer-aware checks |
| W11 | `01a04c97-7422-77e2-93d7-c9613f3fc073` | `/Users/terry/.codex/worktrees/1c52/PXE/PXEase-Website` | detached at P0; create `codex/website-w11-*` before commit | `phase_a_in_progress` | pending | P0/clean check; motion contracts and required skills read | none |
| W12 | `01a04c97-76c9-7762-84af-a4691fc2ad48` | `/Users/terry/.codex/worktrees/3a1d/PXE/PXEase-Website` | detached at P0; create `codex/website-w12-*` before commit | `phase_a_in_progress` | pending | P0/clean check; active auth skill preflight only | none |
| W13 | `01a04c97-76ca-73c0-b576-82677fa11805` | `/Users/terry/.codex/worktrees/c697/PXE/PXEase-Website` | detached at P0; create `codex/website-w13-*` before commit | `phase_a_in_progress` | pending | P0/clean check; active auth/security reference preflight only | none |
| W14 | `01a04c97-76ca-73c0-b576-828f438b2569` | `/Users/terry/.codex/worktrees/7143/PXE/PXEase-Website` | detached at P0; create `codex/website-w14-*` before commit | `phase_a_in_progress` | pending | P0/clean check; active account/security skill preflight only | none |
| W15 | `01a04c97-76cb-75e2-835c-eadff8b54a16` | `/Users/terry/.codex/worktrees/e6b1/PXE/PXEase-Website` | detached at P0; create `codex/website-w15-*` before commit | `phase_a_in_progress` | pending | P0/clean check; active organisation/security skill preflight only | none |
| W16 | `01a04c97-76ca-73c0-b576-824237bb556e` | `/Users/terry/.codex/worktrees/8a8f/PXE/PXEase-Website` | detached at P0; create `codex/website-w16-*` before commit | `phase_a_in_progress` | pending | P0/clean check; active Paddle/OWASP reference preflight only | none |
| W17 | `01a04c97-b034-7a10-a9f3-2f34ccf70ec8` | `/Users/terry/.codex/worktrees/56cb/PXE/PXEase-Website` | detached at P0; create `codex/website-w17-*` before commit | `phase_a_in_progress` | pending | P0/clean check; active official Keygen/security preflight only | none |
| W18 | `01a04c97-acff-76c1-b2ad-022d5f5bafe0` | `/Users/terry/.codex/worktrees/b05a/PXE/PXEase-Website` | detached at P0; create `codex/website-w18-*` before commit | `phase_a_in_progress` | pending | P0/clean check; native release fail-closed boundary confirmed | none |
| W19 | `01a04c97-af03-7a72-8e3c-45780e79cfba` | `/Users/terry/.codex/worktrees/62f0/PXE/PXEase-Website` | detached at P0; create `codex/website-w19-*` before commit | `phase_a_in_progress` | pending | P0/clean check; active email/security skill preflight only | none |
| W20 | `01a04c97-b0a3-7553-a722-25938df2f561` | `/Users/terry/.codex/worktrees/e718/PXE/PXEase-Website` | `codex/website-w20-observability-resilience` / P0 | `phase_a_complete_awaiting_baseline` | `ebe6afd1a52c1ae6b862f95bc7aa2273ead6e15c` through `4083c3941e2f8b5ac3cdd63a9cbe960085aaa876` | exact P0 ancestry; 56 files confined to owned paths; clean tree; diff, 66 tests, strict type, Oxlint, formatting, naming/secrets, telemetry opt-in, Next reset contract, scheduler-auth, redaction, health/readiness, and Sentry checks reproduced; W21 C1-shaped type check confirms its diagnostic resolved | integrate after `C1`; root telemetry/Sentry wiring stays disabled pending later privacy/residency approval |
| W21 | `01a04c97-b0d3-7563-8404-81236aea3ebe` | `/Users/terry/.codex/worktrees/65d6/PXE/PXEase-Website` | detached at P0; create `codex/website-w21-*` before commit | `phase_a_in_progress` | pending | disposable C1-shaped tree: 28 owned tests, type-aware Oxlint and formatting green; W21 paths diagnostic-free; W20 correction verified | two W07 test diagnostics reported to W07; no W21-owned blocker |
| W22 | `01a04c97-b29a-7353-89d9-0be443dcf1e7` | `/Users/terry/.codex/worktrees/9112/PXE/PXEase-Website` | `codex/website-w22-responsive-visual` / P0 | `phase_a_complete_awaiting_baseline` | `505b1b173e3253010ea7919d2707827fb1188dd2` through `88d3f8b6340bd167684cc2d4480b960462b1e661` | complete report/correction chain reviewed; exact P0 ancestry and sole path; final diff, Markdown, spelling, rename, forbidden-token, and clean-tree checks reproduced | exact `I1` and environment not established |
| W23 | `01a04c97-b3dc-75f0-b0fe-6644b5ee8e74` | `/Users/terry/.codex/worktrees/90fa/PXE/PXEase-Website` | `codex/website-w23-accessibility-audit` / P0 | `phase_a_complete_awaiting_baseline` | `7d3f991` through `eaeafaa278466b7cf95308d072cdd3857c1c28d1` | complete report/correction chain reviewed; exact P0 ancestry, sole path, and final SHA-256; final diff, Markdown, spelling, rename, forbidden-token, and clean-tree checks reproduced | exact `I1` and environment not established |
| W24 | `01a04c97-b3dd-7a30-b5d9-bb561b1fc931` | `/Users/terry/.codex/worktrees/8308/PXE/PXEase-Website` | `codex/website-w24-security-privacy-audit` / P0 | `phase_a_complete_awaiting_baseline` | `b103b73fbb530ff5bcecb0db25661dff9884e538` through `4cc167860abe7b1eb80f0af51f0e593378c58e1e` | complete report/correction chain reviewed; exact P0 ancestry and sole path; final diff, Markdown, spelling, rename, forbidden-token, and clean-tree checks reproduced | exact `I1` and environment not established |
| W25 | `01a04c97-e9a9-7633-994b-cd9b17722a66` | `/Users/terry/.codex/worktrees/41bd/PXE/PXEase-Website` | `codex/website-w25-performance-reliability` / P0 | `phase_a_complete_awaiting_baseline` | `5efff07b90e62975d7c1f4a1daec879a10b6735c` through `2ef2a581dc723038b80ff764c9267fa98c01bca4` | complete report/correction chain reviewed; exact P0 ancestry and sole path; final diff, Markdown, spelling, rename, forbidden-token, and clean-tree checks reproduced | exact `I1` and environment not established |
| W26 | `01a04c97-eac3-7d22-aecf-634244c2dbe0` | `/Users/terry/.codex/worktrees/1557/PXE/PXEase-Website` | `codex/website-w26-content-seo-audit` / P0 | `phase_a_complete_awaiting_baseline` | `4d0bb41613ffdf59f3bd3efaa1d8a3923a49142c` through `ae68c751b17524d22923e9b03bac4ffc3f42db3a` | complete report/correction chain reviewed; exact P0 ancestry and sole path; final diff, Markdown, spelling, rename, forbidden-token, and clean-tree checks reproduced | exact `I1` and environment not established |
| W27 | `01a04c97-eb4b-7b31-bfec-690c75df3552` | `/Users/terry/.codex/worktrees/7828/PXE/PXEase-Website` | `codex/website-w27-contracts-commerce` / P0 | `phase_a_complete_awaiting_baseline` | `3214ef0525620a9901033703660cb927061558bc` through `03545d05255ab413562ad3a973fa4a64ff293dc3` | complete report/correction chain reviewed; exact P0 ancestry and sole path; final diff, Markdown, spelling, rename, forbidden-token, and clean-tree checks reproduced | exact `I1` and environment not established |
| W28 | `01a04c97-e8db-7e31-9aaa-c30300b4b423` | `/Users/terry/.codex/worktrees/10b5/PXE/PXEase-Website` | `codex/website-w28-remediation-release-candidate` / P0 | `phase_a_complete_awaiting_baseline` | `94ed8f883bbd81a95a15e9610681a01c2e3809df` through `81747c37e60e37efb6be63abad54688ecd51c226` | complete ledger/correction chain reviewed; exact P0 ancestry and sole path; final diff, Markdown, spelling, rename, forbidden-token, and clean-tree checks reproduced | exact `I1`, complete common-candidate W22-W27 reports, and `A1` not established |

## Ownership, seam, and convergence registry

| Packet | Exclusive owned output | Canonical seam dependencies / imports | Phase B baseline | Convergence contribution |
| --- | --- | --- | --- | --- |
| W00 | integration mechanics; `docs/execution/PROGRAMME-STATUS.md`; explicit root wiring | all packet handoffs; no feature ownership | each accepted baseline | records F1/C1/I1/A1 and coordinates RC1 |
| W01 | package lock, root config/layout/globals, environment shell, foundation smoke | P0 architecture only | P0 local completion | creates F1 |
| W02 | `public/brand/**`; `src/components/brand/**`; brand ADR | native icon/design evidence | F1 | C1 producer 1 |
| W03 | `src/content/**`; `content/**` | canonical native claims/release evidence | F1 | C1 producer 2 |
| W04 | `src/styles/**`; `src/components/ui/**`; private catalogue route | W02 brand and W03 content contracts; test-only fixtures until merged | F1 | C1 producer 3 |
| W05 | `src/contracts/**`; `src/db/**`; `drizzle/**`; data fixtures | W03/W07 assumptions only through documented seams | F1 | C1 producer 4 |
| W07 | `src/lib/security/**`; security ADR/config schema | W05 direct contracts | F1 | C1 producer 5 |
| W06 | `tests/foundation/**`; shared test config/fixtures; `.github/**`; quality scripts | W01 foundation and W05 fixtures/contracts | F1 | C1 producer 6 |
| W08 | home route; `src/components/marketing/home/**` | W02 brand; W03 content; W04 UI; W11 static narrative hook; W18 release hook | C1 | I1 marketing cluster |
| W09 | `/product`; `/workflow`; dedicated components | W02 brand; W03 claims/media; W04 UI; W18 release metadata | C1 | I1 marketing cluster |
| W10 | `/pricing`; `/business`; dedicated components | W03 pricing/content; W04 UI; W16 public pricing/checkout DTOs | C1 | I1 commerce UI cluster |
| W11 | `src/components/motion/**`; motion tests | W02 brand; W04 UI; W08 integration slot | C1 | I1 marketing cluster |
| W12 | auth route UI; `src/components/auth/**` | W04 UI; W07 security; W13 public auth actions | C1 | I1 auth cluster |
| W13 | `src/features/auth/**`; Better Auth route/config/actions | W05 contracts/db; W07 security; W19 email intent | C1 | I1 auth cluster |
| W14 | individual `/account/**`; `src/components/account/**`, excluding organisations | W04/W05/W07; W13 auth; W16 billing; W17 licensing; W18 releases | C1 | I1 account cluster |
| W15 | `src/features/organisations/**`; organisation account subtree | W05/W07; W13 organisation/auth public APIs | C1 | I1 auth/account cluster |
| W16 | `src/features/billing/**`; Paddle checkout/webhook/billing APIs | W03 catalogue; W05 contracts/db; W07 security | C1 | I1 commerce/licensing cluster |
| W17 | `src/features/licensing/**`; Keygen webhook/licence APIs | W05 contracts/db; W07 security; W16 entitlement events | C1 | I1 commerce/licensing cluster |
| W18 | `src/features/releases/**`; `/download`; `/release-notes/**`; artifact/release APIs | W03 content; W05 contracts/db; W07 security; W17 entitlement | C1 | I1 release cluster |
| W19 | `src/features/email/**`; `emails/**` | W03/W05/W07 plus typed events from W13/W15-W18/W21 | C1 | I1 lifecycle cluster |
| W20 | `src/lib/observability/**`; health/jobs APIs; shared errors; root 404/global error | W04-W07; integration hooks from W13-W19/W21 | C1 | I1 reliability cluster |
| W21 | `/security`; `/support/**`; `/legal/**`; support feature/components | W02-W07; W19 email intent; W20 request/error hooks | C1 | I1 trust cluster |
| W22 | `docs/reviews/W22-RESPONSIVE-VISUAL.md` only | exact common I1 commit/environment | I1 | A1 report 1 |
| W23 | `docs/reviews/W23-ACCESSIBILITY.md` only | exact common I1 commit/environment | I1 | A1 report 2 |
| W24 | `docs/reviews/W24-SECURITY-PRIVACY.md` only | exact common I1 commit/environment | I1 | A1 report 3 |
| W25 | `docs/reviews/W25-PERFORMANCE-RELIABILITY.md` only | exact common I1 commit/environment | I1 | A1 report 4 |
| W26 | `docs/reviews/W26-CONTENT-SEO.md` only | exact common I1 commit/environment | I1 | A1 report 5 |
| W27 | `docs/reviews/W27-CONTRACTS-COMMERCE.md` only | exact common I1 commit/environment | I1 | A1 report 6 |
| W28 | remediation implementation and release-evidence ledger after A1 | exact I1 plus all six immutable audit reports | A1 | creates RC1 |

## Declared merge and gate order

1. Accept W01 only after its exact narrow commit and required command results are reproduced; record that integrated commit as F1.
2. Integrate W02 -> W03 -> W04 -> W05 -> W07 -> W06. Run relevant checks after each risk cluster and the full contract gate before recording C1.
3. Integrate Wave 2 in the recommended order: W13, W15, W16, W17, W18, W19, W12, W14, W11, W08, W09, W10, W21, W20. Resolve only declared imports/root hooks; return feature defects to the existing task.
4. Record I1 only after the complete integrated implementation gate passes.
5. Wake W22-W27 with the same exact I1 commit and environment. Record A1 only when all six reports actually test that candidate.
6. Wake W28 with I1 and A1. W28 alone writes implementation remediation and produces RC1 evidence.

## Critical path and present readiness

`P0 -> W01/F1 -> W02-W07/C1 -> W13/W15/W16/W17/W18/W19 risk cluster -> remaining W08-W21/I1 -> W22-W27/A1 -> W28/RC1`

- Accepted Phase A foundation packet awaiting integration as `F1`: W01.
- Merge-ready Phase A implementation packets held for their convergence baselines: W02, W03, and W20. W09 and W10 have narrow owner-scoped corrections in flight.
- Merge-ready Phase A methodology/ledger packets, held for convergence and not counted as `A1`: W22, W23, W24, W25, W26, W27, and W28.
- Current blockers requiring owner authority: none.
- Current ownership conflicts: none observed.
- Current production/vendor actions: none authorised or attempted.
- Current uncertain evidence: no W08-W21 implementation candidate has been integrated or tested; W22-W28 contain pending methodology or ledger work only; no audit result exists against `I1`.

## Tool, skill, and MCP coordination

- Final owner lint override: TypeScript 7.0.2 uses exact `oxlint` 1.80.0 plus `oxlint-tsgolint` 7.0.2001. The graph omits `eslint`, `eslint-config-next`, `typescript-eslint`, and direct `@typescript-eslint/*` parser/plugin packages. Every other owner-mandated stack version is unchanged.
- W01 independently proved clean resolution and native/type-aware React, accessibility, import, and Next rule execution on exact Node 26.8.1/npm 12.0.2. `tsc --noEmit` and the Next production build remain explicit resolver/type gates because Oxlint does not implement `import/no-unresolved`.
- The 42 previously locked web skills cover the planned design, React, motion, quality, auth, data, commerce, security, and review domains. No duplicate skill pack was installed.
- Added the official MIT-licensed `migrate-oxlint` skill at user scope for all relevant projects: `oxc-project/oxc` commit `784e9faad2a5e65e063f3e1f2f448203675909ec`, one instruction-only file, SHA-256 `3d2d8a2e3b57118819270689fdd32dfcd8f86edc68f2044f7f84f61282960536`; the same identity is recorded in `skills-lock.json`.
- No MCP is needed for the lint migration. Package metadata, official Oxc sources, the locked skill, and local exact-runtime proof provide the required evidence without adding credentials or a new remote trust boundary.

## Native/product truth gates

- The native app is unfinished and scheduled for redesign. Current website media must use labelled `product-preview` records unless exact approved capture evidence exists.
- No production OS family, broad client compatibility, Secure Boot path, public signing/notarisation lane, or end-to-end customer release is presently evidenced.
- The native 667-test arm64 local gate and personal helper observations are historical local engineering evidence only. They do not unlock website `available`, download, compatibility, or success claims.
- ProxyDHCP/router authority, explicit Start/Stop, evidence-separated states, user-media safety, and fail-closed unsupported paths are settled claims only when W03 binds them to current accepted evidence.
- Prices remain the owner-approved recommendation, but live checkout remains disabled until legal, catalogue, entitlement, licensing, refund, tax, and sandbox end-to-end gates pass.

## Coordinator event log

- 29 August 2026: verified W00-W28 worktrees are clean and exactly based on P0.
- 29 August 2026: confirmed all W01-W28 tasks are active on host `local`; no replacement tasks created.
- 29 August 2026: completed W00's mandated architecture, native handoff/design, workstream ownership, and selected-skill reading.
- 29 August 2026: created `codex/website-w00-programme-coordinator` and established this registry. No F1/C1/I1/A1/RC1 claim has been made.
- 29 August 2026: independently accepted the W22, W24, W25, W26, and W28 Phase A methodology/ledger packets as narrow and merge-ready for their later convergence gates after validating their complete correction chains.
- 29 August 2026: reproduced the TypeScript 7.0.2 + typescript-eslint 8.68.0 conflict, then implemented the owner's lint override decision: exact Oxlint 1.80.0 plus oxlint-tsgolint 7.0.2001 replaces the ESLint family. W01's exact-runtime proof is green and foundation work resumed; F1 is not yet established.
- 29 August 2026: audited the existing skill surface and relevant IPXEase session evidence. Installed only the official `migrate-oxlint` skill at user scope, locked its source/hash, and sent the final lint/skill contract to every existing W02-W28 task. No MCP was added.
- 29 August 2026: independently accepted W23's complete Phase A accessibility methodology chain. W27's ancestry and ownership checks passed, but its independent cspell gate found 12 report-local issues; the exact failures were returned to the existing task for a narrow correction.
- 29 August 2026: independently reproduced W27's corrected diff, Markdown, spelling, hash, ancestry, ownership, and clean-tree gates; all W22-W27 Phase A audit methodologies and the W28 ledger are now narrow and merge-ready for their later convergence baselines.
- 29 August 2026: owner changed the canonical product/app name to `IPXEase` and prohibited `Codex` from shipped code and product artifacts. The superseding instruction was sent to every existing W01-W28 task; pre-override packets are held until their owner-scoped rename/scan evidence is accepted.
- 29 August 2026: independently accepted the W22-W28 owner-scoped rename commits. Retained old-name/tool-name tokens are limited to explicitly labelled repository/worktree/branch/skill/native-source traceability; no reviewed report presents them as branding or shipped code.
- 29 August 2026: independently accepted W09's narrow Phase A product/workflow packet and routed its W03 assembled-route export request. Package-backed render, integration, browser, accessibility, and performance evidence remains pending `C1`.
- 29 August 2026: W03 finalized W09's assembled-content seam at `@/content/pages`; returned the one-line owned import correction to W09 because re-exporting through `@/content/routes` would create an initialization cycle.
- 29 August 2026: W20's ownership and most scoped checks passed, but independent source review found that custom analytics could emit while telemetry was nominally disabled and that `global-error.tsx` used `retry` instead of Next's `reset` callback. Both defects were returned to the existing W20 task; its packet is not accepted yet.
- 29 August 2026: W02 retained its provisional art-direction ADR under its exclusive brand-component subtree. W01 was asked to reserve the canonical shared ADR destination; no cross-owner relocation is authorised before that seam is named.
- 29 August 2026: independently accepted W02's final `aa530c2` Phase A brand/art-direction chain. Its W02-owned ADR path is canonical through C1/Phase B; no relocation or duplicate authority is required.
- 29 August 2026: independently accepted W03's content-truth chain through `0608352` after correcting the W18 release-manifest attribution, narrow MDX lint policy, and W10's missing transfer/support/procurement source rows. Live `pxease.com` DNS remains unproved and package-backed checks await F1.
- 29 August 2026: W09's path-only correction passed, but combined source review found that its fixture-defined presentation model does not match W03's actual assembled documents. A W09-owned adapter and real-producer integration test were requested; W09 is not merge-ready.
- 29 August 2026: independently accepted W20 through `4083c394` after fail-closed custom telemetry, the exact Next global-error reset contract, strict reference narrowing, focused tests, and clean-tree evidence passed. W21's independent C1-shaped type check confirms the W20 diagnostic is gone.
- 29 August 2026: W10's initial pricing/business packet passed ownership and authority review, but duplicate transfer/support/procurement content was returned to W03/W10. W03 now owns the rows; W10 remains correction-required until its hard-coded duplicate is removed.
- 29 August 2026: approved a narrow W05 EmailIntent expansion for organisation role-change, member-removal, and ownership-transfer security notifications because W15 explicitly requires transfer notification and comprehensive organisation security notifications. W15/W19 will consume only the frozen W05 shapes.
- 29 August 2026: independently accepted W01 source commit `fdd2744` as the F1 packet after reproducing its exact runtime, clean install/lifecycle policy, full static gate, strict type/lint, tests, Turbopack and webpack builds, bundle/secret checks, real browser smoke, zero-vulnerability audit, and reproducible SBOM. The source commit is not itself F1; integration and an exact post-integration gate remain required.
