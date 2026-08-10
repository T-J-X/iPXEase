# ISO source pattern editor — 2026-08-10

This is a bounded Stage 4 library-source slice. The catalog and daemon already
persisted `includePatterns` and `excludePatterns`, but the native UI exposed
only the recursive-scan switch. Image Library, Settings, and onboarding now
share an inline File patterns editor for each watched folder.

The editor accepts one filename pattern per line or comma-separated, removes
duplicates while preserving order, requires at least one include pattern, and
rejects paths, character classes, overlong values, and lists above the bounded
contract. Saving uses the existing owner-gated, revision-bound source upsert;
the user must press Scan now to apply the new patterns. The daemon remains the
authoritative validator, so malformed or stale requests still fail closed.
Missing files remain retained as audit observations and stay hidden from the
working list after a successful scan; no scan or pattern change deletes user
files.

## Evidence

- Direct Xcode 27 arm64 build-for-testing passed: `.build/validation/source-patterns-build-3.log`.
- Focused `PXEStudioAppTests/SourceRefreshTests` passed 20/20:
  `.build/validation/source-patterns-tests.xcresult`.
- Canonical `ARCHS=arm64 ./Scripts/check.sh` passed 20 + 173 + 374 + 79
  products (646 tests), the arm64 Debug build, production fixture guard, and
  Q2 workflow smoke: `.build/validation/check-arm64-source-patterns-20260810.log`.

This does not claim ISO boot readiness, firmware support, driver injection, or
client qualification. Those remain separate image and Q0/Q1/Q2 gates.
