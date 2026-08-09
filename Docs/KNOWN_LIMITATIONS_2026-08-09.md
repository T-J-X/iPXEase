# PXEase known limitations — 2026-08-09

PXEase is an implementation foundation and local validation checkpoint, not a
release-qualified PXE appliance. The following limitations are intentional and
must remain visible until the corresponding evidence is retained.

- Bridged QEMU vmnet provisioning is blocked in the current host session by a
  privilege error. User-network firmware/ISO smoke is simulation evidence only.
- Packet capture on the wired interface was denied by the host's BPF
  permission. No physical ASUS-client PXE boot is claimed.
- The Q2 workflow currently validates its manifests and required paths
  structurally; Windows WinPE/Setup and Secure Boot tracks have not completed
  end to end.
- The final native-toolbar Settings sidebar UI regression passed on macOS
  27/arm64: all ten tabs, repeated hide/show, close/reopen, traffic-light
  clearance, singleton state, and main-panel isolation completed in the actual
  Debug product. That focused pass
  does not close the exact 900 × 620 and 1420 × 880 Stage 2 frame-size matrix;
  those exact desktop frames were not captured and accepted in the live pass
  (the retained control-room capture is 1235 × 768).
- The new compact Network layout regression compiles, but its current beta UI
  runner exited before bootstrapping; no Network UI-test pass is claimed.
- Stages 2–5 remain open and partial. The complete UI matrix, correctness and
  security audit, ISO-library/download workflows, and client boot/automation
  contracts have not completed their handoff gates.
- Production client publication now blocks Ubuntu until Q0/Q1 and Windows until
  Q2, and can atomically replace a blocked-only menu with an empty generation.
  No retained evidence record can advance either family yet, so Stage 5
  qualification remains open and neither family is advertised.
- Boot Profiles shows the next eligible publication plan, not generation-bound
  evidence of the currently Active menu. A successful replacement revokes old
  routes, but a post-metadata infrastructure or I/O publication failure can
  leave the previous immutable Active generation authoritative until retry or
  service stop; generation-bound UI projection and fail-closed recovery remain
  open work.
- The personal local installer/helper, replacement, rollback, and uninstall
  lane is not yet implemented or qualified. The bounded ad-hoc app/helper
  identity contract remains implementation work. A true no-Team-ID ad-hoc
  pair has no stable signer identity and would require mutually exclusive,
  exact per-build CDHash requirements plus a root-owned sealed install path;
  that lifecycle is not implemented. The current unsigned or ad-hoc archive is
  therefore not helper-capable. Administrator-approved install and lifecycle
  acceptance must follow. Developer ID, notarization, and App Store
  distribution are deferred.
- Automated boot profiles remain disabled until a complete secure delivery
  contract and retained VM/physical qualification exist.

These limitations are product truth, not reasons to loosen readiness badges,
listener authorization, or cleanup safeguards.
