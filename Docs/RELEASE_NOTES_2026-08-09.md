# PXEase validation checkpoint — 2026-08-09

This is a development validation checkpoint, not a public release.

## Included

- Settings now owns one native sidebar toggle through its bound split-view
  visibility state; it no longer routes through the global responder chain.
  The control is a custom native navigation `ToolbarItem`, so AppKit keeps its
  visible 36 × 36 control outside the traffic lights and delivers clicks in
  both expanded and collapsed states.
- Settings tab changes, hide/show cycles, reopen persistence, and independent
  main-inspector ownership passed the retained macOS 27/arm64 focused UI test
  and a live accessibility pass.
- The live matrix was also manually exercised in the accessible light variant
  with Increase Contrast, Reduce Transparency, and Reduce Motion selected; the
  host was manually restored to its original dark/default accessibility
  settings afterward. This is operator evidence, not retained system-settings
  state output.
- Stale/disconnected shell evidence now drives the server action tint, status
  headline, inspector, and onboarding consistently; the compact Network view
  also refuses to retain the wide rail when the window is too small. Retained
  session, throughput, and service-dependency observations are now presented
  as stale or unavailable instead of appearing current.
- macOS 27 disk-image association parsing now ignores unrelated ambiguous
  attachments while remaining fail-closed for ambiguity affecting the exact
  requested ISO. A regression test covers that distinction.
- Watched ISO source folders now retain an explicit user-controlled order in
  catalog schema 13, while legacy payloads continue to append or preserve
  their existing position. The control plane is now protocol v19 so an older
  helper cannot silently discard a requested folder move or apply the prior
  Windows or Ubuntu client-publication behavior.
- Ubuntu and Windows-family media are now blocked independently by the Studio boot-menu
  projection, helper publication plan, capacity plan, and session preparation.
  A backend-Ready cached snapshot cannot advertise an unqualified family, and
  an Ubuntu/Windows-only desired menu can activate an empty generation and
  revoke the previous routes even when snapshot capacity reports zero available
  bytes. Ubuntu remains blocked pending Q0/Q1; Windows remains blocked pending Q2.
- `Scripts/launch-latest-debug.command` rebuilds the current arm64 Debug app with
  the pinned Xcode 27 binary into a stable path, but now stops first when an
  installer-managed local helper is present so a stale or unpaired Debug build
  is not mistaken for the protected installed app. `Scripts/launch-installed-pxease.command`
  opens `/Applications/PXE Studio.app` for helper validation.
- The canonical arm64 gate passes from the pushed tree, including the full
  serial SwiftPM matrix, generated Xcode project, Debug app, production
  fixture guard, and Q2 workflow smoke.
- The exact retained Windows LTSC media test passes local inspection, asset
  extraction, catalog reopen, and cleanup checks.

## Not released or qualified

No physical PXE boot, bridged VM PXEase data-plane boot, Windows WinPE/Setup
boot, Secure Boot qualification, signed installer, notarization, or automated
profile is claimed by this checkpoint. The Ubuntu and Windows publication
blocks are fail-closed policy, not Q0/Q1/Q2 evidence. Stage 1 is checkpointed; Stages 2–5
remain open and partial, and Stages 6–8 remain open. See the [supported-image
matrix](SUPPORTED_IMAGE_MATRIX_2026-08-09.md) and [known
limitations](KNOWN_LIMITATIONS_2026-08-09.md).

The administrator-authorized package-7 local helper lane is installed and
live: its exact root-owned app/helper pair is recorded, and
`launchctl print system/dev.pxestudio.daemon` reports the expected legacy
LaunchDaemon running. This remains private ad-hoc preflight evidence; it is
not SMAppService approval, signed/notarized distribution, or PXE boot proof.

## Post-checkpoint local XPC fix preflight

- `ServiceXPCClient` now serializes and makes `resume()`/`invalidate()` idempotent;
  this closes the launch-time `_xpc_api_misuse` trap observed in the installed
  package-7 smoke test.
- The fix passed the focused 35-test XPC suite and the canonical arm64 gate
  (19, 153, 360, and 75 tests, Debug build, fixture guard, and Q2 structural
  smoke).
- Package 9 was built and its app launched through onboarding into the main
  window without a new crash report, but the administrator-authorized upgrade
  could not be completed non-interactively. Package 7 remains installed and
  live; this is not a claim of installed post-fix negotiation or release
  qualification.
