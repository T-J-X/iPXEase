# Firmware-specific next-menu preview — 2026-08-10

The Boot Profiles next-plan card now renders separate Legacy BIOS and UEFI
x86-64 branches. Each branch filters the eligible profile projection by its
declared firmware and chooses its own deterministic default; an empty branch
explicitly reports `local boot fallback`. This mirrors the renderer's
firmware-specific menu selection and prevents a default valid for one branch
from being presented as valid to every client.

This is a presentation and projection correction only. It does not infer
firmware support from a filename, partition table, or static ISO property. The
existing image-supported-firmware and client-qualification gates remain
authoritative, so Action Required media stays out of both branches.

Focused direct Xcode 27 arm64 evidence:

- `PXEStudioAppTests/ProfileMutationTests` passed 9/9, including
  `clientMenuFirmwareBranches`, in
  `.build/validation/firmware-preview-profile-tests.xcresult`.
- The build-for-testing product was produced under
  `.build/xcode-firmware-preview`.

The canonical arm64 gate passed after this slice with Swift test summaries of
20 + 170 + 374 + 79 (643 tests total), the arm64 Debug build, production
fixture guard, and Q2 workflow smoke. The retained log is
`.build/validation/check-arm64-firmware-preview-20260810.log`.

Q0/Q1,
Q2, physical PXE, Secure Boot, driver injection, and unattended-install
qualification remain open and are not implied by this preview.
