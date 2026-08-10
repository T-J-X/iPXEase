# Windows driver inventory — 2026-08-10

PXEase now has a bounded, read-only inventory primitive for the Windows
driver workflow. A user-selected extracted directory is scanned for regular
`.inf` files only; the inventory records a deterministic source digest, INF
provider/class/version, architecture decorators, and hardware IDs such as
Intel PCI and storage-controller identifiers. Symlinked roots and entries,
oversized sources, excessive INF counts, and malformed inputs fail closed.

A user-supplied RST/VMD self-extracting `.exe` is recognized and hashed but is
classified `requiresExtraction`. PXEase does not execute it, infer its
contents, or treat it as injected. No ISO is modified and no WinPE image is
published by this slice.

The inventory also produces a digest-bound review plan for a target
architecture and requested hardware IDs. It selects only architecture- and
ID-matching INF records; an executable source, missing INF, unsupported
architecture, or uncovered hardware ID remains blocked. This plan is still
not permission to inject or publish.

This is groundwork for the requested Windows install driver picker: a later
qualified WinPE path must add safe extraction, architecture/device matching,
user confirmation, injection, rollback, and exact evidence binding. Rufus-like
unattended options (local account, TPM/Secure-Boot/RAM/CPU bypasses, or seed
injection) remain disabled and unimplemented; static metadata and this
inventory are not Q2 evidence.

Validation retained:

- Direct Xcode 27 arm64 Debug build-for-testing passed in
  `.build/xcode-driver-inventory-20260810` (`** TEST BUILD SUCCEEDED **`).
- Direct Xcode `test-without-building` passed the focused
  `PXEServiceKitTests/WindowsDriverInventoryTests` suite: 3/3, with the
  result at `.build/xcode-driver-inventory-20260810/Logs/Test/Test-PXE Studio-2026.08.10_04-21-34-+0100.xcresult`.
- The matching SwiftPM-focused run passed 3/3 in
  `.build/validation/windows-driver-inventory-swift-20260810.log`.
- The expanded SwiftPM-focused run passed 6/6, including architecture,
  complete hardware-ID coverage, and
  hardware-ID selection plus executable-source blocking, in
  `.build/validation/windows-driver-selection-safety-swift-20260810.log`.
- The matching direct Xcode focused run passed 6/6 in
  `.build/xcode-driver-selection-safety-20260810/Logs/Test/Test-PXE Studio-2026.08.10_04-30-23-+0100.xcresult`.
- Canonical `ARCHS=arm64 ./Scripts/check.sh` passed in
  `.build/validation/check-arm64-driver-selection-safety-20260810.log`: 20 +
  174 + 385 + 79 = 658 tests, followed by the arm64 Debug build, production fixture
  guard, and Q2 workflow smoke.

The subsequent startup-state correction was verified separately. The empty
Studio snapshot now says `Connecting to privileged helper…` until an XPC
observation supplies an authoritative stale or unavailable reason; a real
failure still replaces that copy with its reason. SwiftPM
`StudioShellStatusTests` passed 7/7 in
`.build/validation/studio-shell-connecting-swift-20260810.log`. The direct
Xcode 27 arm64 test passed 7/7 with `** TEST EXECUTE SUCCEEDED **` in
`.build/validation/studio-shell-connecting-xcode-test-20260810.log`.
The canonical follow-up gate is
`.build/validation/check-arm64-shell-connecting-20260810.log`: 20 + 175 +
385 + 79 = 659 tests, arm64 Debug build, fixture guard, and Q2 workflow
smoke all passed. The installed LaunchDaemon was independently observed
running; this copy change only prevents an unobserved startup from being
reported as a confirmed disconnect.

The Q2 line above is the repository's workflow smoke only. It does not close
Ubuntu/Windows Q0 or Q1, physical PXE, Secure Boot, or signed helper gates.

## Subsequent durable-record checkpoint

The follow-on schema-16, owner-gated source-record slice is documented in
`Docs/validation/WINDOWS_DRIVER_SOURCE_RECORDS_2026-08-10.md`. Its final
canonical gate passed 20 + 175 + 389 + 79 = 663 tests. The record persists
bounded inventory facts and revisioned review state only; extraction,
injection, unattended options, and Q0/Q1/Q2 qualification remain open.
