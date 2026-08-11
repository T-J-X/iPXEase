# Final fresh-clone beta-5 gate

Date (UTC): 2026-08-11

## Exact-tip reproducibility run

A no-hardlink local clone of the synchronized checkpoint `6d1b088` was
created at:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/fresh-clone-final-beta5-20260811/`

The clone ran the canonical check with Xcode 27.0 beta 5 and the declared
arm64 lane:

```sh
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer \
  ARCHS=arm64 ./Scripts/check.sh
```

The retained log is:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/fresh-clone-final-beta5-20260811/.evidence/check.log`

Result: `All manifest, SwiftPM, and Xcode checks passed (validated
architectures: arm64).` The run passed the 675-test SwiftPM floor (21
integration, 178 app, 392 service, 84 core), the arm64 Debug Xcode build, the
production-content fixture guard, and Q2 compatibility workflow smoke.

## Boundary

This proves exact-tip local reproducibility for the code checkpoint under
test. It does not prove remote synchronization, live PXEase client
qualification, physical hardware, Secure Boot, the formal UI matrix, Windows
SMB hardening, 24-hour soak, or the final Section 19.1 audit. No remote fetch,
push, merge, tag, install, or service lifecycle mutation was performed by
this run.
