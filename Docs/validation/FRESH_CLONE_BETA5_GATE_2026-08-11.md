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

## Qualification-authority refresh and explicit runtime context

The subsequent source commits `8e884ce` and `dce7978` refresh the publisher's
durable qualification authority and require an explicit typed runtime context
before any non-static qualification dimension can be considered. The default
daemon construction supplies no such context, so it remains fail-closed. The
focused authority/context tests and the current beta-5 arm64 check passed.

An exact-tip no-hardlink clone at `dce7978` is retained at:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/fresh-clone-final-exact-dce7978-20260811/`

The first clean-state run was `INCONCLUSIVE` because one timing-sensitive
`dnsmasq supervisor drains an early-exit diagnostic tail` test did not observe
the synthetic tail. Without changing the clone or source, two reruns exited
zero. Their log hashes are `81d688f91a92da91ec9b52bd3d99d822d54672130c5db34fa6cbe46a42ed739f`
and `7af7b1814b8151b222654e51b4bc62478c8d72b6974caea29edc427755242e7b`.
The first-run observation, result hashes, and exact source tip are recorded in
the adjacent external evidence note whose SHA-256 is
`1d3c1bb202ad7a8f8fdd558334257a5a87881c1f2db1419bd3540a0174c23d61`.

This is a reproducibility/stability observation only. It does not close any
real Q0/Q1/Q2, Windows, physical, UI, performance, soak, or Section 19.1
gate.

## Exact documentation-tip clone

After the generated-project refresh commit and this ledger update, a fresh
no-hardlink clone of `c29bec6b81f58e55295e81d2f5ded38450b47ef0` ran the beta-5
arm64 check with exit `0`. The retained evidence note is:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/fresh-clone-final-exact-c29bec6-20260811.md`

Its retained check log SHA-256 is
`90d84fd98bcda615d190e37c652e5d3439ad8f4f7f8ff765e09475c6e0a357c3`.
The run reported 678 passing tests (21 integration, 178 app, 394 service, 85
core), the arm64 beta-5 Debug Xcode build, the production-content fixture
guard, and the Q2 workflow smoke.
