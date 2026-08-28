# Change Phases — PXEase in-app architecture, 2026-08-16

One `.md` per commit phase, newest last. Each phase doc records what shipped,
the engineering facts that must not be rediscovered, verification evidence,
and the human gates / follow-ups that remain.

| Phase | Doc | Summary |
|---|---|---|
| A-NEXT | `2026-08-16_A_NEXT_GemmaEvidenceClassifier.md` | On-device Gemma evidence classifier wrapper + conversion lane (prompt/decoder/validator/tokenizer/CoreML engine/hash-bound locator). |
| B | `2026-08-16_B_AdmissionWiring.md` | Mounted-evidence classification at admission; pendingVerification→attached in-place upgrade; fast Add-to-Library UI. |
| C | `2026-08-16_C_UserLevelDataPlane.md` | dnsmasq/HTTP as the current user (no `_pxestudio` drop); renderer `runsWithoutPrivileges`. |
| D1 | `2026-08-16_D1_MiniTFTPCore.md` | Sealed read-only payload manifest + RRQ-only TFTP core. |
| D2 | `2026-08-16_D2_RunnerTFTPInstall.md` | `installMiniTFTPPayload`/`clearMiniTFTPPayload` on the runner surface; in-process Start/Stop rewired to the hosted runtime. |
| Gemma spec | `2026-08-16_GemmaSpecExtension.md` | Full ISO-intelligence contract (lineage, boot frameworks, kernel/initrd candidates, transport/icon/metadata, failure interpretation) behind the deterministic policy layer. |
| G | `2026-08-16_G_GemmaModelLanded.md` | Conversion lane unblocked (coremltools override chain); the 129 MiB payload landed (mlmodelc + vocab + vectors + manifest). |
| H | `2026-08-16_H_GemmaSeamAndTokenizer.md` | Admission enrichment seam (verdict merge engine + bounded cache), tokenizer conformance fix (the model is BPE, not unigram), trust-boundary audit. |
| I | `2026-08-16_I_InspectorCrashFixAndAssessmentUI.md` | ISO-tab NSGenericException constraint-loop crash fixed (deferred inspector presentation + dismissal latch); universal-build float16 fix; on-device assessment persisted and surfaced in the image inspector. |
| J | `2026-08-16_J_GemmaDraftWiring.md` | Gemma suggestions now flow into boot-profile drafts (firmware modes, kernel args, family, architecture, edition) via a deterministic-first fallback chain; schema-13 referenced-card gate documented; duplicate-ForEach editor identity bug fixed. |
| K | `2026-08-16_K_FailureDiagnosisWiring.md` | Classification explanation/evidence persist and render in the inspector; structured boot-failure diagnosis wired end to end (engine entry → session DTO → Devices & Sessions presentation); daemon producer documented as the follow-up. |
| L1 | `2026-08-16_L1_HeartbeatWarmupGrace.md` | Silent heartbeat warmup grace for the launch-race banner (15 s, gated on "never evidenced"); first success ends the grace; escalation unchanged. |
| L2 | `2026-08-16_L2_Schema13ReferencedCardClaims.md` | Referenced-card admissions persist only reference + display name; the catalog validator self-heals orphaned schema-13 claims (source-removal cascade) instead of throwing catalogCorrupt; live catalog repaired. |
| L3 | `2026-08-16_L3_FailureInsightProducer.md` | Daemon session lifecycle produces the structured failure insight (transfer abort, session end without completion) and persists it via schema v20 `client_session.failure_insight`. |
| L4 | `2026-08-16_L4_DataRootOwnership.md` | The daemon adopts the data root it creates to the operator account (root-ensure + migration lanes) — fixes the EACCES save-lane foot-gun. |

## Session conventions (operator-driven)

- Session 4 recap (P1–P4 + build lane + install gate, evidence table):
  `2026-08-16_SESSION_4_Summary.md`.
- Handoff for a fresh chat: `HANDOVER_FOR_NEW_CHAT_2026-08-16_SESSION_3.md`
  (state, engineering facts, four problems with confirmed root causes).
- Paste-ready starter prompt: `STARTER_PROMPT_FOR_NEW_CHAT.md` (P1
  heartbeat grace, P2 schema-13 referenced-card claims, P3 failure-insight
  producer, P4 data-root ownership).

- The operator (TJX) is the sole committer/pusher identity; the agent is
  authorized to commit and push under it. ONE intelligent commit per unit.
- Every installed-package change goes through the RB7-HG-HELPER-ADMIN gate:
  the operator runs `sudo installer -pkg ... -target /` in their own Terminal.
  Never run sudo.
- Tests: `DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer swift test --filter '<Suite>'`
  (Swift Testing, `.serialized`). Builds: `./Scripts/build-local-helper-installer.sh`
  (the generated `PXEStudio.xcodeproj` churns — never hand-edit it).
- NEVER start the PXE server or QEMU during implementation passes; the
  operator performs live checks after each install gate.
- Evidence: append records under `PXE-Evidence/2026-08-16/` when installed
  state changes. The Gemma payload and conversion artifacts are never
  committed (`Resources/App/ThirdParty/gemma-classifier/` is git-ignored).
