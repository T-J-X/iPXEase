# Current arm64 canonical gate — 2026-08-10

## Current checkpoint — `2fc95d2`

The synchronized source checkout is `2fc95d2` (`open the newest direct Xcode
product`), pushed to `origin/master`. The local launcher now considers direct
Xcode products under `.build/xcode-*/Build/Products/*/PXE Studio.app` in
addition to validation and distribution artifacts, and rejects incomplete app
bundles before choosing the newest artifact. `Scripts/open-latest-local-app.sh
--print` selected the newest valid direct Xcode product during this run.

The canonical arm64 gate completed successfully in
`.build/validation/check-arm64-launcher-2fc95d2-20260810.log` (local, ignored):
exit 0, serial SwiftPM summaries of 21 + 178 + 389 + 79 = **667 tests**, an
arm64 Debug `** BUILD SUCCEEDED **`, the production-content fixture guard, and
Q2 compatibility workflow smoke. The final line is `All manifest, SwiftPM, and
Xcode checks passed (validated architectures: arm64).`

The direct Xcode ReleaseTooling run also executed the new launcher assertion
successfully. The surrounding 19-test suite is not a clean focused pass: 12
pre-existing archive/tooling tests fail inside the app-container sandbox when
their shell fixtures attempt temporary files. An attempted method-name filter
completed with zero tests, so neither result is counted as a standalone focused
pass. The canonical SwiftPM gate above is the authoritative validation for this
change.

This remains local build/tooling evidence only. Ubuntu and Windows client
qualification, Secure Boot, unattended installation, Q0/Q1/Q2 client evidence,
physical PXE, helper replacement/rollback, notarization, and signed
distribution remain open gates.

## Current checkpoint — `38a7c07`

The synchronized source checkout used for the latest local verification is
`38a7c07ad2ea7ed19c612e5ca32567239b1f8a87` (`add read-only Windows driver
source review`). This checkpoint is clean and pushed. The explicit arm64
Release build completed with the direct Xcode 27 beta toolchain:

```sh
DEVELOPER_DIR=/Applications/Xcode-27-beta-3.app/Contents/Developer \
  xcodebuild -project PXEStudio.xcodeproj -scheme 'PXE Studio' \
  -configuration Release -destination 'platform=macOS,arch=arm64' \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=YES build
```

Retained log: `.build/validation/release-arm64-38a7c07-corrected.log`
(local, ignored). The result ended with `** BUILD SUCCEEDED **`; the app,
embedded `PXEStudioDaemon`, embedded `PXEHTTPServer`, and bundled `dnsmasq`
were verified as arm64. `Scripts/verify-production-app-content.sh` passed for
the resulting app bundle. The first unqualified Release invocation is retained
separately as a diagnostic: Xcode 27 beta attempted an x86_64 slice and failed
against arm64-only Swift compatibility libraries, so the explicit arm64 lane is
the supported Apple-silicon command.

The full `PXEServiceKitTests/BootPublicationTests` suite passed 22/22 on arm64
in `.build/validation/boot-publication-suite-38a7c07.log`, including the
qualification-filter and demoted-profile route-revocation coverage. The
single Swift Testing name filter was not counted because Xcode's test-plan
filter matched no XCTest symbol; it is not presented as a pass.

These are local build/publication-contract results only. Ubuntu, Windows,
Secure Boot, unattended installation, Q0/Q1/Q2 client evidence, physical PXE,
helper replacement/rollback, notarization, and signed distribution remain
open gates.

The final canonical arm64 gate for this pushed tip is retained at
`.build/validation/check-arm64-release-evidence-19d1d0b.log` (local, ignored).
It exited 0 with serial SwiftPM summaries of 20 + 178 + 389 + 79 = 666 tests,
an arm64 Debug `** BUILD SUCCEEDED **`, the production fixture guard, and Q2
compatibility workflow smoke. The final line is `All manifest, SwiftPM, and
Xcode checks passed (validated architectures: arm64).` This remains local
verification, not client boot or distribution evidence.

The synchronized source checkout used for the latest source-change run was
`8e91ea2` (the exact pushed Windows import-identity fix). This is local
source/build evidence, not PXE client qualification.

Command:

```sh
DEVELOPER_DIR=/Applications/Xcode-27-beta-3.app/Contents/Developer \
  ARCHS=arm64 ./Scripts/check.sh
```

Retained log: `.build/validation/check-windows-display-identity-20260810.log`
(local, ignored).

Result: exit 0. The serial SwiftPM products passed 20 + 168 + 370 + 79 =
637 tests. The same run completed the generated Xcode arm64 Debug build,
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

## Exact source-change fresh-clone confirmation — `8e91ea2`

The pushed source change `8e91ea20b9c7d26412c9d2908bf373def8c412f4` was
validated from a local `--no-hardlinks` fresh clone. The gate log itself
completed successfully with 20 + 168 + 370 + 79 = 637 serial SwiftPM tests,
the generated arm64 Debug build, production-content fixture guard, and Q2
structural workflow smoke. The retained log is
`.build/validation/fresh-check-8e91ea2-20260810.log` (local, ignored).

The shell wrapper used to launch the clone gate returned a separate zsh
variable-name error after `check.sh` had completed; the retained log's final
`All manifest, SwiftPM, and Xcode checks passed` line is the authoritative gate
result. This does not close Q0/Q1/Q2 client evidence, physical PXE,
unattended installation, Secure Boot, helper replacement/rollback, or signed
distribution.

## Historical exact pushed-tip fresh-clone confirmation — `a21a8cb`

The final synchronized tip `a21a8cb48b1c5d9b7cd4cb0318f93d5664c90c68` was
validated from a local `--no-hardlinks` fresh clone. The arm64 gate exited 0
with 20 + 168 + 369 + 79 = 636 serial SwiftPM tests, the generated arm64
Debug build, production-content fixture guard, and Q2 structural workflow
smoke. The retained log is
`.build/validation/fresh-check-a21a8cb-20260810.log` (local, ignored).

This is the final pushed-tip reproducibility/build result. It does not close
Q0/Q1/Q2 client evidence, physical PXE, unattended installation, Secure Boot,
helper replacement/rollback, or signed-distribution gates.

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
