# PXE Studio recovery-baseline validation

**Validation date:** 2026-07-29

**Validated head before this evidence-only record:** `4df77c26e9a87433428aee58a8f14f7a20805ab8`

**Branch:** `codex/master-plan-2026-07-29`

**Scope:** local deterministic recovery validation only

This record supports the status in
[`../MASTER_PLAN_PXE_STUDIO_2026-07-29.md`](../MASTER_PLAN_PXE_STUDIO_2026-07-29.md).
It does not claim a VM boot, physical PXE boot, installer entrypoint, Secure Boot,
Windows boot, signed helper install, Developer ID archive, notarization, universal
build, or soak result.

## Recovery lineage

| Commit | Result |
|---|---|
| `8e6a18c` | Reverted the mixed `3d5ef30` Anti Gravity change |
| `ca41d70` | Reverted the incomplete `6356cc7` operation-journal migration |
| `c56944e` | Reverted the incomplete `127942f` catalog migration |
| `e16e562` | Regenerated the Xcode project to include Phase 1 identity source/tests |
| `4df77c2` | Published the truthful canonical plan and continuation prompt |

The committed tree at `c56944e` matched `05d5b1c` exactly. No suspect commit was
rewritten or deleted; the recovery is reversible and reviewable in normal Git
history.

## Environment

| Item | Observed value |
|---|---|
| Host | MacBook Pro, Apple M4 Pro, 14 CPU cores, 24 GB memory |
| macOS | 27.0, build `26A5388g` |
| Selected Xcode | 27.0 beta 3, build `27A5218g` |
| XcodeGen | 2.46.0 |
| Swift package target | arm64 macOS |

The selected Xcode is one beta behind the host OS and has an `xcrun` architecture
mismatch. Direct tool binaries were used with explicit SDK and dynamic-library
paths. Aligning Xcode with the host remains the first next-task prerequisite.

## Swift test gate

Command:

```sh
SDKROOT=/Applications/Xcode-27-beta-3.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk \
DYLD_FRAMEWORK_PATH="$PWD/.build/out/Products/Debug:/Applications/Xcode-27-beta-3.app/Contents/Developer/Platforms/MacOSX.platform/Developer/Library/Frameworks" \
DYLD_LIBRARY_PATH="/Applications/Xcode-27-beta-3.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib:/Applications/Xcode-27-beta-3.app/Contents/Developer/usr/lib" \
/Applications/Xcode-27-beta-3.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --parallel
```

Result: exit 0.

| Test target | Passed |
|---|---:|
| `PXECoreTests` | 33 |
| `PXEServiceKitTests` | 118 |
| `PXEStudioAppTests` | 12 |
| `PXEStudioIntegrationTests` | 2 |
| **Total** | **165** |

One preceding launcher attempt omitted
`Platforms/MacOSX.platform/Developer/usr/lib` from `DYLD_LIBRARY_PATH`. Compilation
succeeded, but the testing helper could not load `libXCTestSwiftSupport.dylib` and
exited before executing tests. Adding the platform test-library path produced the
passing result above. This was a toolchain/runtime setup failure, not a test
assertion or product-code failure, and no test was weakened or skipped.

## Xcode application build

Command:

```sh
SDKROOT=/Applications/Xcode-27-beta-3.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk \
DYLD_FRAMEWORK_PATH=/Applications/Xcode-27-beta-3.app/Contents/Developer/Platforms/MacOSX.platform/Developer/Library/Frameworks \
DYLD_LIBRARY_PATH=/Applications/Xcode-27-beta-3.app/Contents/Developer/usr/lib \
/Applications/Xcode-27-beta-3.app/Contents/Developer/usr/bin/xcodebuild \
  -project PXEStudio.xcodeproj \
  -scheme "PXE Studio" \
  -configuration Debug \
  -derivedDataPath .build/xcode-rebaseline-arm64 \
  build ARCHS=arm64 ONLY_ACTIVE_ARCH=YES \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
```

Result: exit 0, `** BUILD SUCCEEDED **`.

This was an unsigned arm64 Debug build. It is not universal or distribution
evidence.

## Generated-project determinism

`xcodegen generate --spec project.yml` was run again after the project repair.

| Check | SHA-256 |
|---|---|
| `project.pbxproj` before generation | `d34d8734dc2eaa71f45555c8256501912de446c2a0266d0568a0c141b604674a` |
| `project.pbxproj` after generation | `d34d8734dc2eaa71f45555c8256501912de446c2a0266d0568a0c141b604674a` |

Result: identical; no generated-project diff.

## Production composition

Command:

```sh
Scripts/verify-production-app-content.sh \
  "$PWD/.build/xcode-rebaseline-arm64/Build/Products/Debug/PXE Studio.app"
```

Result: exit 0, production app fixture guard passed.

The Swift tests also prove that obsolete `PXE_STUDIO_DEMO_MODE` and
`PXE_STUDIO_SERVICE_MODE` values cannot select fixture composition.

## Documentation and repository checks

- `git diff --check`: passed before each documentation commit.
- Local Markdown targets in the canonical plan, prompt, README, development
  guide, ledger, and historical banners: passed.
- XcodeGen repeat generation: clean.
- Production executable fixture scan: passed.
- No emulator or ISO was installed, downloaded, modified, or added to Git in this
  recovery task.
- The six existing ISO files were inventoried and hashed read-only; their digests
  and current eligibility are recorded in the canonical plan.

## Open evidence gates

- Q0 VM IPv4: not started.
- Q1 physical IPv4: procedure exists but was not executed.
- Q2 OS/firmware compatibility: not started.
- Windows E2E and Nobara: unsupported/unqualified.
- Secure Boot chain: unverified.
- Developer ID, notarization, universal archive, clean-machine lifecycle, and
  soak: unverified.
