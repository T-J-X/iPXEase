# Fresh-clone beta-5 arm64 gate

Date (UTC): 2026-08-11

## Reproducibility run

A no-hardlink local clone of the committed checkpoint `e9bead5ef5f8e24e67fde94087120d349a77dbf1` was created at:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/fresh-clone-beta5-20260811/`

The clone ran:

```sh
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer \
  ARCHS=arm64 ./Scripts/check.sh
```

Result: `All manifest, SwiftPM, and Xcode checks passed (validated
architectures: arm64).` The retained log is:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/fresh-clone-beta5-20260811.log`

The run passed the 672-test SwiftPM floor (21 integration, 178 app, 389
service, 84 core), arm64 Debug Xcode build, production-content fixture guard,
and Q2 workflow smoke. XcodeGen and package resolution regenerated the clone's
project from the committed sources.

## Boundary

This proves local checkout reproducibility at the recorded commit. It does not
prove remote synchronization, client qualification, physical hardware,
Secure Boot, installed replacement, or release/publication status. No remote
fetch, push, merge, tag, install, or service lifecycle mutation was performed.

## Exact-tip R0 qualification-boundary rerun

After commit `9b0a933` (`feat: bind client publication to exact qualification
evidence`), a fresh no-hardlink local clone was created at:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/fresh-clone-final-exact-9b0a933-20260811/`

The clone ran the same beta-5 arm64 `Scripts/check.sh` command from inside the
clone. The retained check log is:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/fresh-clone-final-exact-9b0a933-20260811/.evidence/check.log`

Its SHA-256 is
`e251d128b2f665571df454ad5347adead3deebe4ccbffef8e3dae0cee691c859` and the
result was `check-exit-code:0`. The run passed the 676-test floor, arm64 Debug
Xcode build, production-content fixture guard, and Q2 workflow smoke.

The source change adds an exact, all-required-gates admission predicate and an
explicit publisher injection boundary. The default runtime remains fail-closed
without helper-authorized records and qualification context; this source proof
does not claim any real Q0/Q1/Q2 outcome or unlock an unqualified family.
