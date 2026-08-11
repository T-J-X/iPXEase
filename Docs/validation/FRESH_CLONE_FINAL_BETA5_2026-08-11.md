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

## Final exact-tip rerun after package audit and VM readiness evidence

At commit `39bf59e4b8d3bdfac4791cc3de1cf890e4f7473b`, a fresh no-hardlink
clone was created at:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/fresh-clone-final-exact-39bf59e-20260811/`

The canonical check ran from inside that clone with Xcode 27.0 beta 5 and
`ARCHS=arm64`. Its retained log is:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/fresh-clone-final-exact-39bf59e-20260811/.evidence/check.log`

Result: `PASS`, `check-exit-code: 0`. It passed the 676-test floor (21
integration, 178 app, 393 service, 84 core), arm64 Debug Xcode build,
production-content fixture guard, and Q2 workflow smoke. The clone contained
only its intentional untracked `.evidence/` directory after checkout; no
source or user-owned files were changed.

This remains a local reproducibility proof only. Remote synchronization, live
client outcomes, physical paths, formal UI, performance, soak, installed
final-package replacement, and Section 19.1 remain open.

## Exact-tip rerun after candidate Settings evidence

At commit `9f8d880a0c9f353015b3188f81fb7124de8d693b`, a fresh no-hardlink
clone was created at:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/fresh-clone-current-tip-9f8d880-20260811/`

The canonical beta-5 arm64 check ran from inside that clone. Its retained log
is:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/fresh-clone-current-tip-9f8d880-20260811/.evidence/check.log`

The check-log SHA-256 is
`8adc16ac4487c21bf64c927e14d2db3a4ecae88409d551d7a1ee8814dd7b3f1e` and the
retained result is `check-exit-code: 0`. The clone passed the 676-test floor
(21 integration, 178 app, 393 service, 84 core), arm64 Debug Xcode build,
production-content fixture guard, and Q2 compatibility workflow smoke. Only
the intentional untracked `.evidence/` directory remained after checkout.

This is local reproducibility evidence only. Live client/Windows/physical
qualification, formal UI/accessibility, performance, soak, installed package
replacement, and Section 19.1 remain open.

## Final exact-tip rerun after recording the Settings sweep

At commit `495299afc416a78f224aae9646e11939208ddcdb`, a final fresh
no-hardlink clone was created at:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/fresh-clone-final-exact-495299a-20260811/`

The canonical beta-5 arm64 check ran from inside that clone. Its retained log
is:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/fresh-clone-final-exact-495299a-20260811/.evidence/check.log`

The check-log SHA-256 is
`7de340489c5f56cfdccb2d46d257277bdf43cb000949f3e6e5590d75e63337fe` and the
retained result is `check-exit-code: 0`. The clone passed the 676-test floor
(21 integration, 178 app, 393 service, 84 core), arm64 Debug Xcode build,
production-content fixture guard, and Q2 compatibility workflow smoke. Only
the intentional untracked `.evidence/` directory remained after checkout.

This is the final proof for commit `495299a`, not a completion claim: live
client/Windows/physical qualification, formal UI/accessibility, performance,
soak, installed package replacement, and Section 19.1 remain open.

## Exact-current-tip rerun after bounded HTTP and package records

At commit `867f6d198e88c60daf5552022700edb5b440742a`, a fresh no-hardlink
clone was created at:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/fresh-clone-final-exact-867f6d1-20260811/`

The canonical beta-5 arm64 check ran from inside that clone. Its retained log
is:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/fresh-clone-final-exact-867f6d1-20260811/evidence/check.log`

The check-log SHA-256 is
`14bc835d61e28f7761b2b340028bed3dc7263cc8603fc28c7831bb7e4ead03bb` and the
retained result is `check-exit-code: 0`. The clone passed 678 tests (21
integration, 178 app, 394 service, 85 core), arm64 Debug Xcode build,
production-content fixture guard, and Q2 compatibility workflow smoke. Only
the intentional untracked `evidence/` directory was created by the wrapper.

This is exact-tip local reproducibility evidence only. Live client/Windows/
physical qualification, formal UI/accessibility, performance, soak, installed
package replacement, and Section 19.1 remain open.
