# Windows driver-source records — 2026-08-10

PXEase now has a durable, bounded record for a user-reviewed Windows driver
source. The record stores only inventory facts: source kind, a display hint,
the source digest and byte count, INF/executable counts, architecture and
hardware-ID counts, disposition, and revision/timestamps. It does not store a
path or bookmark authority and cannot make an untrusted location authoritative.

The record is persisted in catalog schema 16 (`windows_driver_source`) and is
exposed through the existing generic catalog-metadata surface. The existing
management-owner policy applies to client-writable catalog metadata mutations,
including these upsert/remove operations; revision checks prevent stale edits.
An extracted directory may be `inventoryReady` or `noDriverINF`. A
self-extracting RST/VMD executable is always `requiresExtraction`; PXEase
hashes and identifies it but never executes it.

The Storage settings page now has a read-only **Windows driver sources** review
surface. It loads the bounded records through the existing catalog-metadata
listing path, shows inventory counts/digests and the extraction-required state,
and preserves the last-known error when a refresh fails. The page is intentionally
global inventory rather than per-image configuration: records currently carry no
image/profile association, and the UI cannot select, inject, or publish a driver.

This slice deliberately stops before the dangerous parts of the requested
workflow. It does not extract archives, select a device-specific package for a
guest, mount or modify WinPE, inject drivers, generate unattended seeds, skip
TPM/Secure-Boot/RAM/CPU requirements, or publish a Windows client menu. Those
operations remain fail-closed and require a separately bound extraction,
rollback, and Q2 evidence contract. Ubuntu Q0/Q1 and Windows Q2 qualification
remain open as well.

Validation retained:

- SwiftPM focused inventory + record suites passed 10 tests in 2 suites in
  `.build/validation/windows-driver-source-record-swift-final-20260810.log`.
- Direct Xcode 27 arm64 `PXEServiceKitTests` passed 389 tests in 29 suites;
  result: `.build/xcode-driver-source-record-final2-20260810/Logs/Test/Test-PXE Studio-2026.08.10_04-59-19-+0100.xcresult`;
  log: `.build/validation/windows-driver-source-record-xcode-servicekit-final2-20260810.log`.
- The same direct Xcode invocation completed the Debug build and test
  execution successfully (`** TEST SUCCEEDED **`).
- The canonical `ARCHS=arm64 ./Scripts/check.sh` passed in
  `.build/validation/check-arm64-driver-source-ui-final2-20260810.log`: 20 +
  178 + 389 + 79 = **666 tests**, followed by the arm64 Debug build,
  production fixture guard, and the repository’s Q2 compatibility-workflow
  smoke. That smoke validates scaffold/workflow files only; it is not client
  boot evidence.
- Direct Xcode 27 arm64 focused app tests for the review surface passed 3 tests
  in 1 suite (`WindowsDriverSourcePresentationTests`); result:
  `.build/xcode-driver-source-ui-20260810/Logs/Test/Test-PXE Studio-2026.08.10_05-10-13-+0100.xcresult`;
  log: `.build/validation/windows-driver-source-ui-xcode-20260810-final.log`.

The user-facing source review UI, safe extraction/device matching, WinPE
injection, unattended-install controls, and retained external evidence are
still open. The existing Image Library remains truthful by keeping these
inputs as reviewable, unpublished groundwork rather than presenting them as a
working Windows installer path.
