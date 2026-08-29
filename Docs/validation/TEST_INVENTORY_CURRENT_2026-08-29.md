# Current TestInventoryRecord — 2026-08-29

This is the current Swift/Xcode source-test inventory. It supersedes the live
counts in the August 11-13 records; those files remain immutable history. This
record is source/test/toolchain evidence, not package, install, client, physical,
Secure Boot, UI-campaign, soak, or release evidence.

## Exact qualified checkpoint

| Dimension | Value |
| --- | --- |
| Source | `ea59617430ae392c22ecef9e7f3f249de5b08a5c` |
| Toolchain | Xcode 27 beta 6 `27A5252f`; Apple Swift 6.4; macOS 27 SDK |
| Language mode | Swift tools 6.4; Swift 6; complete strict concurrency |
| Isolation | Detached no-hardlink clone with independent DerivedData and hash-verified Gemma payload copy |
| Evidence root | `/Users/terry/Documents/PXE-Evidence/2026-08-29/build97-swift64-ea59617-20260829T150037Z/` |
| Public summary SHA-256 | `68f88725ea8693c9e53cb2b5af69d40ee65fb3b24ae18add0860aba210c7b44d` |

## Dynamic inventory and result

| Inventory | Count | Result |
| --- | ---: | --- |
| Integration declarations | 30 | Selected and passed |
| App declarations | 228 | Selected and passed |
| Service declarations | 608 | Selected and passed |
| Core declarations | 102 | Selected and passed |
| Non-UI declarations | **968** | **968 passed; 0 failed; 0 skipped** |
| Expected macOS-beta issue | 1 | Known Mini-TFTP loopback issue; no unexpected failure |
| Structured result total | **969** | `Passed`; 968 passed plus 1 expected issue |
| ProductionLaunch UI methods | **15** | Inventory only; separate serial installed-UI lane |
| ReleaseTooling tests | **29** | Included within the 30 integration declarations |

The retained `public-summary.json` reports `result=Passed`,
`totalTestCount=969`, `passedTests=968`, `failedTests=0`, `skippedTests=0`, and
`expectedFailures=1`. Build and test logs contain zero source compiler warnings.
Build 97 adds focused runner-surface enrichment and current-layout data-root
migration tests while preserving the 15-method production UI matrix.

Supporting gates:

- Build 96 composite/Rust/UI cleanup evidence remains the direct predecessor:
  `/Users/terry/Documents/PXE-Evidence/2026-08-29/build96-final-check-1df9021-20260829T143452Z/`,
  `/Users/terry/Documents/PXE-Evidence/2026-08-29/build96-rust-20260829T142731Z/`,
  and
  `/Users/terry/Documents/PXE-Evidence/2026-08-29/build96-ui-warning-clean-20260829T142803Z/`;
- the exact Build 97 universal package and installed startup smoke are recorded
  separately in
  `BUILD97_POST_Q2_STARTUP_HARDENING_2026-08-29.md`.

The final frozen candidate must regenerate this inventory and rerun every
applicable gate. Counts are evidence-bound observations, not permanent floors
that permit an unexplained test deletion or zero-test filter.
