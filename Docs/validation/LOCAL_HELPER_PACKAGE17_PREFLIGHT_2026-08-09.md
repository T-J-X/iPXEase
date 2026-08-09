# Local helper package 17 preflight — 2026-08-09

The private arm64 local-helper builder completed from source tip `8eb7738`
using the pinned Xcode 27 binary and `BUILD_NUMBER=17`.

- Builder log: `.build/validation/local-helper-current-20260809-package17.log`
- Package: `dist/local-helper/PXEStudio-local-helper-0.1.0-17-20260809T213542Z.pkg`
- App preflight: `dist/local-helper/PXE Studio.app`
- App identifier/CDHash: `dev.pxestudio.app` /
  `ad881a545b2db7f727757ebce95f9bb767b5e560`
- Helper identifier/CDHash: `dev.pxestudio.daemon` /
  `f83ea928f1a7b6faffede950d38f5d0e8c520e60`
- Pair manifest: `dist/local-helper/peer-pair.plist`
- App, daemon, and HTTP server: arm64 Mach-O
- Signature mode: exact per-build ad-hoc pair, Team ID not set
- Result: `BUILD_EXIT=0`, archive and production-content checks passed, exact
  identifiers/CDHashes and helper `--help` checks passed.

The package was not installed in this preflight. It remains an administrator-
approved private lane, not Developer ID/notarized distribution, SMAppService
approval, replacement/rollback/uninstall acceptance, or physical PXE evidence.
