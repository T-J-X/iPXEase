# S19N beta-5 ad-hoc helper framework loading

Date (UTC): 2026-08-11

## Scope

This record closes the canonical beta-5 build/linkage regression found after
the peer-fix candidate was committed. It covers only the local Xcode check
lane; it does not close the installed lifecycle, client, UI, performance, or
24-hour soak gates.

## Failure and cause

The first exact-commit canonical run reached `verify_helper_linkage` and both
embedded helpers terminated with exit `134`. Dyld reported that the bundled
`PXECore.framework` signature was invalid for the helper process because the
process and framework had different Team IDs. The Xcode beta-5 check build
uses an ad-hoc identity and the Swift frameworks have no Team ID. The
generated embed phase was additionally signing the copied helpers with
`--options runtime`, which enables hardened-runtime library validation for an
ad-hoc process and makes that local framework graph fail closed.

The bounded correction is source-controlled in `project.yml`: the
`CODE_SIGN_IDENTITY=-` branch now signs the two local helpers ad hoc without
`--options runtime`. The non-ad-hoc signing branch remains runtime-enabled.
`PXEStudio.xcodeproj/project.pbxproj` was regenerated from that source of
truth, and the packaging contract test was updated to reject the old command.

## Proof

- Focused `LocalHelperPackagingTests`: 1 test passed under the beta-5 Swift
  runtime environment.
- Canonical beta-5 log:
  `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/S19N-peer-fix-commit-92a46e4-beta5-v3-20260811.log`
- Canonical result: exit `0`; Xcode `27.0`, build `27A5237l`; SwiftPM
  integration/app/service/core suites passed; universal arm64/x86_64 Xcode
  build passed; both embedded helper `--help` linkage checks passed; fixture
  guard and Q2 compatibility smoke passed.
- Fix commit: `815775e` (`Fix beta5 ad hoc helper framework loading`).

## Boundary retained

This is a local build/linkage correction only. The installed package remains
the previously retained bounded visual-evidence installation, and the
toolbar UI runner remains inconclusive and deferred. S08A/S08B, S11, S20–S35,
S37–S44, and Section 19.1 remain open unless separately evidenced.
