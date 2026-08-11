# Final fresh-clone beta-5 gate

Date (UTC): 2026-08-11

## Exact-tip reproducibility run

A no-hardlink local clone of the post-remediation checkpoint `7558ce6` was
created at:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/fresh-clone-post-s19n-frozen-20260811/`

The clone ran the canonical check with Xcode 27.0 beta 5 and the declared
arm64 lane:

```sh
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer \
  ARCHS=arm64 ./Scripts/check.sh
```

The retained log is:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/fresh-clone-post-s19n-frozen-20260811/.evidence/check.log`

Result: `All manifest, SwiftPM, and Xcode checks passed (validated
architectures: arm64).` The run passed the 676-test SwiftPM floor (21
integration, 178 app, 393 service, 84 core), the arm64 Debug Xcode build, the
production-content fixture guard, and Q2 compatibility workflow smoke.

## Boundary

This proves exact-tip local reproducibility for the frozen local checkpoint
under test. It does not prove remote synchronization, live PXEase client
qualification, physical hardware, Secure Boot, the formal UI matrix, Windows
SMB hardening, 24-hour soak, or the final Section 19.1 audit. No remote fetch,
push, merge, tag, install, or service lifecycle mutation was performed by
this run.

## Current-tip rerun after local Release/UI evidence

After the local Release, helper-package, and installed-UI evidence commit
`811f65b1ae5157a920e847ee86e09ef8eeac9eed`, a second no-hardlink clone was
created at:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/fresh-clone-current-tip-811f65b-20260811/`

The check was run from inside that clone (not from the source checkout):

```sh
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer \
  ARCHS=arm64 ./Scripts/check.sh
```

Retained log:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/fresh-clone-current-tip-811f65b-20260811/.evidence/check.log`

Result: `PASS`, exit 0. The clone passed the 676-test SwiftPM floor (21
integration, 178 app, 393 service, 84 core), arm64 Debug Xcode build,
production-content fixture guard, and Q2 compatibility workflow smoke.
The retained check-log SHA-256 is
`cfee3aa845c58df3ef1c89eba139c2f6fb4efbd70bef23214e4b07a6a8f9bd7a`.
