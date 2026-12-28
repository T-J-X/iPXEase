# IPXease project guidance

## Product and scope

Locate the native macOS **IPXease** checkout with `git rev-parse --show-toplevel`.
SwiftUI lives in `Sources/PXEStudioApp`, domain code in `Sources/PXECore`,
production services in `Sources/PXEServiceKit` and the privileged daemon in
`Sources/PXEStudioDaemon`.
The retired website is outside this project's scope. Build the native app,
fixtures and release artifacts entirely from this checkout. Historical
campaigns retain their own archives and evidence.

Start with the [current native queue](Docs/validation/SOFTWARE_COMPLETION_WORKBOARD_2026-10-10.md#current-native-queue).
Read `README.md`, `Docs/Development.md`, `Docs/MASTER_ARCHITECT_PLAN.md` and
the relevant source. [SKILLS.md](SKILLS.md) distinguishes the three tracked
project skills from optional host tools.
The current product, scheme and application executable are IPXease; its bundle
is IPXease.app. Preserve internal PXEStudio targets, dev.pxestudio signing/service
identities, data roots and preference keys; Scripts/PXEStudio maps the old developer command
name to the canonical SwiftPM product. Preserve
historical PXEase/PXE Studio evidence exactly. Use the paired installer and
protected migration journal for the previous installed app path; do not achieve
a cosmetic rename by replacing authentication namespaces or deleting old state.

Current user instructions define the work. Historical R0 runbooks describe
specific frozen candidates and qualification campaigns; they do not forbid a
newly authorized improvement to current source. Preserve their recorded results
and identities. A changed app needs fresh evidence for affected behavior.

The current completion brief authorizes a high-craft Pro Developer Utility
redesign (comparable to OrbStack, Proxyman 6, and Linear), zero-clipping responsive
layouts across all 9 routes and sheets, and complete `.pkg`, `.dmg`, Homebrew Cask
(template `Packaging/Homebrew/Casks/ipxease.rb.in`), and Sparkle 2 Ed25519 update stream
(`appcast.xml`) distribution. Make each prerequisite understandable and provide
the next useful action. Remove obsolete or accidental UI locks after checking
their underlying requirement; preserve real authorization and boot-readiness
checks. Keep implementation bookkeeping out of routine operator flows.

## Whole-project completion route

For a completion campaign, read the full
[canonical architecture and goal plan](Docs/PXEASE_CANONICAL_COMPLETION_ARCHITECTURE_AND_GOAL_PLAN_2026-08-11.md),
including its dated updates, then the
[current project runbook](Docs/validation/PROJECT_COMPLETION_RUNBOOK_2026-09-30.md)
and [archived status and handoff updates](https://github.com/T-J-X/iPXEase/blob/39e5497a5aa30637e6a37435652bf94d28700b6c/Docs/PXEASE_COMPLETE_PROJECT_STATUS_AND_NEXT_CHAT_HANDOFF_2026-08-11.md).
Use the [v5 scope record](Docs/validation/R0_EXECUTION_SCOPE_2026-08-29-v5.md)
with subsequent explicit owner decisions. The
[September app audit](Docs/validation/APP_COMPLETION_AUDIT_2026-09-30.md) records
entry-state gaps; the [modernization record](Docs/validation/UI_MODERNIZATION_2026-09-30.md)
records later implementation and candidate evidence. Recheck their dates and
identities instead of treating every recorded gap as still present.

The [archived V14 authority index](https://github.com/T-J-X/iPXEase/blob/39e5497a5aa30637e6a37435652bf94d28700b6c/CODEX_LUNA_R0_RUNBOOK_V14/V14_AUTHORITY_INDEX.md) and
packet retain the operational pass contracts and immutable historical
attestation. Use the current runbook to select the next applicable checkpoint;
do not restart at its old Build 98 entry or freeze current design to Pass 09.
Do not edit attested packet bytes merely to refresh status; append current
decisions and evidence in the dated runbook and ledgers.

Track installed UI/lifecycle, measured runtime/performance, clean-tip
qualification, real account/entitlement integration, driver/servicing and
boot-path claims, physical/Secure Boot predicates, immutable soak, fresh clone,
and final release separately. A useful installed app is a milestone; full R0
completion requires the applicable plan gates and Section 19.1. Track X0 expansion
separately. See the [cloud handoff](Docs/validation/CLOUD_NATIVE_HANDOFF_2026-12-26.md)
for the source comparison and the unfinished full gate.

Current authorization persists. Do not reopen a historical permission step
when the active user instructions already authorize its exact action. Continue
independent work when a credential, physical target, host capability, or other
required input is unavailable; record the affected gate truthfully.

## Current completion order

Use the workboard above for active tasks. The owner's October 10 direction
is to finish software implementation before physical testing. Keep relevant
build/regression checks, but defer new physical PXE and installation campaigns
until the software work is complete and the owner resumes that stage. Deferred
hardware results remain unproved; do not make them a prerequisite for fixing
independent UI, configuration, assistant, driver or lifecycle defects.

Treat this as a professional Mac product. Preserve its artwork, native controls,
operator privacy and honest recovery guidance. Keep commercial terms, account
rollout and distribution decisions with the owner.

## Parallel work

Inventory `git status --short` and the current branch before editing. Preserve
concurrent user changes and untracked work. For a task using this saved checkout,
coordinate in place; do not switch branches, reset, stash, or remove work merely
to obtain a clean tree.

The coordinator assigns explicit file or subsystem ownership. Parallel agents
may inspect freely, but must agree before editing the same file. Report changes,
remaining dependencies, and validation to the coordinator. Use the available
collaboration tools for subtasks. Create sidebar chats only when the user asks
for them and the relevant chat tool is available; tool absence does not block
ordinary parallel agents.

One owner at a time controls shared SwiftPM builds/tests, generated Xcode
projects, shared DerivedData, packaging, helper installation, and host GUI
interaction. Coordinate before touching `.build`, `PXEStudio.xcodeproj`, `dist`,
the installed app/helper, or the same desktop session. Independent source edits
and read-only review can continue during a build. After integrating source
changes, the build owner verifies the resulting candidate.

For cloud handoff, preserve unpublished edits first. Fetch the current
`master` and active review heads. Verify signatures and compare trees before
replaying a patch. When a merge changes the commit ID, verify the signed
review and compare its parent and tree with the integrated commit. Record
each signature separately. Use the latest integrated checkpoint on the
workboard to avoid reapplying changes. Keep historical Pass 09
and retired website branches separate. Use the current native queue above
as the task board. Supply the exact parent, candidate tree, changed paths,
source-only diff, SHA-256 and executed checks in the private Library.
The owner signs locally with GPG after verifying the tree. Never push a cloud
checkpoint as the owner. Reconcile concurrent changes before advancing a
review branch. Keep independent work moving while a signature is pending.

## Implementation invariants

- Keep ordinary launches on `StudioServiceEnvironment.makeDefault()`: the current
  `InProcessStudioService` owns the control plane and uses the authenticated
  privileged data-plane runner. `ProductionStudioService` is the retained older
  facade, not the current default. Fixtures belong to test targets; do not revive
  the retired privileged control plane or a hidden demo mode to make UI look ready.
- Launching the app must not start PXE. Start is an explicit operator action;
  Stop and Quit must preserve listener, process, mount, and temporary-share cleanup.
- IPXease is **proxyDHCP-only**. The existing router issues address leases.
- User-owned media is read-only source material and never a cleanup target.
  Preserve bookmarks, descriptor authority, managed-root path checks, durable
  receipts, revision checks, and atomic catalog/publication behavior.
- Preserve authenticated app/helper XPC, exact private-lane peer pairing, and
  distribution-lane identity checks. A Debug app may not match the installed
  privileged helper; do not weaken authentication to make it connect.
- Keep blocked or incompletely prepared images out of client menus. Recognition,
  local parser success, and a passing test do not establish boot support.
- Do not casually change pinned third-party bytes, hashes, licensing, or skill
  provenance. Review an intentional component update as its own change.
- Keep AI optional. Launch and status checks must not run inference; load models
  when the operator requests classification or advice. Generated suggestions do
  not authorize profile publication, service startup, or media qualification.
  Local ISO recognition and Apple on-device Setup Assistant advice are separate
  features. Validate bounded suggestions against current deterministic facts;
  review a disabled draft before any save, enable, or publication action.
- Keep ordinary Windows compatibility bypasses off by default. Explicit lab
  fixtures and already-reviewed saved payloads retain their own choices; a
  missing payload must not silently select lab overrides or a success marker.
- Validate the same materialized profile that Save submits. Preserve existing
  asset identities and metadata on unchanged edits. Prerequisites for adding
  an option must not prevent removing an invalid option or disabling a draft.
- A model first-token or verdict-or-abstention test is not useful-recognition
  proof. Record the actual disposition, latency and measured resource scope;
  releasing engine references does not prove a timed-out physical worker exited.
  Restoring a saved AI preference grants permission, not verified model readiness.
  Passive status reports the last known state; explicit use verifies the payload
  and rechecks permission, revision and cancellation before inference.
- Local model changes bind weights, runtime, framing, sampling and grounding to
  the provider identity. Prepare ignored artifacts explicitly with
  `Scripts/fetch-local-model.sh` before resolving a fresh clone. Keep the owned
  inference child unprivileged and separate from the authenticated PXE runner;
  cancellation retains admission until physical child exit. Retain raw model
  failures separately from grounded suggestion results.
- Preserve editable controls and their state across adaptive layouts. Resize
  must retain keyboard focus, selection and caret position. Prefer one control
  tree with an adaptive layout over separately instantiated editable branches.
  Read the evidence behind existing platform workarounds before replacing them.
- Enforce the **3-Column Maximum Rule** and eliminate nested `GroupBox` clutter:
  never render a persistent right-hand side column inside a destination view
  (`StudioBootProfilesView`, `StudioOverviewView`) simultaneously with
  `StudioStableInspectorColumn`. Consolidate secondary previews and readiness
  inspection into the unified Inspector or collapsible drawers, and use
  `ViewThatFits(in: .horizontal)` on all command/filter strips and segmented
  pickers so zero text or control clipping occurs between `900×620` and `1440×900+`.
- Preserve the schema-3 preference wire contract across the product rename.
  The icon is an optional field; accept and migrate interim schema-4 development
  payloads without resetting shared choices. An older app can omit the icon on
  save; that loss is distinct from catalog or installed-pair compatibility.
- Keep catalog migration and app rollback compatibility separate. Use the
  incoming app's integer catalog-reader declaration and the authenticated
  install/recovery verifier. Do not restore a pre-upgrade catalog over later
  edits. Apple SQLite can retain empty WAL/SHM files after a successful close;
  validate their actual state rather than treating presence alone as corruption
  or deleting them. Main catalog preservation and auxiliary-file equality are
  separate evidence claims.
- Refactor around demonstrated behavior or repeated work. Keep service authority
  and lifecycle ownership explicit; fewer calls alone do not prove equivalent
  authorization or cancellation behavior. Measure broad Observation or rendering
  changes before claiming a performance improvement.

## Build and verification

Start with the [portable tool checks](Docs/Development.md#portable-checks).
Use synthetic fixtures and pinned caches in a source-only environment. Check
`xcode-select -p`, `xcodebuild -version` and `xcrun swift --version` on a Mac.
Read `Package.swift` and `project.yml` for current requirements. Verify the
installed pair independently.

Check storage headroom before a long build campaign or live media preparation.
The production boot-payload budget retains a 10 GiB free-space reserve.
Foundation's important-usage capacity can differ from `df`; retain the actual
observation when diagnosing `capacityExceeded`. Storage regression fixtures
should inject controlled capacity while retaining the reserve and low-capacity
rejection coverage. Do not couple unrelated lifecycle assertions to the host's
changing free space. Recover space through verified development-cache relocation
or disposable intermediates, preserving source media, candidates and evidence.
Do not lower production reserves to make tests pass.

| Purpose | Command from repository root |
| --- | --- |
| Source review with inert boot fixtures | `make check-portable-source` |
| Portable checks including real boot payloads | `make check-portable` |
| Focused native regression | `swift test --filter <relevant suite>` |
| SwiftPM compile/tests | `swift build`; `swift test` |
| Full native repository gate | `make check` / `./Scripts/check.sh` |
| Generate application project | `xcodegen generate --spec project.yml` |
| Build/archive app | `./Scripts/build-app.sh` |
| Launch latest Debug app | `./Scripts/launch-latest-debug.command` |
| Build private paired `.pkg` installer | `./Scripts/build-local-helper-installer.sh` |
| Build release `.pkg` installer | `./Scripts/build-installer.sh` |
| Build private disk image with a fresh paired package | `./Scripts/build-dmg.sh --mode local` |
| Inspect Cask inputs | `./Scripts/generate-homebrew-cask.sh --help` |
| Verify an existing Sparkle key against the project pin | `./Scripts/setup-sparkle-keys.sh --check` |
| Inspect local packaging plan without writing | `./Scripts/publish-update.sh --mode local --dry-run` |

See the [distribution plan](Docs/MASTER_ARCHITECT_PLAN.md#32-native-packaging-and-updates)
for signed release inputs and the separate publication action. Keep the feed
unset until an approved endpoint and its matching public key are available.

`make check` covers pinned payloads, metadata, Swift tests, and the generated
application build. Focused tests are useful during implementation; they do not
replace the full gate at native handoff. Use meaningful regression tests for
state, safety, lifecycle, or interaction bugs. Documentation-only changes need
document/link review rather than an application rebuild.

Concurrency regressions must fail within a bounded wait if the expected request
never begins or a duplicate request is incorrectly admitted. Release retained
continuations and cancel owned tasks on assertion failure as well as success.

The Debug launcher detects an installer-managed helper and offers the installed
app or an explicit Debug build. Respect that distinction. Packaging creates a
new identity; it does not establish installation or live-helper validation.

For GUI changes, inspect the app with the available desktop/accessibility tools
and retain the candidate path, toolchain, and observed result. Exercise relevant
navigation, actions, keyboard/focus, small-window layout, loading/error/empty
states, and accessibility appearance settings. Read `Scripts/` and the current
handover before a real PXE run; verify the selected wired interface and preflight
before Start, and retain Stop/cleanup observations.

Confirm the resulting control state and visible content after an accessibility
action; a successful API return alone is not an interaction result. Inspect
advertised actions, child roles and identifiers. Accessibility frames can include
padding, so a mouse check must hit the painted control as well as the correct app.

## Evidence and completion

Keep current source results, current built artifacts, installed app/helper
results, and historical evidence distinct. Build 116 in the September R0
handover is a recorded accepted predecessor, not proof of newly edited source.
Record exact paths, source revision plus dirty changes where applicable, build
identity, commands, outcomes, and retained evidence for a candidate.

Use truthful `PASS`, `FAIL`, `BLOCKED`, `OPEN`, `NOT_RUN`, and `NOT_APPLICABLE`
statuses. If a tool or host capability is unavailable, state the specific missing
verification and continue work that can be completed. Completion claims require
the applicable UI, lifecycle, boot/install, physical/Secure Boot, soak, and release
evidence; source or VM tests cannot stand in for those independent results.
