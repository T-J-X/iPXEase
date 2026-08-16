# Change Phase J — Gemma suggestions flow into boot-profile drafts

- Commits: `4670790` (warning hygiene), `d91e4f1` (duplicate-ForEach fix),
  `2b5377b` (draft wiring)
- Date: 2026-08-16
- Program: PXEase in-app architecture (design 13c/13d)
- Preceded by: phase I (crash fix + assessment surfacing)

## Why

The operator's live test surfaced the real UX gap: the on-device assessment
named imported images (family, architecture, boot modes, kernel arguments),
but the boot-profile editor started from an empty draft and never consulted
it. "Gemma does nothing" from the user's seat — the suggestions died on the
inspector. Additionally, saving a draft for a referenced-only card failed
with `invalid firmware, arguments, or default state` because the draft's
`allowedFirmware` came only from the deterministic `supportedFirmware`, which
was empty for the fresh referenced cards.

## The schema-13 gate (discovered, not changed)

`CatalogStore.validatePersistedState` forbids boot claims (firmware rows,
kernel arguments, boot profiles, integrity fields) on referenced-only
canonical images **without an attached source-observation identity**
(`pendingVerification`/`attached`). That is deliberate: an unverified
referenced ISO may not carry publication claims. The unlock is the card's
"Review locations & Prepare…" flow, which verifies the exact source in place
and attaches the identity. Profile drafts for unprepared referenced cards
fail persistence validation by design; the UI copy says so ("This image is
not Ready. Keep the profile disabled or choose a Ready image.").

## What shipped

1. **`GemmaAssessmentSummary` (PXECore) gained the values the draft needs**:
   - `suggestedFirmwareModes: [FirmwareMode]?` — the verdict's boot modes,
     present only when the merge filled `observedFirmware`.
   - `suggestedKernelArguments: [String]?` — present only when the merge
     filled `kernelArguments`.
   - `suggestedEdition: String?` — the verdict's edition when non-empty
     (the classification has no edition field, so it rides the summary
     directly; it does not pollute `filledFields`).
   All three are optional + synthesized-Codable, so legacy rows decode nil —
   no migration (verified by a decode-tolerance test).

2. **`GemmaVerdictEnrichment.apply` populates them** from the validated
   verdict, gated on the same `filled` tracking that powers the honest
   AI-suggested labels.

3. **`StudioProfileEditorPolicy` (app) gained the fallback chain**, used by
   BOTH draft factories (`newProfile()` and `draft(for:sortOrder:)`):
   - `suggestedFirmware(for:)` — deterministic `supportedFirmware` wins;
     otherwise the assessment's modes.
   - `suggestedKernelArguments(for:)` — deterministic list wins; otherwise
     the assessment's args filtered through `IPXEScriptRenderer.isSafeKernelArgument`.
   - `customizationDraft(for:)` — family falls back to the suggestion only
     when the deterministic family is `.custom`/`.unknown`; architecture
     falls back when unresolved or literally `.unknown`; edition falls back
     when the record has none. `firmwareIntent` uses the same chain.

4. **Inspector** ("On-device assessment" block) now shows Suggested
   firmware, Suggested kernel arguments, and Suggested edition when present.

5. **Tests**: enrichment suite asserts the new summary fields on the fill
   path, nil on abstention, and legacy-decode tolerance (16/16). App suite
   covers suggestion fallback and deterministic-authority ordering (12/12).
   Fixed the profile-editor duplicate-ForEach identity bug found in the
   live log (`d91e4f1`) — SwiftUI Form flattens adjacent `ForEach` over the
   same `id: \.self` collection into one cell collection, producing
   undefined checkbox state; the toggle + branch-arguments rows now share
   one ForEach per firmware mode.

## Verification

- Gemma verdict enrichment seam: 16/16.
- Persistent boot profile controls: 12/12.
- App target compiles via the test build; full installer lane `T2130Z`.

## Human gate / follow-ups

1. Install the next build (`sudo installer -pkg dist/local-helper/PXEStudio-local-helper-0.1.0-1-2026...Z.pkg -target /`).
2. Live check: import folder → select a card → "Review locations & Prepare…"
   (attaches the identity, extracts metadata) → create a profile — the draft
   now arrives pre-filled from the assessment (family, architecture,
   firmware, kernel args, edition) → save → enable once the card is Ready.
3. The helper-heartbeat banner during app relaunch is a startup race in the
   health monitor (the daemon log shows the reconnect succeeding); consider
   a grace period in the monitor as a follow-up.
4. The network configuration was part of the wiped data root — reconfigure
   interface/address/ports before the first live Start (the status line
   shows "Not configured" until then).
