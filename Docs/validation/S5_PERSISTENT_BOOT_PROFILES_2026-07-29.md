# S5 persistent boot profiles — 2026-07-29

## Result

S5 is `GATE_PASSED_LOCAL`.

Boot profiles are now daemon-authoritative durable records rather than an
in-memory presentation layer. The app can create, edit, duplicate, delete,
enable, make default, and reorder profiles through revision-bound typed XPC
mutations. The active boot generation is authored from the ordered enabled
profile set, including firmware scope, typed kernel arguments, timeout, and
default selection.

## Persistence and mutation evidence

S5 covers:

- catalog schema 4 with profile order, timeout, and revision columns plus a
  deterministic migration and contiguous-order/default repair;
- backward-compatible profile decoding and transactional migration rollback,
  reopen, and recovery tests;
- optimistic-concurrency checks for update, delete, and reorder, with stale
  mutations leaving all records unchanged;
- one ordered profile list and at most one enabled default, with affected
  revisions and timestamps advanced by normalization;
- enabled-profile validation against a Ready image and a compatible nonempty
  firmware subset, while disabled drafts may retain an unavailable image until
  the operator repairs them;
- typed XPC deletion and ordering requests carrying expected revisions, with
  app/daemon round-trip coverage.

## Profile-authored publication evidence

- The daemon republishes from its authoritative ordered profile snapshot after
  configured-service profile mutations.
- The generated menu honors profile order, the enabled default, timeout,
  firmware scope, and typed kernel arguments.
- Each profile has a stable `/boot/profile/<UUID>.ipxe` route and shared image
  assets are copied once per generation.
- Invalid enabled-profile policy preserves the previous active generation.
- A disabled stale profile does not block publication of valid enabled entries.
- The publication manifest records profile identifiers while remaining able to
  decode generations written before the field existed.

## Native app evidence

The Boot Profiles screen now uses native create/edit/duplicate/delete,
enable/default, drag-order, firmware, timeout, and typed-argument controls. The
empty state truthfully explains that validated media is required, keeps profile
creation disabled when no Ready image exists, and previews the generated client
menu without inventing an entry.

[Boot Profiles empty state in the exact arm64 production build](evidence/S5_BOOT_PROFILES_EMPTY_2026-07-29.jpg)

The adjacent Image Library and Boot Profiles screens were inspected in the
running build at 1208×768. Their sidebar, toolbar, primary content, client
preview, empty state, and inspector remain aligned without overlap, cropping, or
unreachable controls. A privileged helper was intentionally not installed for
this visual check; populated editor behavior is covered by app, XPC,
persistence, and publication tests.

## Commands and exact results

### Swift package

The complete package suite passed serially with the Xcode 27 beta 3 Swift
toolchain and matching SDK/framework/library paths:

| Test target | Passed |
|---|---:|
| `PXEStudioIntegrationTests` | 2 |
| `PXEStudioAppTests` | 19 |
| `PXEServiceKitTests` | 166 |
| `PXECoreTests` | 34 |
| **Total** | **221** |

Focused regressions also passed for legacy profile decoding, schema-4 migration
rollback/recovery, CRUD/conflicts/default/order, enabled-profile validation,
profile-authored menus/scripts, disabled stale profiles, XPC encoding, and app
mutation calls.

### Generated application

The unsigned arm64 Debug application completed with `** BUILD SUCCEEDED **`:

```text
/Applications/Xcode-27-beta-3.app/Contents/Developer/usr/bin/xcodebuild
  -project PXEStudio.xcodeproj
  -scheme "PXE Studio"
  -configuration Debug
  -derivedDataPath .build/xcode-s5-arm64
  build ARCHS=arm64 ONLY_ACTIVE_ARCH=YES
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
```

`Scripts/verify-production-app-content.sh` passed on the resulting application.

## Reliability and practical security closure

The full-suite gate exposed a macOS 27 beta child-process wait hazard: a process
could already report `isRunning == false` and still hang in a redundant
`waitUntilExit()`. Command execution, dnsmasq supervision, and generic child
supervision now consume the termination status directly after the established
termination/pipe-drain path. Focused child-process regressions and the complete
suite pass with that correction.

The S5 review stayed bounded to durable mutation authorization, revision
conflicts, publication policy, route/asset generation, and typed argument
serialization under the intended home-LAN appliance model. Negative tests prove
that stale or invalid enabled profiles do not alter the active generation. No
new executable-plugin boundary, credential path, or remotely writable script
surface was introduced.

## Gate decision

The S5 software gate is closed locally: durable revision-bound profile CRUD and
ordering, exactly one default, firmware and typed arguments, authoritative
profile-authored atomic publication, app/daemon round trips, migration and
negative cases, complete package tests, a production-composition arm64 build,
and a native visual inspection all pass. S6 may build on this evidence.
