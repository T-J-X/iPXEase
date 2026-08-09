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
- The focused UI test bundle compiles, but the macOS 27 beta runner has not
  established a pass in this environment because signing/runner bootstrapping
  stalls. Manual accessibility evidence is retained separately.
- The personal local installer/helper, replacement, rollback, and uninstall
  lane still needs an authorized administrator-approved run. Developer ID,
  notarization, and App Store distribution are deferred.
- Automated boot profiles remain disabled until a complete secure delivery
  contract and retained VM/physical qualification exist.

These limitations are product truth, not reasons to loosen readiness badges,
listener authorization, or cleanup safeguards.
