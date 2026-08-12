# Xcode skills supply-chain and applicability record — 2026-08-11

## Installation provenance

- Repository: `https://github.com/mariusfanu/xcode-skills`
- Repository role: unofficial packaging mirror of Apple-authored skills
  exported from Xcode 27 beta 5; it is not an Apple distribution channel.
- Resolved upstream `main`: `e9206b8c7765acc32d1929b3f21e4518bce15b65`
- Plugin version: `1.3.0`
- Install method: Codex-supported marketplace commands:
  `codex plugin marketplace add mariusfanu/xcode-skills`, then
  `codex plugin add xcode-skills@xcode-skills`
- Verification: `codex plugin list` reports
  `xcode-skills@xcode-skills installed, enabled 1.3.0`.
- Installed root: `/Users/terry/.codex/plugins/cache/xcode-skills/xcode-skills/1.3.0`

## Pre-install backup and payload audit

The pre-install Codex skill inventory was backed up at
`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/xcode-skills-audit-20260811/codex-skills-before`.
The beta-5 native export and repository payload snapshot are retained in that
same evidence directory, with inventories and upstream revision files.

Installed inventory: `adopt-c-bounds-safety`, `app-intents-specialist`,
`app-intents-whats-new-27`, `audit-xcode-security-settings`,
`building-document-based-swiftui-applications`, `device-interaction`,
`modernize-tests`, `swiftui-specialist`, `swiftui-whats-new-27`, and
`uikit-app-modernization`.

Manifest audit found `.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`,
and marketplace manifests only. No hook directory or install hook exists. The
only payload script is the declared executable
`audit-xcode-security-settings/scripts/filter_build_settings.py`; it passed
Python compilation. Repository/native skill comparison matched after removing
the packaging-only `name:` front-matter placement difference for 9 skills.
`adopt-c-bounds-safety` also has a packaging-only front-matter ordering/content
layout difference; it is not applicable to this Swift-only project and was not
used. No existing user skill was overwritten or replaced.

## Applicability ledger

| Slice/gate | Installed skill and revision | Applicability/use | Influence/result/evidence |
|---|---|---|---|
| TestInventoryRecord, ReleaseTooling inventory and harness coverage | `modernize-tests` · plugin `1.3.0` · upstream `e9206b8` | Applicable. Existing UI XCTest remains XCTest because XCUIAutomation cannot be migrated; existing Swift Testing ReleaseTooling remains unchanged. | Inventory recorded 681 non-UI + 14 UI + 19 ReleaseTooling. Xcode beta-5 authoritative run executed 19, passed 19, failed 0, skipped 0. No gratuitous migration churn. `TEST_INVENTORY_CURRENT_2026-08-11.md`; retained ReleaseTooling XCResult. |
| 14 ProductionLaunch UI methods on My Mac | `device-interaction` · plugin `1.3.0` · upstream `e9206b8` | Applicable and active for the serial UI campaign. Apply explicit destination, pre/post observation discipline, retained screenshots/hierarchy where available, and classify runner hangs as INCONCLUSIVE. | Campaign begins after one build-for-testing; unique per-method XCResult/logs are required. Native Xcode XCTest is the authoritative runner because no callable Xcode DeviceInteraction MCP tool is exposed in this turn. |
| SwiftUI/macOS 27 toolbar and minimum-window behavior | `swiftui-specialist` · plugin `1.3.0` · upstream `e9206b8`; `swiftui-whats-new-27` · same revision | Applicable to the existing toolbar/minimum-window slice and later visual refinement only. Review state/data flow, stable view identity, localization/layout, and SDK 27 toolbar overflow/visibility behavior before any source change. | Read the installed main skills and relevant structure/modifier/localization/toolbar references. The current UI source is being tested before visual refinement; no API churn or new visual change is authorized in this baseline slice. |
| Bounded Xcode security-settings gate | `audit-xcode-security-settings` · plugin `1.3.0` · upstream `e9206b8` | Applicable as a read-only collection/filter subset; no build-setting or entitlement mutation is authorized in Stage 4. | The helper exit `0` proves collection/filtering only, not a complete security PASS. Retained settings include `ENABLE_HARDENED_RUNTIME=YES`, `ENABLE_ENHANCED_SECURITY=NO`, `ENABLE_POINTER_AUTHENTICATION=NO`, and `ENABLE_SECURITY_COMPILER_WARNINGS=NO`; target-by-target applicability/default-off classification, decision/plan record, owner review, and the full workflow remain open. |
| App Intents, UIKit modernization, document-based SwiftUI, C bounds safety | `app-intents-specialist`, `app-intents-whats-new-27`, `uikit-app-modernization`, `building-document-based-swiftui-applications`, `adopt-c-bounds-safety` · plugin `1.3.0` · upstream `e9206b8` | Not applicable to the current PXEase source/test slice; no source trigger and no invented work. | Installed and inventoried for completeness; explicitly deferred. |

The plugin was not hot-loaded into the already-running Codex turn. The selected
SKILL.md files were read completely from the installed root before applying
their instructions; normal discovery is verified for the next turn by the
enabled plugin listing.

## 2026-08-12 bounded beta-5 security-settings rerun

The read-only `audit-xcode-security-settings` slice was rerun at source tip
`04b6981` with `/Applications/Xcode-beta.app`. Xcode beta 5 emits
`-showBuildSettings -json` as a list of target objects, while the installed
skill helper consumes the single-object `buildSettings` shape exposed by its
Xcode MCP example. The retained JSON was normalized with `jq` into that
documented helper shape; the installed helper then exited `0`.

Retained evidence:
`/Users/terry/Documents/PXE-Evidence/2026-08-12/xcode-security-audit-04b6981-20260812/manifest.txt`,
`build-settings.json`, `build-settings-normalized.json`,
`security-settings-filtered.txt`, `project-list.json`, and the four source
entitlement JSON exports. The result is `PASS (subset: settings collection/filter)`
only. It is not a complete security-settings acceptance result. The retained
`ENABLE_ENHANCED_SECURITY=NO`, `ENABLE_POINTER_AUTHENTICATION=NO`, and
`ENABLE_SECURITY_COMPILER_WARNINGS=NO` values are open decisions requiring
target-by-target applicability/default-off classification, a decision/plan
record, and owner review. No setting, entitlement, signing, or hardened-runtime
mutation was made. The full installed-skill workflow is scheduled for the
security/refinement boundary, after the current Stage 4 SourceLease work.
