# S13 security/reliability hardening — 2026-07-30

## Result

S13 has moved from placeholder status to concrete hardening evidence and now tracks
startup recovery integrity plus ledger validation failures as first-class negative
tests.

The SMB orphan-recovery path in `TemporarySMBShareManager` now has explicit tests
for:

- successful replay/remediation of valid ledgered SMB shares after restart;
- hard rejection of malformed ledger names;
- hard rejection of share paths outside the managed library root.

Local build remains reliable in this environment, but the dynamic test runner still
hits a host-level runtime loader path issue when running `swift test` through the
Xcode 27 beta toolchain directly (missing runtime XCTest/Sparkle helper loading
paths in this container). That prevents us from running the full Swift Testing
suite for final counts at this moment.

## Contract coverage added

- `PXEServiceKit` now exercises `cleanUpOrphans()` recovery behavior with
  durable, expected commands against a seeded listing snapshot.
- Negative recovery controls assert that malformed on-disk SMB ownership metadata
  never mutates live state and fails fast.
- The S13 controls now include explicit startup cleanup tests to support the
  required "SMB ledger recovery" gate noted in `Security.md`.

## Exact tests (local command)

- `swift build`

```text
Built successfully using:
/Applications/Xcode-27-beta-3.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift build
```

## Negative cases

- `TemporarySMBShareManager.cleanUpOrphans()` with non-hex name entries;
- `TemporarySMBShareManager.cleanUpOrphans()` with out-of-scope paths.

## Current S13 blockers

- No new external blockers were introduced in this lane.
- Full `swift test` execution requires a host that can load the Xcode 27 beta
  dynamic test support libraries without the arm64e/libxcrun split loader issue.
