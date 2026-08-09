# Active-generation health propagation — 2026-08-09

This is a narrow Stage 3/5 truthfulness checkpoint. It does not qualify a PXE
client boot or replace the immutable active-menu projection work.

## Change

The daemon now carries the generation returned by its atomic publisher into
`BackendStartConfiguration`. The coordinator reports that exact lower-case
generation ID on the backend snapshot and every supervised component. After a
profile, image, recipe-pack, or replay publication, the coordinator updates
all component observations to the newly activated generation without starting,
stopping, or reconfiguring the data plane.

This prevents the Network and Overview surfaces from presenting “generation
unavailable” after a successful publication. A generation ID is observation
evidence only; it does not imply that a physical client reached iPXE or that
the menu is qualified for Ubuntu, Windows, or Secure Boot.

## Evidence

- Direct Xcode 27 arm64 Swift Testing passed the health/telemetry filter in
  `.build/validation/active-generation-health-swift-20260809.log`, including
  the coordinator start and republish propagation assertions.
- The canonical arm64 gate passed in
  `.build/validation/check-active-generation-health-20260809.log` with serial
  summaries of 19, 157, 362, and 75 tests, an arm64 Debug build, fixture guard,
  and Q2 workflow smoke validation.

## Explicit non-claims

- The immutable Active manifest is still not exposed as a generation-bound
  client-menu DTO in the Studio snapshot; the Boot Profiles card remains a
  “next eligible plan” projection.
- No Q0/Q1/Q2 PXEase data-plane run, bridged VM qualification, physical ASUS
  boot, Windows Setup/WinPE acceptance, or Secure Boot acceptance is claimed.
