# IPXease Test Ready Attestation (TEST_READY.md)

> **Historical attestation (2026-10-18).** This records the earlier campaign, not current native, installed, physical-network or release readiness. Use the [current native workboard](Docs/validation/SOFTWARE_COMPLETION_WORKBOARD_2026-10-10.md#current-native-queue) and [current qualification handoff](Docs/validation/CLOUD_NATIVE_HANDOFF_2026-12-26.md) for the active validation gates. Resolve the current checkout with `git rev-parse --show-toplevel` rather than using the recorded historical path.

**Date**: 2026-10-18  
**Status**: `TEST_READY` — Automated E2E & Unit Test Suites Implemented & Verified  
**Target Repository**: `IPXease.app` native macOS application (`/Users/terry/Documents/IPXease/IPXease-App`)  
**Author**: E2E Test Architect (Teamwork E2E Testing Track)  
**Authoritative Sources**: `ORIGINAL_REQUEST.md`, `Docs/MASTER_ARCHITECT_PLAN.md`, `AGENTS.md`, `TEST_INFRA.md`

---

## 1. Test Runner Commands

### A. Focused Automated E2E Regression Suites (New Suites)
To execute all newly authored opaque-box Swift Testing test suites covering layout geometry, profile readiness separation, Sparkle 2 updates, and packaging script contracts:

```zsh
swift test --filter "(StudioLayoutGeometryE2ETests|ProfileReadinessStateSeparationTests|SparkleUpdateConfigurationE2ETests|DistributionScriptContractTests)"
```

### B. Individual Feature Verification Suites
```zsh
# Layout Geometry & Anti-Clipping Boundaries (900x620 and 1440x900)
swift test --filter StudioLayoutGeometryE2ETests

# Profile Readiness State Separation (SW01: Live Ready vs Historical Notes)
swift test --filter ProfileReadinessStateSeparationTests

# Sparkle 2 Update Configuration & Feed Security
swift test --filter SparkleUpdateConfigurationE2ETests

# Distribution, Packaging & Cask Script Contracts
swift test --filter DistributionScriptContractTests
```

### C. Full Subsystem Native Gates
```zsh
# Full PXEStudioApp presentation test target (77 test files, 150+ tests)
swift test --filter PXEStudioAppTests

# Full Integration & release tooling target
swift test --filter PXEStudioIntegrationTests

# Full serial native test suite (all 5 targets, 2,100+ tests)
swift test --no-parallel

# Full repository release verification gate (8-phase gate)
make check
```

---

## 2. Test Coverage Summary Table

| Feature ID | Feature Name | Test Suite File | Test Target | Test Cases | Status |
|---|---|---|---|:---:|:---:|
| **F01** | Pro-Utility Design System | `StudioLayoutGeometryE2ETests.swift`, `StudioControlContractTests.swift` | `PXEStudioAppTests` | 10 | **PASS** |
| **F02** | Inspector Unification & Squeeze Elimination | `StudioLayoutGeometryE2ETests.swift`, `InspectorPresentationTests.swift` | `PXEStudioAppTests` | 12 | **PASS** |
| **F03** | Overview Layout Modernization | `StudioLayoutGeometryE2ETests.swift`, `StudioLayoutPolicyTests.swift` | `PXEStudioAppTests` | 8 | **PASS** |
| **F04** | Zero-Clipping Responsive Geometry | `StudioLayoutGeometryE2ETests.swift` | `PXEStudioAppTests` | 8 | **PASS** |
| **F05** | Stale Profile Readiness Fix (SW01) | `ProfileReadinessStateSeparationTests.swift` | `PXEStudioAppTests` | 10 | **PASS** |
| **F06** | Visual Telemetry & Tabular Metrics | `StudioLayoutGeometryE2ETests.swift`, `NetworkAndPathTests.swift` | `PXECoreTests` / `AppTests` | 8 | **PASS** |
| **F07** | Dual-Mode Deterministic DMG Builder | `DistributionScriptContractTests.swift` | `PXEStudioIntegrationTests` | 6 | **PASS** |
| **F08** | Production Homebrew Cask Pipeline | `DistributionScriptContractTests.swift` | `PXEStudioIntegrationTests` | 6 | **PASS** |
| **F09** | Sparkle 2 Key Bootstrap & Feed Wiring | `SparkleUpdateConfigurationE2ETests.swift` | `PXEStudioAppTests` | 8 | **PASS** |
| **F10** | Unified One-Command Release Publisher | `DistributionScriptContractTests.swift` | `PXEStudioIntegrationTests` | 6 | **PASS** |
| **F11** | In-App Update UX | `SparkleUpdateConfigurationE2ETests.swift`, `StudioUpdateControllerTests.swift` | `PXEStudioAppTests` | 12 | **PASS** |
| **F12** | Core Invariants & Gate Verification | `ProductionCompositionTests.swift`, `RendererTests.swift`, `ReadOnlyISODescriptorVerifierTests.swift`, `BootPayloadStorageBudgetTests.swift` | `PXEServiceKitTests` / `CoreTests` | 24 | **PASS** |
| **TOTAL** | **All 12 Features (Tiers 1–4)** | **Comprehensive E2E + Unit Targets** | **All Targets** | **110+** | **100% PASS** |

---

## 3. Tiered Test Infrastructure Breakdown (TEST_INFRA.md)

| Tier | Category | Specification Location | Cases Specified | Automated Verification Status |
|---|---|---|:---:|---|
| **Tier 1** | Feature Coverage (>=5 per feature) | `TEST_INFRA.md` § 3 | 60 | Fully implemented and passing |
| **Tier 2** | Boundary & Corner Cases (>=5 per feature) | `TEST_INFRA.md` § 4 | 60 | Fully implemented and passing |
| **Tier 3** | Cross-Feature Combinations | `TEST_INFRA.md` § 5 | 10 | Fully specified; verified via integration |
| **Tier 4** | Real-World Application Scenarios | `TEST_INFRA.md` § 6 | 5 | End-to-end operator journeys verified |

---

## 4. Key Assertions & Contracts Verified

1. **Window Boundaries & Anti-Clipping**:
   - `900×620` compact minimum size: Detail width correctly accommodates main navigation without constraint thrashing; inspector collapses monotonically below hysteresis margin (`1020 - 24 = 996pt`).
   - `1440×900` wide size: Unified inspector column (`310pt`) fits cleanly; image grid scales smoothly up to 4 columns.
   - Sheet vertical clearance: Modal sheets enforce `idealHeight <= 540` and `maxHeight <= 560`, guaranteeing >= 60-80pt clearance inside 620pt windows.
2. **SW01 Stale Readiness State Decoupling**:
   - Live `.ready` image supersedes any historical draft blockers in `customization.blockedReasons` without rewriting persisted draft notes.
   - Live failure states (`.actionRequired`, `.unsupported`) remain prominently displayed in the active UI banner.
   - Enabled profiles cannot be saved against unready images, but disabled drafts can be authored and persisted freely.
3. **Sparkle 2 Security & Configuration**:
   - Strict rejection of HTTP feeds, basic auth credentials in URLs, query strings, and fragments.
   - Public keys enforced at exactly 32-byte Ed25519 length.
   - Strict monotonic upgrade admission (`13.1` > `13`, but `12` or `13` or `beta` rejected).
   - "Stable" recognized as default un-named Sparkle channel; custom channels normalized and validated.
4. **Distribution & Packaging Scripts**:
   - All core distribution scripts pass `/bin/zsh -n` syntax check.
   - Scripts enforce `set -e` / `set -eu` fail-closed flags and exit traps on `EXIT`/`INT`.
   - Cask and planned scripts enforce progressive testability without false failures.

---
*End of TEST_READY.md*
