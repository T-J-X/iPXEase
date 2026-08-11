# Installed PXEase UI/settings audit — 2026-08-11

## Result

Observed result: `PASS` for the bounded installed Settings smoke; `IN_PROGRESS`
for the formal S37/B-T4a UI, Accessibility, keyboard, VoiceOver,
localization, viewport, and lifecycle matrix.

The separate native beta-5 `ProductionLaunchUITests` run is
`INCONCLUSIVE`: XCTest built the target but timed out while enabling
automation mode before any test method ran (`passedTests: 0`). It is retained
at:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/S37-production-launch-ui-beta5-20260811/ProductionLaunchUITests.xcresult`

The run transcript is:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/S37-production-launch-ui-beta5-20260811/run.log`

The result summary reports one runner initialization failure:
`Timed out while enabling automation mode.` This does not close or fail the
product UI acceptance gate; it requires a repeatable automation environment.

The audit used Computer Use against the existing installed application at
`/Applications/PXE Studio.app`. It opened Settings and read the live
accessibility tree without changing the installed helper, library, provider
configuration, service state, or update configuration.

## Observed installed state

- Main window reported `Offline`, `192.168.68.107 · en7`.
- Image Library contained seven images and zero `Ready` images. Ubuntu was
  shown as `Action required`; no unsupported image was published.
- Settings → General showed menu-bar presence enabled, crash sharing off and
  not configured, and the truthful quit/listener statement.
- Settings → Storage showed the helper-managed location
  `/Library/Application Support/PXE Studio/Library`, `37.88 GB`, one enabled
  recursive ISO source, and the no-serve-before-validation statement.
- Settings → Appearance reported current dark appearance and delegation to
  macOS Appearance/Accessibility settings.
- Settings → Network reported USB 10/100/1G/2.5G LAN `en7`, IPv4
  `192.168.68.107`, HTTP port `8080`, and `Router only (ProxyDHCP)`.
- Settings → Downloads reported three installed providers and a verification
  policy requiring provenance, exact size, SHA-256, architecture, bounded
  HTTPS staging, and no admission of unverified bytes.
- Settings → Recipe Packs showed the sealed `org.pxestudio.core` pack, Ubuntu
  and Windows recipes as catalog `ready` entries, and derivative recipes as
  detection-only/action-required. The UI explicitly stated that a local
  recipe tier is not a client-boot qualification claim.
- Settings → Security reported an enabled/signed privileged helper,
  established management owner, ProxyDHCP-only safety, managed-library root,
  and explicit Start/Stop separation.
- Settings → Updates reported `Not configured`, stable `0.1.0 (1)`, and a
  disabled update check until a signed HTTPS appcast and Ed25519 key exist.
- Settings → Advanced reported helper-managed default logging and signed
  privileged-helper mode.
- Settings → About & Licences reported PXEase `0.1.0 (1)` and bundled
  dnsmasq/iPXE/wimboot/SwiftNIO/Sparkle notices.

## Follow-up read-only installed sweep

At `2026-08-11T14:03Z`, the installed application was re-opened and Settings
was traversed again with Computer Use. The Settings window exposed a stable
AX navigation list with the eleven panes (`General`, `Storage`, `Appearance`,
`Boot service`, `Network`, `Downloads`, `Recipe Packs`, `Security`, `Support`,
`Updates`, `Advanced`, and `About & Licences`). The nine reachable panes were
read successfully without starting PXEase, changing the library, changing a
provider, changing the update channel, or mutating helper ownership.

The observed values matched the installed-state record above: General was
menu-bar enabled with crash sharing off; Storage showed the managed library
and one enabled recursive source; Appearance was dark and delegated to macOS;
Network was `en7` / `192.168.68.107` / `8080` / Router-only ProxyDHCP;
Downloads showed three providers and exact-byte/SHA-256 admission policy;
Recipe Packs showed the sealed core pack with Ubuntu and Windows catalog
entries plus detection-only derivatives; Security showed an enabled signed
helper and established management owner; Updates was not configured; and
Advanced showed helper-managed default logging. The main window remained
`Offline` with zero `Ready` images.

This follow-up closes the earlier bounded re-open interruption for the
installed Settings observation, but it is still not the formal S37/B-T4a
acceptance matrix.

## Limits

No forced relaunch, service Start, network topology change, or installed
package replacement was performed. Full AX output, keyboard traversal,
VoiceOver, localization, viewport variants, Instruments budgets, and final
installed lifecycle remain open and must be retained as separate acceptance
evidence.

## Focused native beta-5 UI retry

Run: 2026-08-11 14:41–14:43 UTC, Xcode 27.0 beta 5 `27A5237l`, arm64,
fresh DerivedData and result bundle.

The focused method
`ProductionLaunchUITests/testSettingsUsesOneNativeSidebarToggleInTheNavigationPane`
was selected explicitly. The target built successfully, but the XCTest runner
again failed before any test method ran: `Timed out while enabling automation
mode.` The command exited 65 and the result is `INCONCLUSIVE`, not a product
test failure or pass.

Retained evidence:

- `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/S37-focused-ui-beta5-r2-20260811/ProductionLaunchUITests.xcresult`
- `run.log` SHA-256 `48d707b000f81b924a0a1ea19b1809ce27fb4ac05ae1915aec1e113f236ac623`
- `result.txt` SHA-256 `6d2115d4105b4e251af348af18b8f835d4281b5e988711b60cd70a9d5ec45709`

The formal S37/B-T4a UI, AX, keyboard, VoiceOver, localization, viewport,
Instruments, and lifecycle gates remain open pending a working automation
environment and the required installed-candidate matrix.

## Focused native beta-5 UI retry r3

Run: 2026-08-11 16:38–16:39 UTC, Xcode 27.0 beta 5 `27A5237l`, arm64. The
same focused method was selected with fresh derived data and a fresh result
bundle. The target compiled and the XCTest runner launched, but initialization
again failed before any test method ran:

`Timed out while enabling automation mode.`

Result: `INCONCLUSIVE`, exit code `65`, not a product test failure or pass.
Retained evidence is under
`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/S37-focused-ui-beta5-r3-20260811/`;
the `run.log` SHA-256 is
`16fc64642bc88885ad9fb4350462c1ce44ab626bc0415e3e2d1b92b7a681c345`.

## Main-navigation AX follow-up

A read-only installed main-navigation traversal is retained externally at
`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/installed-ui-ax-main-navigation-followup-20260811.md`
with SHA-256
`c386f4f51c949bfcb6f3067bd3638f91294514ac8bf1bb5d871de20cdc015ed9`.
It confirms stable AX labels and truthful Offline/stale/disabled states,
seven catalog images with zero Ready images, and no mutation. Twelve Tab
presses did not expose reliable focus telemetry, so keyboard-only acceptance
remains inconclusive; VoiceOver, localization, viewport, Instruments, and the
formal lifecycle matrix remain open.
