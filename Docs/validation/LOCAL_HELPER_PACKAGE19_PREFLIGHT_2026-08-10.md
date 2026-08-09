# Local helper package 19 preflight — 2026-08-10

The private arm64 local-helper builder completed from synchronized source tip
`8e8203e2eb0e8d309b546cee06f1504caaef166f` with the pinned Xcode 27 beta
toolchain and `BUILD_NUMBER=19`.

- Builder log: `.build/validation/local-helper-current-20260810.log`
- Package: `.build/validation/local-helper-current-20260810/PXEStudio-local-helper-0.1.0-19-20260809T234821Z.pkg`
- App preflight: `.build/validation/local-helper-current-20260810/PXE Studio.app`
- Pair manifest: `.build/validation/local-helper-current-20260810/peer-pair.plist`
- App identifier/CDHash: `dev.pxestudio.app` /
  `64c9ae9c506eeee30e899023162e4b6dd4f8a236`
- Helper identifier/CDHash: `dev.pxestudio.daemon` /
  `e2c222b090f5067631fa27da59edf33912c8ca1f`
- HTTP identifier/CDHash: `dev.pxestudio.http` /
  `ec7faa261c2b40f85f2d1b2fe76ef04d316e48c1`
- App, daemon, and HTTP server: arm64 Mach-O
- Signature mode: exact per-build ad-hoc pair, Team ID not set
- Result: archive and production-content checks passed; the app’s deep strict
  signature verification passed, stable identifiers and CDHashes matched the
  pair manifest, the daemon `--help` preflight passed, and an unsigned package
  was created. `/usr/sbin/pkgutil --check-signature` correctly reports no
  package signature.

The package was not installed and no launch daemon was replaced or restarted.
This is an administrator-approved private preflight, not Developer ID or
notarized distribution, SMAppService approval, replacement/rollback/uninstall
acceptance, or physical PXE evidence. Package 16 remains the installed local
lane until an explicit administrator-approved replacement.
