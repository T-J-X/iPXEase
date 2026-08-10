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
- Canonical `ARCHS=arm64 ./Scripts/check.sh` passed in
  `.build/validation/check-arm64-driver-inventory-20260810.log`: 20 + 174 +
  382 + 79 = 655 tests, followed by the arm64 Debug build, production fixture
  guard, and Q2 workflow smoke.

The Q2 line above is the repository's workflow smoke only. It does not close
Ubuntu/Windows Q0 or Q1, physical PXE, Secure Boot, or signed helper gates.
