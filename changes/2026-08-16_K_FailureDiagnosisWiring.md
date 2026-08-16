# Change Phase K — Classification explanation surfaces; structured boot-failure diagnosis wired end to end

- Commit: `48094c9`
- Date: 2026-08-16
- Program: PXEase in-app architecture (design 13c/13d)
- Preceded by: phase J (Gemma suggestions into boot-profile drafts)

## What shipped

Closes the two remaining gaps from the Gemma capability audit:

1. **Plain-English classification explanation now persists and renders.**
   `GemmaAssessmentSummary` (PXECore) carries `explanation` + `evidence`
   from the validated verdict (optional, decode-tolerant — legacy rows stay
   nil). The merge engine populates them; the Image Library inspector's
   "On-device assessment" block now shows Explanation and Evidence rows
   under the same AI-suggested badge.

2. **Structured boot-failure diagnosis is now a runnable pipeline.**
   - **Engine entry**: `GemmaEvidenceClassifying.interpretSessionFailure(
     stageReached:errorDescriptions:kernelOutputExcerpt:initrdOutputExcerpt:
     profileDisplayName:)` with a default no-op (nil) for conformers, and a
     real implementation on `CoreMLGemmaEvidenceClassifier` (payload-absent
     → nil; bounded prompt → generate → `GemmaFailureInterpreter.decode`).
   - **Transport**: `ClientSession` (PXECore) carries
     `failureInsight: GemmaFailureVerdict?` (decode-tolerant); the app's
     `StudioClientSession` adapts it through the snapshot.
   - **Presentation**: `StudioSessionInsightPresentation` maps
     `GemmaBootStage` to human titles and ranked remediations to
     action-description + confidence lines; the Devices & Sessions session
     inspector renders a "Gemma diagnosis" block (boot stage, failure
     class, likely cause, suggestion, remediation list, explanation) with
     the same AI-suggested styling as the image assessment.

## Deliberately left as follow-up (documented, not hidden)

The **producer** is not yet attached: nothing in the daemon's session
lifecycle calls `interpretSessionFailure` and stores the result on
`ClientSession.failureInsight`. The data path (engine → DTO → snapshot →
UI) is complete and tested; the call-site decision belongs in the daemon's
session/event flow (which events carry the stage reached, kernel/initrd
excerpts, and profile name) and should be its own unit with a live-failure
repro. Until then the diagnosis block renders whenever a session carries an
insight.

## Verification

- Gemma evidence classifier: 22/22 (incl. failure pipeline, absent-payload,
  engine-failure propagation).
- Gemma verdict enrichment seam: 18/18 (incl. explanation/evidence and the
  client-session insight round-trip).
- Persistent boot profile controls: 12/12; Gemma session insight
  presentation: 2/2 (new suite).
- Installer lane `T2205Z`.

## Human gate / follow-ups

1. Install the next build (`sudo installer -pkg ...T2205Z.pkg -target /`).
2. Live check: imported cards now show an Explanation + Evidence row in the
   inspector; a failed session with an attached insight renders the
   diagnosis block in Devices & Sessions.
3. Follow-up unit: daemon session lifecycle attaches `failureInsight` on
   failure events (stage reached, error descriptions, kernel/initrd
   excerpts, profile display name).
