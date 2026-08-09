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
- The personal local installer/helper lane now has an explicit arm64 builder,
  exact per-build app/helper CDHash manifest, installation-encoded ownership,
  strict postinstall checks, and uninstall refusal checks. Package version 7
  was installed with authorization; the exact root-owned pair manifest matches
  the installed app/helper and `launchctl print system/dev.pxestudio.daemon`
  reports the expected legacy LaunchDaemon as running. This proves the
  administrator-approved local legacy lane on this machine. It does not prove
  SMAppService approval, notarized distribution, XPC listener isolation,
  replacement, rollback, installed-artifact rejection, full uninstall
  acceptance, or signed helper distribution. The earlier package-5
  `SMAppService` attempt remains recorded as a failed ad-hoc path; the current
  source keeps app-owned registration controls hidden when the installer-owned
  contract is present and surfaces typed fail-closed errors otherwise. The
  local lane uses a deliberately separate ad-hoc library-validation exception;
  Developer ID, notarization, Gatekeeper, and App Store distribution remain
  deferred.
- The installed package-7 app exposed a repeated-`NSXPCConnection.resume()`
  launch trap during live smoke testing. The source fix is validated by the
  35-test XPC suite, the full arm64 gate, and a freshly built package-9 app
  launch; package 9 could not be installed because the non-interactive
  Installer path could not acquire administrator credentials. Package 7 and
  its running legacy LaunchDaemon therefore remain the active installed
  artifact, so installed upgrade/rollback and live post-fix negotiation are
  still unproven.
- Automated boot profiles remain disabled until a complete secure delivery
  contract and retained VM/physical qualification exist.

- A fresh clone of the pushed XPC-lifecycle-fix commit
  `bfb2cec2f8483856446fbdcccd87096bad481709` passed the complete arm64
  `Scripts/check.sh` gate, including 19/153/360/75 SwiftPM tests, the Xcode
  Debug build, production fixture guard, and Q2 structural smoke. This does
  not close the separately listed VM, physical, signed-distribution, or full
  UI-matrix limitations.
- The attempted all-method production UI rerun on this host was interrupted
  by external desktop windows and the Xcode test transport; it is retained as
  diagnostic output only. The accepted focused Settings regression remains
  the current UI evidence, and no new PXEase crash was observed.

These limitations are product truth, not reasons to loosen readiness badges,
listener authorization, or cleanup safeguards.
