# PXEase validation checkpoint — 2026-08-09

This is a development validation checkpoint, not a public release.

## Included

- Settings now owns one native sidebar toggle through its bound split-view
  visibility state; it no longer routes through the global responder chain.
- Settings tab changes, hide/show cycles, reopen persistence, and independent
  main-inspector ownership are covered by the UI test source and a live
  accessibility pass.
- macOS 27 disk-image association parsing now ignores unrelated ambiguous
  attachments while remaining fail-closed for ambiguity affecting the exact
  requested ISO. A regression test covers that distinction.
- The canonical arm64 gate passes from the pushed tree, including the full
  serial SwiftPM matrix, generated Xcode project, Debug app, production
  fixture guard, and Q2 workflow smoke.
- The exact retained Windows LTSC media test passes local inspection, asset
  extraction, catalog reopen, and cleanup checks.

## Not released or qualified

No physical PXE boot, bridged VM PXEase data-plane boot, Windows WinPE/Setup
boot, Secure Boot qualification, signed installer, notarization, or automated
profile is claimed by this checkpoint. See the [supported-image
matrix](SUPPORTED_IMAGE_MATRIX_2026-08-09.md) and [known
limitations](KNOWN_LIMITATIONS_2026-08-09.md).
