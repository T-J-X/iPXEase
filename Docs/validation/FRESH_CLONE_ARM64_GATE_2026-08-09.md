# Fresh-clone arm64 gate — 2026-08-09

This record verifies that the synchronized release checkpoint can be checked
from an isolated checkout. It is build and workflow-smoke evidence only; it is
not guest, physical-PXE, Secure Boot, or signed-distribution evidence.

## Exact checkout and command

- Source checkpoint: `188d66abb734596f4b104a38106f56ceedffc82d`
- Checkout: a temporary no-hardlink clone of `/Users/terry/Documents/PXE`,
  detached at the exact checkpoint above.
- Toolchain: `/Applications/Xcode-27-beta-3.app/Contents/Developer`
- Command:

  ```sh
  export DEVELOPER_DIR=/Applications/Xcode-27-beta-3.app/Contents/Developer
  ARCHS=arm64 ./Scripts/check.sh 2>&1 | tee .build/validation/fresh-clone-check-188d66a.log
  ```

- Retained log in the verification clone:
  `.build/validation/fresh-clone-check-188d66a.log`
- Result: exit 0; `All manifest, SwiftPM, and Xcode checks passed (validated architectures: arm64).`

## Results

- SwiftPM test products: 19 + 167 + 367 + 77 = **630 tests passed**.
- Generated Xcode arm64 Debug build: `** BUILD SUCCEEDED **`.
- Production app fixture guard: passed.
- Q2 compatibility workflow: passed its nine-file structural smoke only.

The Q2 smoke does not contain packet captures, console/entrypoint proof,
installer completion, cleanup proof, a physical client, or Secure Boot
qualification. The external and physical gates remain open.
