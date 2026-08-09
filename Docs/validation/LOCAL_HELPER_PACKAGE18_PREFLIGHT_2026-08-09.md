# Local helper package 18 preflight — 2026-08-09

The private arm64 local-helper builder completed from the synchronized source
tip `bc271d7e60daad563f17fd212aa014fe96e6ccad` using the pinned Xcode 27 beta
toolchain and `BUILD_NUMBER=18`.

- Builder log: `.build/validation/local-helper-package18-20260809.log`
- Package: `.build/local-helper-package18-20260809/PXEStudio-local-helper-0.1.0-18-20260809T223836Z.pkg`
- App preflight: `.build/local-helper-package18-20260809/PXE Studio.app`
- App identifier/CDHash: `dev.pxestudio.app` / `78e1b9fbed84cacc9c348d0195f145dfe629f613`
- Helper identifier/CDHash: `dev.pxestudio.daemon` / `e484a5e6259a48c3d42c22e559072a579eac8b9c`
- Pair manifest: `.build/local-helper-package18-20260809/peer-pair.plist`
- App, daemon, and HTTP server: arm64 Mach-O
- Signature mode: exact per-build ad-hoc pair, Team ID not set
- Result: archive and production-content checks passed; exact identifiers,
  CDHashes, strict signatures, helper `--help`, and package creation passed.

The package was not installed and no launch daemon was replaced or restarted.
This is an administrator-approved private preflight, not Developer ID or
notarized distribution, SMAppService approval, replacement/rollback/uninstall
acceptance, or physical PXE evidence. Package 16 remains the installed local
lane until an explicit administrator-approved replacement.
