# IPXease skill routing

Use skills for the actual task and read their `SKILL.md` before applying them.
Three project skills are tracked in this recovery. Read the relevant one
directly if the host does not list it.

- [Coordinate completion and verification](.agents/skills/pxease-app-completion/SKILL.md)
- [Review native layout and accessibility](.agents/skills/ipxease-ui-polish/SKILL.md)
- [Verify distribution and updates](.agents/skills/ipxease-distribution-updates/SKILL.md)

Use `git ls-files '.agents/skills/*/SKILL.md'` to confirm the inventory.
The ignore rule covers local additions. The 42 external entries in
[`skills-lock.json`](skills-lock.json) record provenance. Check each optional
skill and its required tools on the active host before relying on them.
Use the [current native queue](Docs/validation/SOFTWARE_COMPLETION_WORKBOARD_2026-10-10.md#current-native-queue)
for ownership and [cloud handoff](Docs/validation/CLOUD_NATIVE_HANDOFF_2026-12-26.md#tools-and-access)
for observed capabilities. Continue independent work when a tool is missing.

## Native app work

| Task | Skill to look for | Use |
| --- | --- | --- |
| Pro-Utility UI overhaul & anti-clipping | `ipxease-ui-polish` | 3-column maximum rule, removing nested `GroupBox` clutter, fluid `ViewThatFits` layouts, zero-clipping verification across 9 routes & sheets |
| Visual restraint, spacing grid & typography | `swiftui-design-principles` | Base-4/base-8 grid (`4, 8, 12, 16, 20, 24, 32`), typographic weight hierarchy, tabular monospaced metrics |
| Aesthetic direction & bespoke craft | `frontend-design` | OrbStack / Proxyman / Linear pro-utility craft, surface layering, avoiding generic card-in-card templates |
| `.pkg`, `.dmg`, Homebrew Cask & Sparkle updates | `ipxease-distribution-updates` | Private paired package and disk image, separate signed releases and verified update feed |
| SwiftUI implementation/review | `swiftui-specialist` | View structure, data flow, modifiers, identity, localization |
| Swift 6.4 / SDK 27 source changes | `swiftui-whats-new-27` | Read the specific State, content-builder, toolbar or presentation reference; verify native macOS availability |
| Navigation, lists, sheets, adaptive layouts | `swiftui-ui-patterns` | Read the component reference relevant to the changed interaction |
| View decomposition and dependency ownership | `swiftui-view-refactor` | Follow the current app's state and service composition |
| Liquid Glass controls and material | `swiftui-liquid-glass` | Use native platform behavior and relevant availability checks |
| UI stalls or broad invalidation | `swiftui-performance-audit` | Begin with code, then capture runtime evidence for performance claims |
| Async service/state changes | `swift-concurrency-expert` | Preserve isolation, cancellation, and lifecycle ordering |
| Swift Testing regressions | `swift-testing-expert-avdlee` | Test observable behavior and meaningful safety boundaries |
| Final change review | `review-and-simplify-changes` | Review integrated changes after ownership handoff |

Resolve each entry as `.agents/skills/<name>/SKILL.md`, or an installed equivalent
under `~/.codex/skills/` or `~/.agents/skills/`. Verify that an equivalent skill actually addresses this
macOS/Swift project before applying it. Read references selectively.

### Selected SDK and native macOS routing

On 2026-09-30 the selected toolchain was `/Applications/Xcode-beta 2.app`,
Xcode 27.0 build `27A5252f`, Swift 6.4 (`swiftlang-6.4.0.33.1`), with the macOS
27.0 SDK. `Package.swift` requires tools 6.4; the app's Swift language mode is
6.0 and its minimum macOS target remains 26.0. Recheck these values before a
new campaign rather than raising the deployment target to match the SDK.

The installed `swiftui-specialist` and `swiftui-whats-new-27` skills under
`/Users/terry/.agents/skills/` and `/Users/terry/.codex/skills/` were compared
file by file with `xcrun agent skills export` from that selected Xcode build:
all 10 and 8 files respectively matched. Preserve the exported references;
their “2027 OS releases” wording is not evidence of the current host date.
Use actual SDK declarations and primary Apple documentation for availability.

- `glassEffect` and `GlassEffectContainer` are native macOS 26.0 APIs. The
  Liquid Glass skill's iOS examples need macOS-specific availability handling.
  Keep glass in navigation and important controls; use stable content surfaces
  for tables, logs and dense operational details.
- `visibilityPriority` and its `.high`/`.low` values require macOS 26.1;
  relative priority initializers require 27.0. Preserve the existing 26.0
  toolbar fallback. `ToolbarOverflowMenu` and `.topBarPinnedTrailing` are
  unavailable in native macOS, even though Mac Catalyst supports them.
- SDK 27 changes `@State` synthesis and result-builder behavior. Read
  `references/state-macro.md` for initializer/storage errors and
  `references/content-builder.md` for overload or concrete-builder-type errors.
  Apply a demonstrated fix; do not mechanically rewrite working state storage.
- Native macOS `reorderContainer` and `swipeActionsContainer` require 27.0.
  Choose them only for a useful interaction with a 26.0 fallback; row menus and
  explicit commands remain necessary for keyboard and assistive access.

For a deep UI refactor, split meaningful sections into concrete views with
narrow inputs and stable identities. Keep search and editing controls alive
across results, loading and empty-state changes. Measure broad snapshot
invalidation before changing observation ownership. The destination host's
single-screen `AnyView` boundary has retained performance rationale; do not
apply `ForEach` row type-erasure advice to it without checking that evidence.
Review native keyboard/focus, minimum-window layout, Light/Dark, Reduce
Transparency, Increase Contrast and Reduce Motion on the resulting candidate.

For Swift Testing changes, run compilation as well as syntax checks. With the
selected Swift 6.4 toolchain, evaluate mutating operations before passing their
results to either `#expect` or `#require`, including collection insertions and
page-state transitions; split a demonstrated slow macro expression into a named
value without weakening its assertion. Await actor-owned fixture properties and
bound asynchronous admission/completion waits, including failure cleanup.
The separate UI-test runner observes the app through its accessibility
identifiers; it cannot reference internal `StudioControlID` symbols. Verify
identifier strings against that central contract, and compile the UI-test
target with `xcodebuild build-for-testing` before claiming test coverage.

Desktop verification should use available macOS computer/accessibility tools and
the repository's GUI scripts. The local `device-interaction` skill targets iOS
devices/simulators and is not a substitute for checking this native macOS app.
Likewise, the local `agent-collaboration` skill targets the VibeAround protocol;
use current collaboration tools unless that integration is explicitly in use.

In native Form content, accessibility modifiers on a container can propagate to
its informational rows. After adding an action, inspect both the target and its
expanded children: static metrics must not become buttons or inherit duplicate
control identifiers. Use one narrowly scoped native control with explicit state
when the current SDK's disclosure does not expose a usable accessibility action.
Verify one-step open/close, physical input and state retention across refresh;
do not infer success from an AX API return or a click inside unpainted padding.

## Whole-project and release work

Begin with the [current completion runbook](Docs/validation/PROJECT_COMPLETION_RUNBOOK_2026-09-30.md)
and the full [canonical goal plan](Docs/PXEASE_CANONICAL_COMPLETION_ARCHITECTURE_AND_GOAL_PLAN_2026-08-11.md)
with its dated updates. Select skills for the next unclosed gate, rather than
loading the entire historical V14 list for every UI edit.

The following project specialists were inspected and are present in
`/Users/terry/.agents/skills/<name>/SKILL.md` on 2026-09-30. They are outside the
repository; verify availability on another machine and preserve their provenance.

| Task | Available project skill |
| --- | --- |
| Exact candidate, retained evidence, claim adjudication | `pxease-release-evidence` |
| Host/Xcode/SDK drift and effective toolchain | `macos-beta-toolchain-rebaseline` |
| MainActor, Sendable, task lifetime and service supervision | `swift-concurrency-strict-review` |
| Privileged runner, authenticated XPC and helper lifecycle | `macos-privileged-helper-xpc` |
| Interface binding, listener ownership and proxyDHCP | `macos-pxe-network-stack` |
| DHCP/TFTP/HTTP transaction and first-object provenance | `pxe-protocol-forensics` |
| Windows WinPE, protected source and actual unattended outcome | `windows-pxe-zero-touch` |
| App/helper/package/receipt identity, signing and release freeze | `pxease-signing-packaging-release` |

Use current source and same-candidate evidence to resolve a specialist's
historical status examples. A skill does not establish that an old failure is
still present or that a previous PASS qualifies changed bytes.

The optional `security-guidance`, `secrets-scan`, `api-security-review`,
`sca-audit` and `audit-xcode-security-settings` skills require separate discovery.
Select their relevant boundary and inspect required tools first. Generic web/API coverage does not replace
the app's descriptor/media, XPC, publication, or network threat tests. The
Xcode-settings skill does not cover code signing; edit `project.yml` as the
generated project's source of truth. `macos-spm-app-packaging` is a generic
scaffolding/release reference, not a replacement for this app's paired installer.

The 2026-09-30 Mac review found no CodingAssistant skill directory at
`~/Library/Developer/Xcode/CodingAssistant/codex/skills/`. The selected Xcode's
`xcrun agent skills export <new-staging-directory>` exported 10 bundled skills
on that host. Export into a new staging directory
and fingerprint it; do not overwrite imported skills to refresh provenance.
An exported skill does not establish that Xcode MCP or desktop automation is
connected. No selected skill supplies a physical
PC, supported Windows servicing worker, account backend, signing credentials,
or 24 hours of soak evidence. Mac GUI/Instruments tools need separate runtime
discovery. Existing specialists plus repository scripts/runbooks cover the
workflow; add a narrow skill only for a demonstrated recurring gap, rather than
installing broad bundles.

## Native account and distribution work

Local operation is independent of account access. Live sign-in requires a
reviewed service, registered redirects, an explicit origin and verification
keys. Keep disconnected states truthful and retain the native wire contracts.
For release artifacts, follow the
[current distribution plan](Docs/MASTER_ARCHITECT_PLAN.md#32-native-packaging-and-updates).
A local dry run must leave the checkout, key store and other projects unchanged.

## Project-specific completion workflow

For local recognition changes, combine the existing concurrency and regression
skills with [the development guide](Docs/Development.md). Review the typed child
protocol, same-descriptor payload verification, physical cancellation and exact
provider identity. Model-quality experiments and packaged-runtime acceptance are
separate checks; a generic AI integration skill does not establish either.

The tracked `pxease-app-completion` skill packages this workflow.
Use the following steps for a quick review.

1. Read `AGENTS.md`, the full canonical plan and its dated updates, and the
   current completion runbook for broad completion work. Identify source,
   dirty changes, unresolved plan gates, and actual built/installed identities;
   treat old accepted candidates as history, not current candidate proof.
2. Assign independent ownership for UI/navigation, service/state behavior,
   read-only review, and integration. Give one owner shared builds, packaging,
   helper changes, and the host GUI. Continue useful work when optional tools are
   unavailable.
3. Improve the native design and fix concrete user-visible failures through
   production services. Explain prerequisites and offer the next useful action;
   remove obsolete or accidental locks after checking their purpose. Preserve
   source media, authenticated helper pairing, explicit Start/Stop, proxyDHCP,
   readiness, and atomic publication. Test consequential behavior changes.
4. Integrate and run focused regression checks, then the applicable full native
   gate. Check toolchain and storage headroom first; preserve the production
   boot-payload reserve when diagnosing capacity failures. Verify the new GUI
   candidate's actual actions, layout, and accessibility;
   keep Debug, packaged, installed, and historical observations distinct.
5. Record outcomes and remaining independent qualification work with exact
   statuses. Close current app acceptance and whole-project completion
   separately. Account integration, measured performance, boot/driver claims,
   physical/Secure Boot, soak, fresh clone, and release need their own proof;
   X0 remains a separate scope.

## Maintaining guidance

When available, use `project-skill-audit` for a history-grounded skill coverage
review and `skill-creator` for creating or updating a skill. Make project additions narrow
and self-contained. Leave imported skills and their provenance intact unless a
specific update is requested. Current user authorization takes precedence over
historical runbook task scope; do not invent permission gates or require tools
that the current environment does not expose.
