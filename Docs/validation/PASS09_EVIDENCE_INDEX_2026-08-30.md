# Pass 09 evidence index — finalized 2026-09-01

**Disposition:** applicable native source, model, UI, layout, keyboard,
bounded accessibility, crash, and performance gates are complete at source
checkpoint `a99952844c2e9d1825a054200d3e35507fc82551`. Named platform,
tooling, installed-candidate, network, account, and physical limits remain
`OPEN` or deferred exactly as listed below.

## Final identity

| Dimension | Identity |
| --- | --- |
| Repository | `/Users/terry/Documents/PXE` |
| Branch | `master` throughout; no worktree or feature branch |
| Pass 09 baseline | `2770a7b9df1a52014277ece2d34e6bfa9f1409ae` |
| Historical reviewed closure | `f164f83dd0e5033f33e295ba7b234fa0b3152b32`; scoped diff SHA-256 `809b8add6d1a9a80ebdcf4a766ba343f9392079cc87b316f2bd9df7b964db380` |
| Final image-source/layout checkpoint | `938de878085e4cfdee9121cac5e61e9cc824429b` |
| Final Pass 09 source checkpoint | `a99952844c2e9d1825a054200d3e35507fc82551` |
| Final source tree | `6ec0b5fe14e622ead2b32f5620d04a3d95944128` |
| Post-push source identity | local `HEAD`, fetched `origin/master`, and `git ls-remote origin refs/heads/master` all matched `a99952844c2e9d1825a054200d3e35507fc82551` |
| Primary evidence root | `/Users/terry/Documents/PXE-Evidence/2026-09-01/pass09-control-contract-4281cbfe-20260901T053900Z/` |
| Performance evidence root | `/Users/terry/Documents/PXE-Evidence/2026-09-01/pass09-performance-final-4281cbf-20260901T042729Z/` |
| Host | Apple Silicon `arm64` MacBook Pro; macOS 27.0 (`26A5421a`) |
| Primary toolchain | `/Applications/Xcode-beta 2.app`; Xcode 27.0 (`27A5252f`); Swift 6.4 (`swiftlang-6.4.0.33.1`) |
| Additional retained UI lane | `/Applications/Xcode-beta.app`; Xcode 27.0 (`27A5237l`); every XCResult retains its own metadata |
| UI topology | 900×620 minimum; 1420×880 default; 1728×1117 large; strict 1020 detail threshold; 24-point hysteresis; fixed 310 inspector column |

The primary root contains `PASS09_FINAL_EVIDENCE_README.md`, canonical
directory tree manifests, and `evidence-manifest.json`. The V10 validator
passes schema, semantic, authority, artifact, and tree-hash verification. Its
overall result is truthfully `SUBSET`, because the legacy canonical Codex PASS
profile requires desktop apps, fast/ultra mode, MCP coordination, and parallel
review to be disabled. Product acceptance is adjudicated from the exact
source, checks, XCResults, and traces below rather than by falsifying those
execution-substrate fields.

## Final source and build checks

| Check | Result and boundary |
| --- | --- |
| `git diff --check` | PASS for both reviewed source checkpoints and final documentation preparation |
| Focused inspector/token/onboarding policy suites | PASS; final policy run 17/17 |
| Full `swift test --no-parallel` | PASS after final source repair |
| `./Scripts/check.sh` | PASS: manifests/licences, serial Swift suites, deterministic project generation, universal `arm64 x86_64` app/helper build, linkage, production-fixture guard, and Q2 scaffold smoke |
| `final-938de878/build-for-testing-938de878.xcresult` | PASS build-for-testing; final gated onboarding repair was then compiled and exercised by r4 |
| Project file | Approximately 236 KB; no generated-project bloat was found |

The Q2 workflow check is scaffold-only. It does not qualify a live PXE client,
WinPE/Setup, protected SMB, or an installation outcome.

## Final native UI campaign

Every accepted UI row used one launched `XCUIApplication`, one unique
app-scoped main window, unique window-scoped controls, foreground-state guards,
and no retry-on-click or crash-resurrecting `activate()` path.

| Retained XCResult | Result | Authority proved |
| --- | ---: | --- |
| `ui-image-layout-1400-authority-r3.xcresult` | PASS, 1/1, 82.188 s | Image controls remain present and non-overlapping while the grid expands across the available 1400-point detail width |
| `ui-iso-folders-modal-scope-r7.xcresult` | PASS, 1/1, 27.055 s | Exact active ISO-folder sheet, stable controls, typed close/keep-editing behavior, and modal scope |
| `ui-source-actionable-accessibility-final-modal-scope-r2.xcresult` | BOUNDED PASS, 1/1, 200.230 s | Nine-route source-actionable accessibility audit with exact modal scope and narrow Xcode-native exclusions |
| `ui-restart7-network-compact-r1.xcresult` | PASS, 1/1 | Unique compact Network descendants and state-independent fit truth |
| `ui-restart7-inspector-breakpoints-r1.xcresult` | PASS, 1/1 | Actual 995/996/1019/1020 detail-region behavior with sidebar combinations |
| `ui-restart7-transition50-r1.xcresult` | PASS, 1/1, 157.745 s | Fifty route/resize/inspector transitions in one process; no replacement process, ambiguity, crash, or layout cycle |
| `final-938de878/ui-appearance-size-accessibility-938de878.xcresult` | PASS, 1/1, 338.705 s | Sixteen System/Light/Dark, minimum/default/large/full-screen, Reduce Motion, Reduce Transparency, Increased Contrast, and Differentiate Without Color cases |
| `final-938de878/ui-full-keyboard-access-938de878-r1.xcresult` | PASS, 1/1, 23.173 s | Keyboard route, inspector focus handoff, and hidden-control non-invocation; host settings restored afterward |
| `final-938de878/ui-onboarding-legacy-938de878-r4.xcresult` | PASS, 4/4, 178.759 s | Legacy and current onboarding contracts using the final UUID-token-gated test authority and fresh per-transition sheet queries |
| `final-938de878/ui-voiceover-bounded-938de878-r1.xcresult` | OPEN, failed 0/1 | Xcode timed out while enabling VoiceOver and lost the testmanagerd connection; no PXEase crash and no spoken-traversal claim |

