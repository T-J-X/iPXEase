# PXEase installed Build 117 — 30 September 2026

**PASS: corrected Build 117 is installed, matches the packaged application
bytes, and passed all 11 privileged identity/idle checks.** Installed navigation,
keyboard search and normal idle Quit passed for the observed subset. Editor
layout remains **OPEN**, the Settings handoff is **FAIL**, and initial-status
contradictions remain **OPEN** below. This milestone
does not close CP11, S35 for the new candidate, or the whole-project R0 gates.
Use the [current project runbook](PROJECT_COMPLETION_RUNBOOK_2026-09-30.md) for
the remaining qualification route and the
[modernization record](UI_MODERNIZATION_2026-09-30.md) for earlier source and
preview results. Build 116's accepted results remain predecessor evidence.

## Candidate identity

| Field | Verified value |
| --- | --- |
| Product/version/build | PXEase / `0.1.0` / `117` |
| Installed application | `/Applications/PXE Studio.app` |
| Product source commit | `76e52ec4fdc5a9aaaa3bd7cd1213dc3287ffa72f` |
| Product source tree | `325e8caf78f0a63516005ac4c2b3732f401d77d0` |
| Documentation HEAD at this checkpoint | `63823e7df80a5a3a778e05921bf9b0f80bc42921`; documentation changes do not redefine packaged product bytes |
| Package | `/Users/terry/Documents/PXE/dist/app-completion-build117-20260930-final/PXEStudio-local-helper-0.1.0-117-20260930T085111Z.pkg` |
| Package size / SHA-256 | `81,263,530` bytes / `f97a7994ba73215eb5c2c0af7c23874c89ad06a7de4909f18b048afc0314d6ce` |
| Archive lane | Release, universal `arm64 x86_64`, macOS deployment target `26.0`, private ad-hoc exact app/helper pair |
| Archive toolchain path | `/Applications/Xcode-beta 2.app/Contents/Developer`; exact archive invocation and dependencies retained in `build117-final-package.log` |
| GUI host/toolchain | macOS `27.2` (`26B5091g`), Swift `6.4` (`swiftlang-6.4.0.33.1`, clang `2100.3.33.1`); retained in the installed GUI report |
| Receipt | `dev.pxestudio.local-helper.component`, version `117` |
| Verification observation | `2026-09-30T12:44:48.339583Z` |
| Runner observation | Launchd `dev.pxestudio.daemon`, PID `521`, UID `0`, exact installed helper and runner-only arguments |

The first Build 117 package under `dist/app-completion-build117-20260930`
remains **SUPERSEDED_UNINSTALLED**. It precedes the final firmware label
correction and is excluded from this acceptance.

## Installation and collector history

The first corrected-package installation attempt is retained as **FAIL**:
administrator authorization succeeded, then `installer` rejected the package
path beneath Documents as invalid. Protected-folder access is a possible cause;
that error alone does not establish the diagnosis. `install-build117.log`
preserves this attempt.

The same package hash was staged at
`/private/tmp/pxease-install-117-lqzha31t/PXEase-117.pkg`. Its installation is
**PASS**: `install-build117-staged.log` records “The upgrade was successful,”
and the subsequently observed receipt, bundle version and provenance match
Build 117. The combined installer/collector script returned an error after
installation because the initial read-only collector reported **BLOCKED**.
The reported temporary collector directory was not retained; the staged log
is preserved and its BLOCKED result is not relabelled PASS.

`installed117-unprivileged-current.json` preserves reproduction of the collector
issue: **8 PASS / 2 BLOCKED** identity checks. Both blocked checks were the
multi-architecture `lipo -verify_arch arm64 x86_64` invocation rejected by the
current CLI. The collector now requires an exact `lipo -archs` token set of
`arm64` and `x86_64`, retaining strict all-architecture signature verification
and each architecture's identifier, runtime signature and protected CDHash
comparison. This changes the observation tool only; the app and package bytes
were unchanged.

The original collector is retained as `verify-installed117-original.py`,
SHA-256 `c1048a8a68c2d9918fa900499e09eb787518b562fb8873c5dc059f7813986fd8`.
The corrected `verify-installed117.py` is SHA-256
`9ec6a34a1114a2034b6e5267dc73c618303b320de84e04625f082f7da7642d68`.
The corrected unprivileged pass establishes all ten identity checks, while
explicitly excluding privileged idle/socket observation. The subsequent
administrator-authorized, read-only collector establishes all eleven below;
`installed117-reverification-retention.json` records exit status `0` and the
retained evidence directory. It did not install, launch, start or mutate an
app/helper/service.

