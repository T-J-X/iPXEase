# S3 operations, events, sessions, and telemetry validation — 2026-07-29

## Result

S3 is `GATE_PASSED_LOCAL`.

The daemon now owns one durable, monotonic service-event journal and builds
client sessions from typed dnsmasq and HTTP observations. Session updates are
persisted before publication. The app derives Activity, Sessions, rates,
diagnostics, menu-bar state, and availability explanations from the same replay
stream and service snapshot instead of inventing local values.

## Durable replay and session evidence

S3 covers:

- a versioned SQLite service-event journal with monotonic sequence numbers,
  restart replay, bounded retention, cursor validation, retention gaps, and
  journal-reset discontinuities;
- durable client-session hydration and ordered lifecycle events from observed
  DHCP discovery/offers/acknowledgements, verified TFTP completions, and exact
  HTTP start/terminal records;
- persistence before `sessionChanged`, `sessionEvent`, transfer, and
  `snapshotChanged` publication;
- exact transferred bytes and elapsed monotonic time for HTTP rates, with TFTP
  byte counts accepted only from a pinned, direct-child, regular, single-link
  file under the managed bootstrap root;
- explicit unavailable or stale values when monitoring, persistence, parsing,
  or replay evidence is missing;
- bounded live sessions, durable ended-session retention, event journal rows,
  data-plane ingress, child output, and Studio projections.

## Practical security closure

The S3 diff review reported five Low/P3 issues under the intended home-LAN
appliance model. They were closed with narrow local changes:

- sensitive snapshot, session, and event reads require the stable management
  owner;
- the live accumulator rotates its oldest record and durable storage prunes the
  oldest ended sessions instead of becoming permanently unavailable;
- dnsmasq chunk/line loss becomes an explicit typed gap;
- HTTP shutdown flushes a final child drop counter as one gap record;
- Studio rebuilds only affected per-session indexes from the retained 4,096
  events.

The sealed scan bundle is
`ee97b160c1874c3006f137b71dd6e00f1a167fe7_20260729T111808Z`. Its remediation
record is `artifacts/fix_report.md`. Structural hardening was deliberately not
expanded: the review concluded `local_remediation_preferred` for these
independent low-severity bounded-state defects.

## Commands and exact results

### Swift package

The Xcode 27 beta 3 Swift toolchain was used with its matching SDK and testing
framework/library paths.

- Complete `swift test`: passed, 206 tests total.
- `git diff --check`: passed.
- Focused owner-read, 257-client live capacity, durable retention, 129-line
  dnsmasq gap, and 8,192-event Studio projection regressions: passed.

### HTTP terminal-gap reproduction

The same localhost real-executable probe used during validation completed 4,608
successful requests under deterministic stdout backpressure. After remediation
it observed 537 retained telemetry lines, exactly one gap record, and normal
server exit status 0. The vulnerable snapshot produced no gap.

### Generated Xcode project and application build

The first arm64 build correctly exposed that the generated project predated
`ServiceEventModels.swift`. `xcodegen generate --spec project.yml` regenerated
the project from its checked-in specification. The repeated unsigned arm64 Debug
build then completed with `** BUILD SUCCEEDED **`:

```text
/Applications/Xcode-27-beta-3.app/Contents/Developer/usr/bin/xcodebuild
  -project PXEStudio.xcodeproj
  -scheme "PXE Studio"
  -configuration Debug
  -derivedDataPath .build/xcode-s3-arm64
  build ARCHS=arm64 ONLY_ACTIVE_ARCH=YES
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
```

`Scripts/verify-production-app-content.sh` passed on the resulting app. The
generated project now includes the S3 event model, telemetry runtime, and test
sources.

## Gate decision

The S3 software gate is closed locally: durable replay and restart semantics,
observed session lifecycle, exact byte/rate accounting, service-specific health,
honest unavailable/stale states, one app projection stream, practical security
remediation, complete package tests, and a production-composition arm64 app build
all pass. S4 and the later boot-capability phases may build on this evidence.
