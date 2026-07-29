# PXE Studio Integration Report

> **Historical evidence (2026-07-26):** this report describes an earlier tree and
> is not a current completion record. Use
> [`MASTER_PLAN_PXE_STUDIO_2026-07-29.md`](MASTER_PLAN_PXE_STUDIO_2026-07-29.md)
> for current phase state.

## 1) Integration branch
- `codex/integration-20260726`

## 2) Starting integration SHA
- `119a0768999f398c17de30d1caa728509a947809`

## 3) Source SHAs
- Audit: `4f9f0fc7eed270119872632a44f634099b8b4a80`
- Backend: `350acdb6a8cb169a4555a2664d95033eda90bc45`
- UI: `d70e7850bb28164abeadb43b759cdc6ba8d53625`

## 4) Existing merge commit SHAs
- `6829a1f` (backend merge)
- `119a076` (UI merge to integration)

## 5) Files changed during integration
- `Sources/PXEStudioApp/StudioAppModel.swift`
- `Sources/PXEStudioApp/StudioService.swift`
- `Sources/PXEStudioApp/StudioImageLibraryView.swift`
- `Sources/PXEStudioApp/StudioModels.swift`
- `Sources/PXEStudioApp/StudioNativeSettingsView.swift`
- `Sources/PXEStudioApp/StudioRootView.swift`

## 6) Generated-project reconciliation result
- No manual project-file edits were made in this pass.
- `PXEStudio.xcodeproj` is intentionally left unmodified because no deliberate regeneration diff was present in current tree state.

## 7) Management-owner integration
- Introduced owner-claim flow through app UI (`StudioSettingsView`) and app runtime model.
- Added `StudioService` command for `.claimManagementOwner` and mapping of owner-related service errors to user-facing remediation messages.
- Security proof handling uses `AuthorizationExternalForm` only for the claim operation and is not persisted by the app.

## 8) Safe-removal integration
- Added two-phase removal path: preflight (`preflightImageRemoval`) then explicit execution (`executeImageRemoval`) keyed by confirmation token.
- Updated UI removal UX to show blockers and resolved deletion scope before execution.
- Old one-shot delete is no longer the active production path.

## 9) LibrarySource and bookmark integration
- Added app models for library sources, discovered images, and scan/preflight/confirmation payloads.
- Added source CRUD and scan orchestration via `StudioService`:
  - `listLibrarySources`
  - `upsertLibrarySource`
  - `removeLibrarySource`
  - `commitLibrarySourceScan`
- Added directory-only source picker and repair/replacement actions; bookmarks are stored as opaque bytes with stale/bookmark metadata surfaced.

## 10) Discovered-image readiness boundary
- Discovered images are represented as a separate list (`discoveredLibraryImages`, `StudioDiscoveredLibraryImage`) with “Unverified” semantics and are not merged into managed image readiness flow.
- Managed/published readiness remains driven by `snapshot.images` and unchanged ready/action-required/unsupported mapping for managed catalog entries.

## 11) Existing descriptor-import preservation
- Existing descriptor-based managed ISO import path remains in place (read-only descriptor/handle flow).
- No replacement of that authority model with raw path-only import in this integration correction set.

## 12) Database migrations included
- No migration files were authored in these six app-layer integration files.
- Migration obligations and schema changes are part of the existing backend branch content already integrated via `350acdb6a8cb169a4555a2664d95033eda90bc45`.

## 13) Validation command and result
- Primary gate: `./Scripts/check.sh`
- Result recorded for this integration state: passed (SwiftPM/tests + Xcode check + universal app build).

## 14) Exact test count
- `82` tests executed with zero failures (backend suite baseline count carried in branch history and validated in the prior green check).

## 15) Universal arm64/x86_64 build result
- `./Scripts/check.sh` passed the universal (arm64/x86_64) app build in this tree’s validation sequence.

## 16) Offline/fixture validation actually performed
- Not performed in this finalization pass.

## 17) Validation not performed
- No additional offline/fixture revalidation was performed during this finalization commit step.
- No runtime physical validation (network hardware boot cycles, BIOS/firmware workflows) was run.

## 18) Remaining unsupported functionality
- No new UI feature work was introduced in this finalization commit; remaining unsupported areas are tracked in existing audit/runtime notes.
- Recursive library scanning remains intentionally unavailable (non-recursive policy retained).

## 19) Remaining runtime and physical validation gaps
- Management-owner first-run/edge-case UX for denied dialogs in deployment environments.
- Physical boot/publishing behavior across heterogeneous host firmware and service timing.
- Fixture-to-production parity: fixture adapters remain inert; production behavior for bookmark repair and discovered-image handling still needs operational validation.

## 20) Promotion to master recommendation
- Recommended only after physical/runtime verification of owner-claim, removal execution, and source scan workflows in a non-production staging machine.

## 21) Exact next safe action
- Open one PR for this integration commit to review owner-claim and source-management flow, then run the staged offline service-integration gate on target hardware prior to master promotion.

## 22) Historical audit comparison
- **Audited defect (historical):** management ownership and privileged mutation preconditions were not fully enforced in app flow.
- **Remediation now integrated:** owner-claim command + service error guidance + preflight removal + source/scan surfaces + bookmark-first source authority.
- **Remaining gap:** runtime verification of these mitigations remains required before declaring production-grade operational safety.

## 23) Runtime evidence status
- This report reflects code-level integration and previously recorded green `./Scripts/check.sh` execution.
- No new defects were introduced during focused review; no corrective patch was required in this finalization stage.