## Installed verification

All checks are **PASS** in
`installed-build117/20260930T124448.339583Z/identity.json`, with commands and
the summarized result in the adjacent `commands.json` and `verification.md`:

| Check | Status |
| --- | --- |
| Receipt is Build 117 | PASS |
| Installed application is Build 117 | PASS |
| Installed source provenance matches the packaged commit/tree | PASS |
| Protected paths and application tree ownership | PASS |
| Protected schema-v2 pairing manifest | PASS |
| Application signatures and exact pair, both architectures | PASS |
| Helper signatures and exact pair, both architectures | PASS |
| Deep strict application verification | PASS |
| Exact runner-only launch configuration | PASS |
| Running root runner uses installed helper and runner-only arguments | PASS |
| Idle data plane has no child services or owned network sockets | PASS |

The protected manifest and actual signed components matched the corrected final
candidate's exact hashes:

| Component | `arm64` CDHash | `x86_64` CDHash |
| --- | --- | --- |
| App `dev.pxestudio.app` | `ff87e39c03726fc4de6010479419fdc8e6c4cd16` | `a0a3bc1e0756de301ed38084d46b69d5e6ddd260` |
| Helper `dev.pxestudio.daemon` | `7d52d9190c01e86927da106f29ee29e50a7d3a40` | `6df3488b5c43830fb05337e944dd5dc6f1a8c1a6` |

An independent complete app-tree comparison is **PASS**, observed at
`2026-09-30T12:46:30.873960Z`. `installed117-byte-comparison.json` compares
the installed app against the final packaged app: **284 entries, 160 regular
files, 227,847,978 regular-file bytes, zero differences**. Its scope includes
exact relative paths, types, every regular-file SHA-256 and symlink targets;
ownership/modes and signatures are covered by the separate checks above.
`installed117-file-manifest.json` retains the compared file inventory.

## GUI and subsequent qualification

| Boundary | Status at this record |
| --- | --- |
| Installed normal launch and catalog | **PASS — bounded observation**: `Scripts/run.sh` launched installed Release PID `10565`; two images and seven saved profiles loaded. Installed executable SHA-256 `0ae018ef28132a67b0df2a863d40652816e17419cf2efc58b2972ee94bb00043`. |
| Read-only installed preflight | **PASS — ten reported checks**; app remained Offline and no Start was requested. This does not establish serving or boot readiness for untested media/clients. |
| Nine routes and same-PID transitions | **PASS — bounded observation**: 18 route captures at `900 × 620` and `1,420 × 880`; each selected sidebar route and screen identifier remained distinct. Twenty recorded same-PID Overview/Images transitions at `900 × 620`, `1,280 × 800` and `1,420 × 880` retained unique screen identifiers. |
| Actual keyboard command search | **PASS — bounded observation**: typed Quick Actions, Down/Up selection, typed Network route followed by Return, one no-match group and Escape preserving the route. Relaunched PID `19264` typed Ubuntu, Return revealed one compact Details sheet, and Done dismissed it. |
| Assistant draft safety | **PASS — bounded observation**: actual Review opened the existing profile editor with enabled/default toggles both `0`; Cancel preserved the seven saved profile IDs. No profile was saved or enabled. |
| Reviewed profile-editor geometry | **OPEN — retained layout issue** at the minimum window: the actual review editor was `760 × 785` over a `900 × 620` parent viewport. Native Cancel/Save remained visible, but the sheet exceeded the parent. A subsequent source fix requires its own candidate and fresh evidence. |
| Settings AI availability and Account local route | **PASS — bounded observation**: Gemma classification and Apple setup advice were distinct and available, without inference/toggle changes; account limitations were truthful, and the local Storage route worked. |
| Settings AI → Open Setup Assistant | **FAIL**: the handoff created a second main PXEase window in the same PID, both with an Assistant sheet and the same main-window identifier. The duplicate was cancelled/closed while preserving the original; no profile Save occurred. A subsequent source repair needs fresh candidate evidence. |
| Initial status freshness | **OPEN**: stale hero/sidebar/preflight frames contradicted an Offline toolbar, including previously passing diagnostics with stale evidence. Later 31-sample idle and normal-relaunch traces each retained Offline for about 30 seconds; these do not erase the rendered contradictions or prove universal freshness. |
| Installed normal Quit/relaunch | **PASS — bounded observation**: normal ⌘Q exited PID `10565` in `0.882 s`; normal `run.sh` relaunch produced PID `19264`, then normal ⌘Q exited it in `0.679 s`. No forced termination or authentication prompt was needed. |
| Post-Quit process observation | **PASS — bounded process check only**: only installed idle runner PID `521` remained among the observed PXEase processes, with no HTTP/dnsmasq children. Privileged socket verification was **NOT_RUN** again after Quit; the eleven-check socket PASS above is the prelaunch snapshot. |
| New-source Debug UI automation | **NOT_RUN** for Build 117 by this installed check. The next Debug rebuild includes subsequent source changes and must retain a separate identity/results boundary. |
| Whole CP11 / S37 matrix | **OPEN**; bounded observations do not close the full authority matrix |
| New-candidate Start/Stop, protected-SMB and boot acceptance | **NOT_RUN** by this installation/identity verification |
| Physical/Secure Boot, immutable 24-hour soak, fresh clone and final release | **OPEN / NOT_RUN**, as applicable |

