# Immutable active-menu manifest foundation — 2026-08-09

This is a narrow Stage 5 correctness slice. It binds the menu that is rendered
into an immutable boot generation to metadata in that same generation. It does
not claim client-boot qualification and does not yet expose a generation-bound
menu DTO through XPC or Studio.

## Implemented

- New boot generations use manifest schema v3.
- Each v3 manifest records the exact ordered menu entries, entry title and ID,
  profile/image identity, allowed firmware, script path, effective default, and
  timeout used to render `menu.ipxe`.
- Validation checks bounds, duplicate IDs/paths, safe iPXE identifiers/text,
  route parity, UUID/path bindings, image membership, firmware uniqueness, and
  default membership before an immutable generation can be activated.
- Profile-authored entries bind both the profile UUID and the exact image UUID;
  legacy image-derived entries bind the image UUID only.
- Retained schema-v2 generations remain readable. Their absent menu metadata is
  treated as legacy/unavailable; the implementation never reconstructs a live
  menu from mutable catalog state.

## Evidence

- `.build/validation/active-menu-manifest-focused-20260809-rerun.log` — focused
  profile publication test passed, including v3 metadata assertions and a
  schema-v2 retained-generation validation pass.
- `.build/validation/active-menu-manifest-publication-tests-20260809-final.log`
  — the full `BootPublicationTests` suite passed 22/22.
- `.build/validation/check-active-menu-manifest-20260809.log` — the canonical
  `ARCHS=arm64 ./Scripts/check.sh` gate exited 0 with serial SwiftPM summaries
  of 19, 157, 362, and 75 tests, an arm64 Debug build, production fixture
  guard, and Q2 workflow smoke. The Q2 result is structural workflow smoke,
  not Q2 client-boot evidence.

## Explicit boundary

This metadata is generation-local and is not yet the complete truth surface
requested for the product: the daemon snapshot still needs a locked,
generation-bound Active-menu observation and the Studio UI needs separate
“currently advertised” versus “next eligible plan” projections. Ubuntu and
Windows remain blocked by the existing Q0/Q1 and Q2 policies. No physical PXE,
bridged PXEase data-plane, Secure Boot, unattended-install, or signed-helper
qualification is claimed.
