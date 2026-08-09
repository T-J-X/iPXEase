# Final synchronized arm64 canonical gate — 2026-08-09

This is the source/build gate for synchronized tip
`33d8c85ecd416fdb02236e5b3c94c5acc9497c09`. It is local build evidence, not
PXE client qualification.

Command:

```sh
DEVELOPER_DIR=/Applications/Xcode-27-beta-3.app/Contents/Developer \
  ARCHS=arm64 ./Scripts/check.sh \
  2>&1 | tee .build/validation/check-final-33d8c85-20260809.log
```

Result: exit 0. The serial SwiftPM products passed 20 + 167 + 369 + 77 =
633 tests. The same run completed the generated Xcode arm64 Debug build,
production-artifact fixture guard, and Q2 workflow structural smoke. The Q2
result validates only the required workflow files and paths; it does not prove
Windows Setup, Secure Boot, a client menu, unattended installation, or a
physical boot.

Focused invariants in the same synchronized source also passed:

- `ProfileMutationTests/clientMenuEligibilityProjection`: backend-Ready
  Windows and Ubuntu profiles are excluded from the next client menu and an
  eligible sibling becomes the deterministic default.
- `XPCPeerIdentityTests`: 3/3 exact-pair, fail-closed, and protected-loader
  tests passed on arm64.
