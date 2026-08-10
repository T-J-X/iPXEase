# Managed ISO partition metadata repair — 2026-08-10

Catalog load now repairs legacy managed ISO rows that have no recorded
partition-layout fact. For each managed ISO with a missing value, PXEase
resolves `Images/<storedFilename>` through the private managed-content root
and reads only the existing bounded 128 KiB header inspector. Missing files,
malformed filenames, symlink escapes, and unreadable descriptors are skipped
without changing the catalog. The resulting GPT, MBR, hybrid, or not-detected
value remains presentation metadata; it does not assert BIOS/UEFI support,
Secure Boot support, readiness, or client publication eligibility.

The direct Xcode 27 arm64 PXEServiceKit run passed 374 tests, including
`catalog load repairs missing partition metadata from the managed ISO header`.
The canonical `ARCHS=arm64 ./Scripts/check.sh` result is retained at
`.build/validation/check-arm64-partition-repair-20260810.log`: SwiftPM
summaries are 20 + 169 + 374 + 79 = 642 tests, the arm64 Debug build and
production fixture guard passed, and the Q2 compatibility workflow passed only
as its documented scaffold smoke.

This repair does not implement a custom recipe, driver injection, firmware
qualification, unattended adapter, or physical PXE evidence. Images whose
boot-critical payload or client qualification is incomplete remain
Action Required or Unsupported by policy.
