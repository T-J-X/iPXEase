# Current TestInventoryRecord — 2026-08-29

This is the current Swift/Xcode source-test inventory. It supersedes the live
counts in the August 11-13 records; those files remain immutable history. This
record is source/test/toolchain evidence, not package, install, client, physical,
Secure Boot, UI-campaign, soak, or release evidence.

## Exact qualified checkpoint

| Dimension | Value |
| --- | --- |
| Source | `b3c886eff2b7d4792e9f7a7824dd0249e50316f5` |
| Toolchain | Xcode 27 beta 6 `27A5252f`; Apple Swift 6.4; macOS 27 SDK |
| Language mode | Swift tools 6.4; Swift 6; complete strict concurrency |
| Isolation | Detached no-hardlink clone with independent DerivedData and hash-verified Gemma payload copy |
| Evidence root | `/Users/terry/Documents/PXE-Evidence/2026-08-29/build96-swift64-b3c886e-20260829T142902Z/` |
| Public summary SHA-256 | `06ca126231c917c81066d7ec7230f107907be096d40e0a88b22c5ade5286fcd9` |

## Dynamic inventory and result

| Inventory | Count | Result |
| --- | ---: | --- |
| Integration declarations | 30 | Selected and passed |
| App declarations | 226 | Selected and passed |
| Service declarations | 607 | Selected and passed |
| Core declarations | 102 | Selected and passed |
| Non-UI declarations | **965** | **965 passed; 0 failed; 0 skipped** |
| Expected macOS-beta issue | 1 | Known Mini-TFTP loopback issue; no unexpected failure |
| Structured result total | **966** | `Passed`; 965 passed plus 1 expected issue |
| ProductionLaunch UI methods | **15** | Inventory only; separate serial installed-UI lane |
| ReleaseTooling tests | **29** | Included within the 30 integration declarations |

The retained `public-summary.json` reports `result=Passed`,
`totalTestCount=966`, `passedTests=965`, `failedTests=0`, `skippedTests=0`, and
`expectedFailures=1`. Build and test logs contain zero source compiler warnings.
The removed `ImportUITests.swift` was an obsolete, non-inventoried test with
hard-coded old DerivedData and user-media paths; its deletion preserves the
15-method production UI matrix and removes 31 Swift 6 actor-isolation warnings.

Supporting gates:

- composite manifest/SwiftPM/universal-Xcode/content/workflow gate:
  `/Users/terry/Documents/PXE-Evidence/2026-08-29/build96-check-ad4e769-20260829T142018Z/`;
- Rust format, Clippy `-D warnings`, and 8/8 WinPE bootstrap tests:
  `/Users/terry/Documents/PXE-Evidence/2026-08-29/build96-rust-20260829T142731Z/`;
- warning-free UI target build:
  `/Users/terry/Documents/PXE-Evidence/2026-08-29/build96-ui-warning-clean-20260829T142803Z/`.

The final frozen candidate must regenerate this inventory and rerun every
applicable gate. Counts are evidence-bound observations, not permanent floors
that permit an unexplained test deletion or zero-test filter.