The [bounded installed GUI report](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-01/gui-installed117-20260930/inspection.md)
retains the complete observations, limitations and actual observer corrections.
The GUI evidence directory is `gui-installed117-20260930/` under the retained
root. Its `launch-identity.json`, `route-matrix.json`,
`same-pid-20-transitions.json`, `preflight-observations.json`,
`keyboard-palette-result.json`, `palette-existing-image-result.json`,
`workflow-result.json`, `normal-quit-result.json`, `relaunch-identity.json` and
`final-normal-quit-result.json` bind the observations above. Profile Save,
PXE Start, imports, downloads/publication and original media writes were not
performed. Further utility, editor, settings or status source repairs underway
are future-candidate work and are not present in installed Build 117.

The normal installed appearance was also checked in the foreground. Earlier
grey captures reflected inactive-window styling: native AX values for the local
controls remained enabled. Persistent search clipping was not established;
its full placeholder returned after a one-second resize settling observation.
VoiceOver, localization, actual accessibility preference changes, onboarding,
manipulated empty/error catalogs and the full import/source-mutation matrix
remain **NOT_RUN** in this bounded pass.

An idle launchd runner is expected. Zero owned sockets and child services before
the app launch establish the observed inert installation. Normal idle Quit is
observed separately above; neither proves Start/Stop, reboot or cleanup after
serving. No public Developer ID, notarization or release claim follows from this
private pair.

## Retained evidence

Evidence root:
`/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-01`.

| Evidence | SHA-256 |
| --- | --- |
| `installed-build117/20260930T124448.339583Z/identity.json` | `912fdd64fb81eeaa807ad8676f9a0dd4f0178f5948bbca333b388ff263d1d5da` |
| `installed-build117/20260930T124448.339583Z/commands.json` | `8c7c37064bc9c39a45c20ef0a426659a76dc0f3bcb023e6122573b41f3e0da75` |
| `installed-build117/20260930T124448.339583Z/verification.md` | `bfb466862a0b6e589f42b6ba5f1f1109e154a08caf8786cbb6eadf71267f2cc9` |
| `installed117-byte-comparison.json` | `65d429548201c865776d377cc10a2f34760ab4ecaed61f6770d2fead58afffc8` |
| `installed117-file-manifest.json` | `39780eb5be06b46edc5da9f43d6927633b5e31e6490eeb1bf664bf5a37bd623e` |
| `gui-installed117-20260930/inspection.md` | `533ec3e21362d673564e0e530727208657398604cd7a93fcae43a651c540b954` |
| `gui-installed117-20260930/evidence-sha256.json` — 118 retained files | `e1749e097eb3f969dbaec1d4de618f32ed16bcd4766ada7aaa26a14d0d3f45de` |

Earlier pending-installation and retry checkpoints remain dated historical
observations. This later installed identity supersedes their mutable receipt
status, while retaining the failed attempt and collector outcomes.
