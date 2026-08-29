# Parallel-start and seam contracts

## Outcome

Create all W00–W28 tasks from one planning baseline and let each task begin immediately. Every writer owns a disjoint path. Downstream code targets the canonical seams in this document, so it does not need to wait for another branch to exist.

Parallel start does not make evidence appear early. Builds that require merged dependencies, integrated audits, and final remediation still run at explicit convergence gates. A task may complete independent Phase A work immediately, then continue Phase B in the same chat when W00 supplies the accepted baseline or candidate commit.

## Shared baseline names

| Baseline | Created by        | Meaning                                                                                     |
| -------- | ----------------- | ------------------------------------------------------------------------------------------- |
| `P0`     | planning owner    | reviewed architecture, prompts, skills lock, and seam contract                              |
| `F1`     | W01 + W00         | framework, exact package lock, root config/layout, environment schema, and foundation smoke |
| `C1`     | W00 after W02–W07 | integrated brand, content, UI, data, test, and security contracts                           |
| `I1`     | W00 after W08–W21 | one green integrated implementation candidate                                               |
| `A1`     | W00 after W22–W27 | six reports against the same `I1` commit and environment                                    |
| `RC1`    | W28               | remediated release candidate with repeated evidence                                         |

All chats start from `P0`. The coordinator records immutable commit IDs as each later baseline becomes available and sends one follow-up to the existing task. Do not create replacement chats merely because a gate opened.

## Work available immediately

### W01 foundation

Create only shared runtime/config files and a private foundation smoke surface. Do not create feature-route placeholders, page-owner components, root 404/error files, or feature contracts. This prevents the foundation branch from colliding with W02–W21.

### W02–W07 contracts

Create all owned assets, schemas, components, migrations, tests, and policy modules directly from `P0`. Run file-local and tool-independent checks first. After `F1`, W00 integrates each narrow commit and runs the package-backed checks on the combined branch.

### W08–W21 implementation

Create route- and feature-owned files immediately against the exact module paths below. If an upstream module is not present in the task worktree, use a fixture or type-only test double inside the task’s owned subtree. Do not implement a duplicate shared module. Record every assumed seam in the handoff.

After `C1`, W00 integrates the feature commit, resolves only declared imports/hooks, and returns the integrated commit for Phase B checks. The feature owner then runs its complete build, browser, accessibility, security, and performance scope against the real dependencies.

### W22–W27 audits

Begin with methodology, route/state matrices, test scripts or commands that do not edit implementation, evidence naming, and manual-device requirements in the task’s unique report. Mark all candidate findings `pending` during Phase A.

After `I1`, W00 sends the same commit and preview/environment identity to all six audit chats. They run independent Phase B audits and replace pending sections with evidence. No report may approve, fail, or measure an implementation it did not test.

### W28 remediation

Create the finding schema, deduplication rules, release-evidence ledger, and command checklist immediately. Do not edit implementation before `I1` and `A1`. After the six reports arrive, verify each finding and become the sole remediation writer.

## Canonical module seams

Use direct imports. Do not create broad barrels that pull server/vendor code into client bundles.

| Producer | Canonical path or public seam                                                                                                                                      | Consumers                |
| -------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------ |
| W02      | `@/components/brand/PXEaseMark`, `@/components/brand/TopologyTrace`, `@/components/brand/PacketLabel`                                                              | W04, W08–W12, W20–W21    |
| W03      | `@/content/routes`, `@/content/pricing`, `@/content/claims`, `@/content/media`, `@/content/releases`, `@/content/legal`                                            | W08–W10, W18, W20–W21    |
| W04      | direct files under `@/components/ui/*`, marketing layout contracts under `@/components/ui/marketing/*`, and semantic tokens under `@/styles/*`                     | W08–W23                  |
| W05      | direct files under `@/contracts/auth`, `catalogue`, `account`, `organisations`, `billing`, `licensing`, `releases`, `support`, `email`, `jobs`, `audit`, `problem` | W07, W12–W21             |
| W05      | `BillingGateway`, `LicensingGateway`, `ArtifactStore`, `EmailGateway`, `Clock`, `IdGenerator`, `AuditSink` interfaces under `@/contracts/gateways/*`               | W13, W16–W21             |
| W07      | `@/lib/security/authorize`, `fresh-auth`, `rate-limit`, `origin`, `safe-problem`, `cache-policy`, `redact`                                                         | W12–W21                  |
| W11      | `@/components/motion/BootSignalNarrative` with a static server-rendered fallback contract                                                                          | W08 and W28 integration  |
| W13      | typed auth actions/queries under `@/features/auth/public/*`; Better Auth endpoint remains server-only                                                              | W12, W14–W15             |
| W15      | typed organisation actions/queries under `@/features/organisations/public/*`                                                                                       | W14, W16–W17             |
| W16      | pricing, checkout, billing, and entitlement projection APIs under `@/features/billing/public/*`                                                                    | W10, W14, W17, W20       |
| W17      | licence, reveal, activation, and device APIs under `@/features/licensing/public/*`                                                                                 | W14, W18, W20            |
| W18      | release manifest, eligibility, and authorised download APIs under `@/features/releases/public/*`                                                                   | W08–W09, W14, W20–W21    |
| W19      | `EmailIntent` enqueue boundary under `@/features/email/public/*`                                                                                                   | W13, W15–W18, W21        |
| W20      | `@/lib/observability/request-id`, `report-safe-error`, `health`, plus shared error-state components                                                                | all route/feature owners |
| W21      | support request action/DTO under `@/features/support/public/*`                                                                                                     | W19–W20 and route UI     |

