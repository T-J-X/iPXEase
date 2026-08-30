# Pass 09 project skill audit

Date: 2026-08-30  
Baseline: `2770a7b9df1a52014277ece2d34e6bfa9f1409ae`  
Predecessor anchor: `30c8eb7421c3d47d499bd18b1b2044b285e9a59e`  
Working tree: `/Users/terry/.codex/worktrees/d6b9/PXE`

## Decision

Pass 09 may proceed with the installed skills selected below. The audit found no repository-local `.codex` or `.agents` skill package in this worktree. The project-specific PXEase skills under `/Users/terry/.agents/skills` remain the most valuable authority for trust-boundary review, while the installed Apple/Swift skills cover implementation and qualification.

This audit does not grant a skill authority over PXEase release facts. Skills route implementation and review; the daemon contract, checked-in records, immutable evidence, and the Pass 09 handover remain authoritative.

## Inputs examined

- The complete Pass 09 handover and every document in its ordered reading list.
- The project skill-audit memory summaries and the current repository/primary-checkout skill inventory.
- All Swift and SwiftUI source under `Sources/PXEStudioApp`, the core session/snapshot models, daemon session persistence/runtime, current unit/UI tests, project generation files, and build settings.
- Installed skills in `/Users/terry/.codex/skills` and `/Users/terry/.agents/skills`.
- Apple’s live “Applying Liquid Glass to custom views” article and the selected macOS 27 SDK Swift interfaces.
- The pinned third-party Liquid Glass supply-chain record at `Docs/validation/PASS09_LIQUID_GLASS_SKILL_SUPPLY_CHAIN_2026-08-30.md`.

## Selected implementation skills

The following skills were read completely before source changes, including each routed reference required for this pass:

| Skill | Pass 09 use |
|---|---|
| `project-skill-audit` | Inventory and gap analysis before implementation. |
| `swift-best-practices` | Swift API shape, ownership, naming, error handling, and tests. |
| `swift-concurrency-expert` | Main-actor UI state, Sendable contracts, task lifetime, and cancellation. |
| `swiftui-specialist` | Native SwiftUI architecture, Observation, layout, navigation, tables, focus, accessibility, and performance. |
| `swiftui-whats-new-27` | macOS 27 SwiftUI availability and changed APIs. |
| `swiftui-ui-patterns` | Native shell, tables/lists, sheets, dialogs, menus, Settings, and state ownership. |
| `swiftui-view-refactor` | Stable view trees, explicit dependencies, small subviews, and removal of inline side effects. |
| `liquid-glass` | Availability-gated, functional chrome only. |
| `apple-swiftui-custom-liquid-glass` | Apple-first custom glass implementation and testing. |
| `liquid-glass-motion` | Interruptible glass transitions, Reduce Motion, and instrumentation. |
| `apple-motion-feel` | Native spring/duration choices without decorative motion. |
| `swiftui-performance-audit` | Update fan-out, identity, layout churn, list/table behavior, and Instruments plan. |
| `device-interaction` | Screenshot/UI-hierarchy/interaction evidence contract; XCTest fallback where direct device tools are unavailable. |
| `modernize-tests` | Swift Testing migration/coverage choices without weakening existing XCTest UI coverage. |
| `audit-xcode-security-settings` | Read-only staged build-setting and analyzer review before any hardening change. |
| `review-and-simplify-changes` | Final diff review for reuse, clarity, and accidental complexity. |

Required references read in full:

- `/Users/terry/.codex/skills/liquid-glass/references/availability-and-sdk27.md`
- `/Users/terry/.codex/skills/apple-swiftui-custom-liquid-glass/references/official-article.md`
- Apple live authority: <https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views>

## Selected PXEase trust skills

| Skill | Boundary protected |
|---|---|
| `pxease-release-evidence` | Evidence identity, immutable claims, and PASS/SUBSET/OPEN adjudication. |
| `macos-privileged-helper-xpc` | Helper readiness, owner/revision freshness, mutation authority, and XPC lifecycle. |
| `macos-pxe-network-stack` | Switch-facing interface binding, ProxyDHCP coexistence, listener truth, and no broad LAN scan. |
| `ondevice-model-trust` | Gemma advisory-only boundary and deterministic fallback. |
| `swift-concurrency-strict-review` | Swift 6.4 isolation, Sendable boundaries, task cancellation, and callback safety. |
| `macos-beta-toolchain-rebaseline` | Current macOS/Xcode/SDK identity before attributing beta behavior. |

## Skill findings that constrain implementation

1. Liquid Glass is a material for functional navigation and transient chrome, not a visual design system. Tables, logs, evidence, destructive confirmation copy, and dense operational content stay on stable semantic surfaces.
2. SwiftUI state is MainActor-owned. Daemon/XPC payloads remain Sendable values; long-running tasks require cancellation ownership and must not mutate UI state from detached work.
3. Stable identity is mandatory for large live tables. Client rows and deployment groups cannot be keyed by index, display text, timestamp proximity, selected image, or guessed network relationships.
4. Geometry callbacks cannot synchronously change the inspector topology on the current macOS 27 beta. The existing deferred reconciliation, 1,020-point breakpoint, 24-point hysteresis, fixed 310-point inspector, and standalone image-location window workaround remain until replacement evidence proves otherwise.
5. Performance acceptance requires Instruments evidence. A visually smooth screenshot is not proof of update fan-out, animation hitches, hangs, or service-side latency.
6. XCTest remains appropriate for app/UI integration. Swift Testing is used for new pure-value and contract tests where parameterization and traits improve clarity; this pass does not mechanically rewrite stable UI tests.
7. Security audit begins read-only. Build-setting mutation is allowed only when it is compatible with the project generator, all configurations/targets are addressed, and focused/full validation proves the change safe.

## Gaps and recommendations

### P0 — use existing skills now

- Implement the complete typed interaction ledger and deployment-run contract using the selected skills.
- Keep release evidence separate from implementation state; no UI label may promote a partial or stale fact into a release claim.
- Run the PXEase trust skills again at the mutation boundary and final review, not only during initial design.

### P1 — create after Pass 09 stabilizes

Create a repository-local `pxease-native-control-room-qualification` skill from the completed ledger, accessibility matrix, resize matrix, screenshot manifest, XCResult selection rules, and Instruments workflow. Creating it before implementation would encode provisional behavior as policy.

### P2 — update existing project skills after contract changes

If Pass 09 adds a versioned deployment-run identity, update `macos-pxe-network-stack`, `pxease-release-evidence`, and `swift-concurrency-strict-review` examples to reference the final contract and backward-decoding tests.

## Toolchain rebaseline

Captured before source changes:

- macOS 27.0, build `26A5421a`
- Xcode 27.0 beta 2, build `27A5252f`
- macOS SDK 27.0, build `26A5419a`
- Swift 6.4, `swiftlang-6.4.0.33.1`
- Clang 21.0.0

Evidence root:

`/Users/terry/Documents/PXE-Evidence/2026-08-30/pass09-native-ui-20260830T030718Z/toolchain`

## Audit status

**COMPLETE — source-change gate satisfied.** The final Pass 09 result must still report skill-driven review findings, qualification gaps, and any recommended project-local skill work without presenting them as product evidence.
