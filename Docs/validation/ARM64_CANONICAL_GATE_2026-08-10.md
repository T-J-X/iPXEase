# Current arm64 canonical gate — 2026-08-10

The synchronized source checkout used for this run was
`84beb74` (the exact pushed documentation checkpoint over the already-tested
source). This is local source/build
evidence, not PXE client qualification.

Command:

```sh
DEVELOPER_DIR=/Applications/Xcode-27-beta-3.app/Contents/Developer \
  ARCHS=arm64 ./Scripts/check.sh
```

Retained log: `.build/validation/check-current-84beb74-20260810.log`
(local, ignored).

Result: exit 0. The serial SwiftPM products passed 20 + 168 + 369 + 79 =
636 tests. The same run completed the generated Xcode arm64 Debug build,
production-content fixture guard, and Q2 workflow structural smoke. Direct
Xcode 27 arm64 build-for-testing also passed in
`.build/validation/menu-freshness-build-20260810.log`.

Focused publication coverage for the demoted-profile route-revocation slice
passed 1/1 in `.build/validation/demoted-profile-swift-focused-20260810-pass2.log`.
The focused macOS 27 runner for the freshness presentation tests stalled before
executing tests; that interrupted result is not counted as a pass.

The explicit arm64 Release build and production-content verifier also passed:
`.build/validation/release-final-20260810.log` and
`.build/validation/release-final-20260810-content.log`. The app, embedded
daemon, and HTTP server were all arm64. The bounded local XPC peer-identity
suite passed 3/3 in `.build/validation/xpc-peer-identity-final-20260810.log`.
These are local artifact/preflight results only; no helper replacement,
SMAppService approval, notarization, or signed distribution is claimed.

The Q2 result is structural workflow smoke only. Q0/Q1/Q2 client evidence,
physical ASUS PXE, unattended installation, Secure Boot, helper replacement or
rollback, and signed distribution remain open.

## Current synchronized fresh-clone confirmation

The source parent `39275db17fc9a612faa8dbaacc4cbd487b25668c` was also
validated from a local no-hardlink fresh clone before the documentation-only
checkpoint. The arm64 gate exited 0
with 20 + 168 + 369 + 79 = 636 serial SwiftPM tests, the generated arm64
Debug build, production-content fixture guard, and Q2 structural workflow
smoke. The retained log is
`.build/validation/fresh-check-39275db-39275db-20260810.log`.

This is reproducibility/build evidence; it does not close client, physical,
unattended, Secure Boot, helper lifecycle, or signed-distribution gates.