The producer owns the real module. A consumer may create a test double only under its own `__fixtures__` or `__mocks__` subtree. Consumer production code imports the canonical path even before the producer branch is merged.

## Exact route ownership

| Packet | Route files                                                                                                 |
| ------ | ----------------------------------------------------------------------------------------------------------- |
| W08    | `/` only, plus home-specific components                                                                     |
| W09    | `/product`, `/workflow`                                                                                     |
| W10    | `/pricing`, `/business`                                                                                     |
| W11    | no route; motion component/test subtree only                                                                |
| W12    | authentication and consent route UI; no auth server endpoint                                                |
| W13    | Better Auth/server auth route and actions; no auth page UI                                                  |
| W14    | individual `/account/**`, including `/account/downloads`, excluding organisation subtree                    |
| W15    | `/account/organisation/**` and organisation feature code                                                    |
| W16    | Paddle checkout/webhook/billing API paths; no pricing/account page UI                                       |
| W17    | Keygen webhook/licence/activation API paths; no account page UI                                             |
| W18    | public `/download`, `/release-notes/**`, and release/artifact APIs; no account route UI                     |
| W19    | email feature/templates and development preview owned by its assigned private route, if present             |
| W20    | root `not-found.tsx`, root `global-error.tsx`, health/internal jobs, observability, and shared error states |
| W21    | public `/security`, `/support/**`, `/legal/**`, and support feature action                                  |

Route owners retain their local `loading.tsx` and `error.tsx`. W20 supplies shared components but never edits another route owner’s boundary.

## Shared files and integration hooks

Only W01 writes package files, root framework configuration, root layout, and global CSS during Phase A. W06 owns CI and test configuration assigned in doc 12. W02–W21 never edit shared navigation or package/config files; each returns a typed hook or exact patch request.

W00 applies narrow merge-time wiring on the integration branch and records it. W28 becomes the only cross-feature writer after `A1`. Neither role may rewrite a feature merely to avoid requesting its owner’s correction.

## Temporary fixture rules

A temporary fixture must:

- live inside the consumer’s owned test or fixture subtree;
- expose only the documented seam shape;
- contain synthetic data and no vendor/production identifier;
- carry an `integration-seam` comment naming the producer and canonical import;
- never be imported by production code;
- be removed or proven test-only during `C1`/`I1` integration.

Do not create a second pricing source, claims ledger, UI kit, auth policy, vendor gateway, database type, or navigation registry to make an isolated branch green.

## Parallel Git protocol

1. Record the exact `P0` commit and create one worktree/branch per WNN task.
2. Commit only owned files, with the packet ID in each commit subject.
3. Never merge another task into a worker branch.
4. W00 integrates narrow commits onto `F1`, then `C1`, then `I1` in the declared order.
5. Resolve shared hooks on the integration branch; send feature defects back to the existing owner chat.
6. Run the gate for each risk cluster, not only after the final merge.
7. Tag or record every accepted baseline and preserve command output/evidence IDs.

## Parallel status contract

Every task reports one of:

- `phase_a_in_progress`;
- `phase_a_complete_awaiting_baseline`;
- `phase_b_in_progress_on_<baseline>`;
- `complete_on_<commit>`;
- `blocked_owner_decision`;
- `blocked_external_gate`.

Absence of an upstream branch is not an owner-decision blocker. Continue Phase A against this document. A task is not fully complete until its required Phase B checks run on the named integrated baseline.

## Coordinator wake-up messages

W00 sends concise follow-ups:

```text
Baseline opened: C1
Commit: exact_commit_sha
Environment/preview: identifier_or_local
Your next phase: phase_b_scope
Known seam changes: none_or_exact_list
Required response: status, commit, checks, blockers
```

This lets all chats start now while preserving one source of truth, one owner per file, and honest integrated evidence.
