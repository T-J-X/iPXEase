# PXEase known limitations — 2026-08-29

This is the current limitations record. It supersedes the live-status text in
`KNOWN_LIMITATIONS_2026-08-09.md`; the older file remains historical evidence
of what was open before Q1 and Q2 execution.

PXEase now has retained end-to-end attended and unattended evidence for Q1
Linux and Q2 Windows protected SMB. Both gates are closed. R0 is still open for
the independent work below.

## Compatibility boundaries

- The current Q1/Q2 qualifications use QEMU q35/TCG, UEFI, bridged `en7`, and
  the exact retained media/profile identities. They do not claim representative
  physical-PC compatibility.
- Secure Boot remains disabled/Action Required until the complete current
  signing and firmware chain passes Pass 08. A successful unsigned UEFI route
  is not a Secure Boot result.
- Windows qualification is exact to Windows 11 IoT Enterprise LTSC 2024 x64,
  release 26100.1742, WIM index 2 (`IoTEnterpriseS`). It does not qualify other
  Windows revisions, architectures, WIM indexes, legacy BIOS, or vendor driver
  combinations.
- Ubuntu qualification is exact to the retained 24.04.4 Desktop amd64 image and
  its attended/unattended profile bindings. Debian, Fedora, Arch, and derivative
  rows remain detection/recipe foundations only.
- NIC, NVMe/AHCI, VMD/RAID, storage-controller, firmware, and platform-specific
  driver coverage still needs the declared capability matrix and physical
  evidence. No generic driver claim follows from QEMU's emulated devices.

## Protected Windows SMB boundary

- The supported Q2 topology intentionally keeps `sources/install.wim` on a
  one-time, signed/encrypted, read-only protected SMB3 source while attaching a
  bounded hash-bound local media-layout ISO through Windows VirtDisk. Windows
  Setup requires both identities. Removing either one reopens the failure that
  produced `CDlpActionWimLayout::ActionMediaToLayout` / `0x8007003A`.
- The opaque share, account, password, and one-time token are deliberately not
  retained in documentation. Evidence records fingerprints, lifecycle, ACL,
  endpoint, signing/encryption, read-only verification, and exact cleanup.
- The temporary `Z:` mapping is diagnostic/verification authority only. It is
  detached before Setup; the authenticated deviceless UNC session remains for
  `install.wim`.
- The Overview throughput chart measures Swift HTTP boot-asset traffic. Native
  SMB 445 traffic is not metered by that chart. Current source labels the chart
  accordingly and presents protected Windows source readiness separately.

## Startup and performance

- The measured post-preflight server-start transaction currently takes about
  146 seconds on the qualification host. Roughly 90 seconds is a fixed APFS
  snapshot SMB-share stabilization hold; authenticated mount verification takes
  about 12 seconds, and TFTP/publication startup contributes roughly 30 seconds.
- This is product startup latency, separate from slow QEMU TCG guest execution.
  Pass 12 must replace the fixed delay with condition-based readiness, safely
  parallelize independent staging, cache stable TFTP manifest work, retain the
  fail-closed transaction order, and work toward the roughly 10-second product
  target.
- The proven Q2 transaction order is frozen for the current qualification. The
  performance refactor must not be mixed into Q2 closure or assumed safe from a
  stopwatch result alone.
- Installed Build 97 fixes post-Q2 offline startup composition and data-root
  migration detection. It deliberately does not shorten the protected server
  startup path or change the qualified SMB/media transaction; that remains
  Pass 12 work.

## Release, lifecycle, and UI work

- The current personal lane uses an ad-hoc, hash-bound app/helper package.
  Developer ID signing, notarization, Gatekeeper distribution, and public
  updater acceptance remain separate optional/public-release work.
- Pass 10/S35 is closed for exact installed Build 116. Destructive package
  rows are explicitly inherited only where the controlling Build 103→116
  lifecycle components are byte-for-byte identical. Physical sleep and live
  network disruption were not forced; exact source tests cover those software
  transitions without making a physical-network claim.
- Pass 11 still owns the complete installed UI and accessibility matrix. Focused
  SwiftUI modernization and tests do not by themselves close live visual,
  keyboard, VoiceOver, Reduce Motion, or frame-size acceptance.
- The current UI uses an immutable active-generation menu and a separate next
  publication plan. Broader failure/recovery coverage for all publication
  mutation types remains part of final lifecycle/release work.
- The separately requested branded graphical iPXE client menu is product work
  outside Q2 closure and is being handled independently. The wrong logo shown in
  earlier chat material is not an accepted asset.

## Final R0 work

- Pass 08: exact qualification-campaign/publication admission, recipe packs,
  Secure Boot, and Gemma trust.
- Pass 09: representative physical wired-IPv4 client.
- Pass 10: helper/app lifecycle and S35 — `PASS / CLOSED` for Build 116.
- Pass 11: UI/Image Library/accessibility.
- Pass 12: runtime and server-start performance.
- Pass 13: clean current-tip qualification.
- Pass 14: frozen-candidate qualification.
- Pass 15: uninterrupted 24-hour S39 soak.
- Pass 16: S40-S44, fresh-clone/release audit, Section 19.1, claims and cleanup,
  then final freeze.

Historical Build 90/91 failures, Build 95 package/evidence, and all retained
roots remain protected until the final audit authorizes exact recoverable
cleanup. Broad deletion by glob is never part of a qualification closeout.

An install transaction that reaches its declared QEMU runtime bound may still
prove exact host cleanup, but it does not prove a terminal guest result. Current
install qualification runners opt into an explicit pre-bound guest/QEMU exit
contract and fail after cleanup when that exit is absent.
