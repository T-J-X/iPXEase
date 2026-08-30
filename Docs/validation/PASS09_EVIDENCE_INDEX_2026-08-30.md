# Pass 09 evidence index — 2026-08-30

**Disposition:** applicable source, model, native UI, accessibility, layout,
keyboard, crash and performance gates are complete. The coherent source
checkpoint commit is recorded as `SOURCE_CHECKPOINT_PENDING` until the frozen
review is accepted and committed.

## Identity

| Dimension | Identity |
| --- | --- |
| Repository | `/Users/terry/Documents/PXE` |
| Branch | `master` throughout; no worktree or feature branch |
| Evidence-root opening commit | `e7749d67230a702eee7168624747425288fbb94c` |
| Frozen working-diff baseline | `0e2bd1743c0ac3f687f941989bc9869721f3121c` |
| Frozen source/test diff SHA-256 | `99d67c56b6d9df307f3f3fc29b37f0cbec0088cd184a6be1e5def6b7b578a6ea` |
| Pass 09 source checkpoint | `SOURCE_CHECKPOINT_PENDING` |
| Evidence root | `/Users/terry/Documents/PXE-Evidence/2026-08-30/pass09-final-closure-20260830T152702Z/` |
| Host | Apple Silicon `arm64`; macOS 27.0 (`26A5421a`) |
| Native UI/trace toolchain | `/Applications/Xcode-beta 2.app`, Xcode 27.0 (`27A5252f`), macOS 27 SDK, Swift 6.4 (`swiftlang-6.4.0.33.1`) |
| Final repository-check Xcode lane | `/Applications/Xcode-beta.app`, Xcode 27.0 (`27A5237l`), macOS 27 SDK, Swift 6.4 (`swiftlang-6.4.0.30.4`) |
| UI topology contract | 900×620 minimum; 1420×880 default; strict 1020 detail breakpoint; 24-point hysteresis; fixed 310 inspector column |

The root's `provenance/README.md` records the opening source identity,
toolchain, exact-window rules and explicit deferrals. The source/test diff was
not changed after it was frozen for final review.

## Final native UI campaign

All passing rows below used one launched `XCUIApplication`, one unique
app-scoped main window and unique window-scoped elements. Ambiguity throws
before interaction. The authoritative paths contain no `activate()` relaunch,
direct Accessibility scripting or arbitrary retry-on-click behavior.

| Retained XCResult | Result | Authority proved |
| --- | ---: | --- |
| `ui/source-actionable-control-room-accessibility-r71.xcresult` | PASS, 1/1 | All nine routes, visible actionable-control census, contrast/AX containment, Network picker interaction and exact Operations-sheet ancestry |
| `ui/settings-account-failclosed-r72.xcresult` | PASS, 2/2 | Settings ordering, fixed window, local version truth and ten unavailable Account & Licence actions with useful reasons |
| `ui/network-breakpoints-system-glass-r73.xcresult` | PASS, 3/3 | Compact/wide Network uniqueness, invariant wide truth, rail state, 995/996/1019/1020 under both sidebar states, and native toolbar glass/action spacing |
| `ui/minimum-keyboard-frozen-r74.xcresult` | MIXED, diagnostic | Minimum nine-route sweep passed; keyboard half correctly exposed that host Full Keyboard Access was disabled |
| `ui/full-keyboard-access-enabled-r75.xcresult` | PASS, 1/1 | Full Keyboard Access route, inspector focus handoff and hidden-control non-invocation; host values were restored exactly afterward |
| `ui/navigation-50-transition-frozen-r76.xcresult` | PASS, 1/1 | Fifty route/resize/inspector transitions in one process, no relaunch, ambiguity, crash or layout cycle |
| `ui/appearance-size-accessibility-frozen-r77.xcresult` | PASS, 1/1 | Sixteen System/Light/Dark and minimum/default/large/full-screen/accessibility cases, including Reduce Motion, Reduce Transparency, Increased Contrast and Differentiate Without Color |

The host Full Keyboard Access settings began as
`FullKeyboardAccessEnabled=0` and `AppleKeyboardUIMode=0`, were temporarily set
to the required 1/3 test state, and were restored to 0/0.

## Screenshots and interaction records

