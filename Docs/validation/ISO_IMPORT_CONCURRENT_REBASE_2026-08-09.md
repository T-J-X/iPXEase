# ISO import concurrent-catalog rebase — 2026-08-09

This is a local Stage 4 correctness result, not client-boot qualification.

The import path now performs one bounded rebase when a long copy/inspection
operation reaches the catalog after another mutation has advanced its
optimistic revision. The retry reloads the authoritative catalog, preserves
the competing image, rechecks publication capacity, updates the durable
operation expectation, and appends the imported image at the next revision.
Repeated conflicts and concurrent duplicate content remain fail-closed.

Focused command:

```sh
DEVELOPER_DIR=/Applications/Xcode-27-beta-3.app/Contents/Developer \
  /Applications/Xcode-27-beta-3.app/Contents/Developer/usr/bin/xcodebuild \
  test -project PXEStudio.xcodeproj -scheme 'PXE Studio' \
  -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath .build/xcode-import-rebase \
  -only-testing:'PXEServiceKitTests/OperationJournalTests' \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=YES
```

Result: `** TEST SUCCEEDED **`; the durable-operation suite executed 16/16,
including `an import rebases once when another catalog mutation wins the
revision`. Retained output: `.build/validation/import-rebase-suite.log`.

The canonical arm64 gate also passed at source checkpoint `8b80a1b`: 19 + 167
+ 369 + 77 = 632 SwiftPM tests, the Debug arm64 build, production fixture
guard, and Q2 structural smoke. This does not claim Q0/Q1/Q2, physical PXE,
unattended installation, or signed distribution.