The final directory name `final-938de878` predates the narrow onboarding
checkpoint. It is a historical subdirectory label, not source authority. The
root manifest and this index bind the final source to `a9995284`; r4 directly
exercises the gated delta. Appearance/layout product behavior is unchanged by
that default-off test-only authority.

Earlier minimum restart4 destination, ISO-folder, source-folder, and sidebar
geometry XCResults remain retained and passed. Earlier prompt-contaminated,
ambiguous-window, stale-query, and failed defect-discovery results remain
diagnostic and are not promoted.

Full Keyboard Access host values began as
`FullKeyboardAccessEnabled=0` / `AppleKeyboardUIMode=0`, were temporarily set
to 1/3 for the bounded test, and were restored exactly to 0/0.

## Instruments evidence

The performance root is source-bound to
`4281cbfe2e774bbd13f894ca83d22982c585c938`, an ancestor whose measured
destination-host, NavigationSplitView, hosted inspector, Network, and
accessibility topology is unchanged by the later source-folder and onboarding
repairs. `ARTIFACT_SHA256.txt` and the final root's canonical tree manifests
bind the retained files and complete trace bundles.

| Artifact | Disposition |
| --- | --- |
| `swiftui-normal.trace` | PASS: zero >250 ms potential-hang rows, zero hang-risk rows; one 16.67 ms render hitch |
| `time-profiler-normal.trace` | PASS: zero >250 ms potential-hang rows and zero hang-risk rows |
| `swiftui-reduce-motion.trace` | PASS: zero potential-hang, hang-risk, and hitch rows |
| `swiftui-reduce-transparency.trace` | PASS: zero potential-hang, hang-risk, and hitch rows |
| `animation-hitches-normal.trace` | OPEN diagnostic: Xcode 27 recorder serialization ran away and was externally bounded; no Animation Hitches PASS is claimed |
| Per-route cold/warm attribution | OPEN: optimized type erasure does not expose defensible route anchors; no timing is inferred from sleeps or enum order |

These are local source/runtime responsiveness records, not installed Build 98,
physical-client, network, or soak performance evidence.

## Screenshots and interaction records

- Iterative XCResult attachments and interaction recordings remain under the
  primary root and older immutable Pass 09 roots. Failed parents remain
  diagnostic even when a later repair passed.
- Final accepted XCResults contain authoritative actions/assertions but do not
  all contain explicit screenshot attachments. Empty export manifests are not
  relabelled as images.
- The exact native-menu action mismatch and Overview bottom scroll-edge
  contrast sampler are retained as text/tool records, not hidden.
- Publication/website screenshots remain withheld. Publication-quality media
  must come from the exact installed candidate accepted by Pass 10 and belongs
  to Pass 11.

## Storage and cleanup

Only explicitly resolved reproducible caches and temporary products were
pruned. No retained evidence, source media, old unattended Windows image,
package/distribution artifact, user data, or source was deleted. The ignored
repository `.build` cache was removed after validation so Pass 10 starts its
fresh lifecycle build without inheriting those products. The old unattended
Windows image remains retained until Pass 10 replacement acceptance and a
separate exact deletion authority.

## OPEN and deferred records

- VoiceOver spoken traversal: `OPEN` due to Xcode/testmanagerd enablement loss.
- AX Parent/Child and the outer split-view sufficient-element description:
  `OPEN/no stable element`.
- Exact native `MenuButton`/`PopUpButton` AX action enumeration: `OPEN` Xcode 27
  mismatch after separate exact open/close action proof.
- Exact `overview.testBoot` bottom scroll-edge contrast sample: `OPEN` bounded
  Xcode 27 raster anomaly; any changed identifier/signature/geometry fails.
- Animation Hitches serialization and exact per-route performance attribution:
  `OPEN`.
- Account/sign-in/licensing/billing and physical laptop/Secure Boot: Pass 14.
- Test Boot: disabled pending a reviewed generic client-only launcher.
- Build 98 package/install/lifecycle and unattended-first protected SMB:
  Pass 10.

See `PASS09_LIMITATIONS_2026-08-30.md`,
`PASS09_CONTROL_LEDGER_2026-08-30.md`, and
`PASS09_RESULT_2026-08-30.md` for the final adjudication.