- Retained UI-test attachments under `ui/*-attachments/` include screen frames
  and interaction recordings from the iterative control-room accessibility,
  hosted-inspector, Network and system-glass campaigns.
- `ui/source-actionable-control-room-accessibility-r36-attachments/` through
  `r70-attachments/` preserve ordered defect-discovery/repair frames. They are
  diagnostic provenance when their parent XCResult failed; they are not
  silently promoted to final-pass evidence.
- `ui/pass09-final-lg-clean-campaign-r2-attachments/` retains system-glass and
  multi-route recordings. Earlier prompt-contaminated frames are explicitly
  diagnostic.
- The final r71–r77 bundles contain the authoritative actions/assertions but no
  explicit user attachments; the empty export manifests are retained under
  `screenshots/` rather than mislabelled as images. Exported final diagnostics
  are retained under `diagnostics/{source-actionable-r71,settings-account-r72,network-breakpoints-r73,keyboard-r75,navigation-50-r76,appearance-size-r77}/`.
- Publication/website screenshots remain withheld. Pass 09 source/UI evidence
  does not authorize a marketing or deployed-build claim; an exact installed
  Build 98 media set belongs to the following installed-candidate phase.

## Non-UI verification

| Artifact | Result |
| --- | ---: |
| `logs/swift-test-no-parallel-final.log` | PASS — every SwiftPM executable completed green; the retained final core run reports 108 tests in 19 suites |
| `logs/check-final.log` | PASS — manifests, plist/entitlements, third-party hashes, SwiftPM, deterministic project generation, universal Xcode build, production-fixture guard and Q2 workflow scaffold |
| `git diff --check` | PASS on the frozen snapshot |
| Project file | 236 KB; no generated-project bloat was found |

The Q2 workflow check is deliberately labelled scaffold-only. It does not
qualify a live PXE client, WinPE/Setup, protected SMB or installation outcome.

## Instruments evidence

| Retained trace | Interpretation |
| --- | --- |
| `traces/swiftui-navigation-layout-exact-optimized-release-clean-boundary.trace` | SwiftUI update/layout trace for the stable hosted-inspector/navigation topology |
| `traces/time-profiler-navigation-layout-exact-optimized-release-network-optimized.trace` | Release Time Profiler trace for navigation/layout/Network interaction |
| `traces/animation-hitches-navigation-layout-exact-optimized-release-bounded.trace` | Bounded Animation Hitches trace; duration 5.390915 seconds |

The bounded Animation Hitches exports
`*-hitches.xml`, `*-hang-risks.xml`, and `*-potential-hangs.xml` contain schema
only and no reported rows. The traces are causal performance evidence for the
same final topology; later changes were accessibility copy/semantics and did
not expand the measured layout architecture. They are not physical-client,
installed-package or soak evidence.

## Storage and cleanup

The read-only storage audit found approximately 32 GB in `/Applications`,
7.6 GB in Xcode DerivedData, 6.8 GB in the repository's ignored `.build`, and
149 GB in the retained PXE evidence archive. Only exact reproducible caches
were removed: `.build/xcode-check`, `/tmp/pxease-pass09-final-ui-r3`, and then
the ignored repository `.build` tree. No retained evidence, source, package or
distribution artifact was deleted. Build 98 therefore starts from a fresh
repository build cache.

## Non-passing and open records

- Prompt/notification-contaminated XCResults and the six route-cycle bundles
  named in the Pass 09 handover remain diagnostic/open.
- VoiceOver r33/r34 are OPEN because macOS/Xcode `testmanagerd` crashed while
  querying VoiceOver. They are not app crashes or passing spoken-navigation
  evidence.
- `AX Parent/Child` remains OPEN/no element. The outer native
  `NavigationSplitView` column's sufficient-element description also remains
  OPEN.
- Xcode 27's native `MenuButton`/`PopUpButton` action audit can report no AX
  action even though the separate exact-process control proof opens and closes
  the real menu. The mismatch is retained as a platform limitation.
- Account/sign-in/licensing/billing, Test Boot, physical laptop, Secure Boot and
  Build 98 protected-SMB proof are outside the granted Pass 09 authority and
  are never inferred from this index.

See `PASS09_LIMITATIONS_2026-08-30.md` and
`PASS09_RESULT_2026-08-30.md` for adjudication.
