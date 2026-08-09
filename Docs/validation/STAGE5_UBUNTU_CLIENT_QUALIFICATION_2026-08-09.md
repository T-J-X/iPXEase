# Stage 5 Ubuntu client-qualification fail-closed checkpoint — 2026-08-09

This is a narrow production-truth checkpoint built on repository checkpoint
`0d0ac3d1e3516dc0e18a387304a19a45fcfcfd50`. It is not Q0/Q1 client-boot
qualification and does not close Stage 5.

## Policy boundary

- Local Ubuntu ISO validation, extracted assets, recipe binding, and a Ready
  catalog record do not prove that a firmware client reached iPXE, selected the
  declared entrypoint, or booted the installer/live environment.
- `BootClientPublicationPolicy` now returns the explicit
  `ubuntuQ0Q1EvidenceRequired` reason for Ubuntu. Studio and the helper already
  consume that shared policy, so a backend-Ready or stale fixture snapshot is
  excluded from the next client menu, session preparation, capacity planning,
  and immutable publication.
- A desired menu containing only blocked Ubuntu and Windows profiles can
  activate a sealed empty generation even when available snapshot capacity is
  zero. The prior eligible route is then unreachable rather than remaining
  falsely advertised.
- The control-plane contract is protocol v19. A v19 app and a pre-policy v18
  helper cannot negotiate successfully, preventing an installed older helper
  from bypassing the Ubuntu rule.
- There is deliberately no evidence override. The existing generic
  `CompatibilityEvidence` rows are not bound to the exact image digest and
  byte count, recipe-pack manifest, firmware target, declared entrypoint,
  product/helper build, immutable evidence bundle, cleanup result, or reviewed
  disposition. Q2 workflow smoke is scaffold validation and cannot unlock a
  client-publication family.

## Focused evidence

Direct Xcode 27 beta 3 arm64 Swift tests first passed the five focused policy,
Studio projection/adaptation, publisher replacement, and legacy-publication
cases. A wider retained run at
`.build/validation/ubuntu-q0q1-focused-wide.log` passed 111 tests across seven
suites, including boot publication, readiness, removal, operation journal, and
the protocol-v19 XPC contracts.

The final canonical command was:

```sh
DEVELOPER_DIR=/Applications/Xcode-27-beta-3.app/Contents/Developer \
ARCHS=arm64 ./Scripts/check.sh
```

It exited 0. The retained
`.build/validation/check-arm64-ubuntu-q0q1-final.log` records exact passing
summaries of 18 tests in 3 suites, 151 in 26, 351 in 24, and 75 in 16. It then
regenerated the Xcode project, completed the arm64 Debug build, passed the
production-content fixture guard, and passed the Q2 compatibility-workflow
smoke.

## Explicit non-claims

- No PXEase data-plane Q0/Q1 run, bridged VM boot, physical ASUS boot, packet
  capture, installer/live entrypoint, or cleanup acceptance is claimed.
- The Q2 smoke result validates workflow files only. It is not Linux, Windows,
  Secure Boot, VM, or physical-client evidence.
- Ubuntu remains Action Required and unadvertised until a separately reviewed,
  immutable, image-bound qualification record and real Q0/Q1 evidence exist.
- Interactive versus unattended Ubuntu delivery remains fail-closed. No
  placeholder toggle, seed transport, secret handling, recovery path, or
  automated adapter was enabled by this checkpoint.
- An isolated Ubuntu Desktop NoCloud preflight later proved only that the
  guest fetched hashed `meta-data` and `user-data`; the guest did not produce
  its qualification marker, and a disk-only follow-up did not boot the
  resulting qcow2. The retained record is
  `UBUNTU_UNATTENDED_NOCLOUD_VM_2026-08-09.md`; it does not advance Q0/Q1 or
  enable unattended publication.
