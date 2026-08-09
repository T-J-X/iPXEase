# Fresh-clone arm64 gate — 2026-08-09

This record verifies that the source checkpoint preceding the later
documentation-only tip can be checked from an isolated checkout. It is build
and workflow-smoke evidence only; it is not guest, physical-PXE, Secure Boot,
or signed-distribution evidence.

## Exact checkout and command

- Source checkpoint: `89831b6c41a6a3d5e56f8cc8b80fc7d8d3497977` (parent of the
  current source checkpoint; later source changes are covered by the
  canonical gate at `8b80a1b`.)
- Checkout: a temporary no-hardlink clone of `/Users/terry/Documents/PXE`,
  detached at the exact checkpoint above.
- Toolchain: `/Applications/Xcode-27-beta-3.app/Contents/Developer`
- Command:

  ```sh
  export DEVELOPER_DIR=/Applications/Xcode-27-beta-3.app/Contents/Developer
  ARCHS=arm64 ./Scripts/check.sh 2>&1 | tee .build/validation/fresh-clone-check-89831b6.log
  ```

- Retained log in the verification clone:
  `.build/validation/fresh-clone-check-89831b6.log`
- Result: exit 0; `All manifest, SwiftPM, and Xcode checks passed (validated architectures: arm64).`

## Results

- SwiftPM test products: 19 + 167 + 369 + 77 = **632 tests passed**.
- Generated Xcode arm64 Debug build: `** BUILD SUCCEEDED **`.
- Production app fixture guard: passed.
- Q2 compatibility workflow: passed its nine-file structural smoke only.

The Q2 smoke does not contain packet captures, console/entrypoint proof,
installer completion, cleanup proof, a physical client, or Secure Boot
qualification. The external and physical gates remain open.
