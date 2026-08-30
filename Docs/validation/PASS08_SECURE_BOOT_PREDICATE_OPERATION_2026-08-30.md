# Pass 08 Secure Boot predicate operation — 2026-08-30

**Disposition before execution:** reviewed, isolated engineering probe only.
This operation cannot produce a Secure Boot PASS. It determines whether the
currently distributable iPXE chain has a matching Microsoft-enrolled OVMF
trust state worth advancing into the full positive/negative S30 matrix.

## Immutable inputs

- Source selection before Pass 08 mutation:
  `30c8eb7421c3d47d499bd18b1b2044b285e9a59e`.
- Official iPXE release: `v2.0.0`; the official release API exposes no later
  release on 2026-08-30.
- Official `ipxe-x86_64-sb.iso`: expected size `4,194,304`, SHA-256
  `23d56089da9879ce8cc7d1ace1b7e917a23d13b1ae352f72e5136f7b7c7c234d`.
- QEMU `11.1.1` executable SHA-256
  `25afcb2986e4a0f2c567de17273f55de3c99792b78a07c99e923bb62024c088f`.
- Ubuntu Noble OVMF Secure Boot code SHA-256
  `08b23c98054a6312306a0e6a3b6fab9cf6f3b0a6300f8ee0254aa5c7514e0aee`.
- Ubuntu Noble Microsoft-enrolled OVMF variables template SHA-256
  `2ef1f9c515fcd9aea8c1d92f71e0c6c2c86b0a28ef615ab42c99a70e74f61d89`.

The OVMF pair is the retained Noble fixture beneath the accepted Q1 firmware
root. The probe copies the variable template; the retained template is never
mounted writable.

## Exposure and expected observation

- Q35, SMM on, TCG, x86-64.
- pflash code read-only and one disposable pflash variable copy.
- official ISO attached read-only as CD-ROM.
- `-nic none`: no LAN, host forwarding, PXEase server, SMB, or qualification
  authority is exposed.
- no writable guest disk, TPM, credentials, or physical firmware change.
- `SecureBoot=01` is required from this enrolled template. A fallback to the
  UEFI shell before iPXE appears is a negative, not an inconclusive positive.
- capture bounded serial/debug output and framebuffer screenshots. Quit by the
  QEMU monitor no later than 35 seconds.

If iPXE appears, stop after recording that predicate result and design the
separate db/dbx/SBAT/tamper/wrong-key/unsigned/full-payload matrix before any
further execution. If iPXE does not appear, the current predicate is false for
this matching standard enrolled trust state; record S30 as fail-closed
Unsupported rather than treating certificate expiry itself as revocation.

## Fresh evidence and cleanup

The root is allocated under
`/Users/terry/Documents/PXE-Evidence/2026-08-30/` immediately before execution.
It contains downloaded-input hash evidence, the disposable variable copy,
serial/debug logs, screenshots, and a bounded result manifest. Cleanup requires
normal QEMU exit, no remaining QEMU PID, no listener introduced by this
operation, no PXEase server start, and no mutation of the retained OVMF or Q1/Q2
evidence roots.
