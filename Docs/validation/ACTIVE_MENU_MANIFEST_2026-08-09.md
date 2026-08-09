# Immutable active-menu manifest foundation — 2026-08-09

This is a narrow Stage 5 correctness slice. It binds the menu that is rendered
into an immutable boot generation to metadata in that same generation and
exposes that metadata as a generation-bound snapshot observation. It does not
claim client-boot qualification.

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
- The daemon snapshot carries an explicit Active/None/Unavailable menu state,
  desired-versus-Active match, generation ID, immutable entries, firmware
  policy, default and timeout. A lightweight locked read validates route
  parity without rehashing multi-gigabyte ISO payloads.
- Studio displays that immutable Active menu separately from its mutable “Next
  eligible plan”; a mismatch or legacy/unavailable observation is shown as
  such and never filled in from desired profiles.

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
- `.build/validation/metadata-active-import-focused-20260809.log` — focused
  Active-menu presentation, Windows metadata, import-cancellation and shell
  truth tests passed.
- `.build/validation/check-metadata-active-import-20260809.log` — the current
  canonical arm64 gate exited 0 with serial SwiftPM summaries of 19, 160, 363,
  and 76 tests (618 total), the production fixture guard, and Q2 workflow
  smoke.
- `.build/validation/check-metadata-active-import-final-20260809.log` — the
  final post-import-progress/remove-control canonical arm64 gate also exited 0
  with the same 19/160/363/76 (618 total) serial summaries, arm64 Debug build,
  production fixture guard, and Q2 workflow smoke.

## Explicit boundary

This metadata is generation-local and is now the complete local observation
slice, but it is not client-boot qualification. Ubuntu and Windows remain
blocked by the existing Q0/Q1 and Q2 policies. No physical PXE, bridged PXEase
data-plane, Secure Boot, unattended-install, or signed-helper qualification is
claimed.
