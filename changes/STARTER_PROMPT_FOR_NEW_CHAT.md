# STARTER PROMPT FOR NEW CHAT — PXEase session 2026-08-16 (part 4): solve P1–P4

Read these local files in full and treat them as the instructions for this session:

1. /Users/terry/Documents/PXE/changes/HANDOVER_FOR_NEW_CHAT_2026-08-16_SESSION_3.md
2. /Users/terry/Documents/PXE/changes/README.md
3. /Users/terry/Documents/PXE/changes/2026-08-16_J_GemmaDraftWiring.md
4. /Users/terry/Documents/PXE/changes/2026-08-16_K_FailureDiagnosisWiring.md
5. /Users/terry/Documents/PXE/changes/2026-08-16_I_InspectorCrashFixAndAssessmentUI.md
6. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V7_4/07_EVIDENCE_MANIFEST_CONTRACT.md
7. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V7_4/07_EVIDENCE_HASHING.md
8. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V7_4/08_QWEN_EXECUTION_BASELINE_CONTRACT.md
9. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V7_4/08_QWEN_R0_EXECUTION_CONTEXT_PROFILE.md

Then execute the four problems exactly as specified in the handover (P1
heartbeat warmup grace, P2 schema-13 referenced-card claims with admission
gating + self-healing validator + live catalog repair, P3 failure-insight
producer, P4 data-root ownership), in order, each as ONE committed unit with
regression tests, then a build lane
(`./Scripts/build-local-helper-installer.sh`) and an install gate (the
operator runs `sudo installer -pkg dist/local-helper/...Z.pkg -target /`;
the agent may open the Terminal window with the command, the operator types
the password — never run sudo, never ask for it).

Before mutable work:
- compare the committed HEAD and the installed app CDHash (expected
  `c75236ec…` for T204023Z) to the accepted baseline recorded in the
  handover; record both before touching anything;
- verify automatic Qwen context/update mutation remains disabled for the
  canonical pass;
- verify delegation/subagents/Agent Team/Arena and
  background/daemon/channel automation are not participating in the
  canonical pass; record the declared foreground runtime and any active LSP
  substrate; never kill the parked harness chains (q0-capture wrappers,
  PXEStudioDaemon --runner-only, log stream watcher);
- check model/effort/approval/sandbox against THIS pass, not the handover's;
- confirm no PXE server or QEMU is running (the operator performs live
  checks after each install gate);
- create a unique evidence root under
  `PXE-Evidence/2026-08-16/<pass>-...` and an evidence-manifest.json with
  exact qualification_identity per the manifest contract;
- use the shared deterministic hashing implementation from 07_EVIDENCE_HASHING.md;
- validate semantics and verify actual retained artifacts with
  `QWEN_DEEPSEEK_R0_RUNBOOK_V7_4/validate_evidence_manifest.py --verify-artifacts`;
  verify populated authority hashes with `--verify-authority --repo-root
  /Users/terry/Documents/PXE`.

Do not execute later problems, phases, or scope beyond P1–P4 in this
session. Do not silently weaken, skip, reorder, reinterpret or mark
complete any Human Gate, MUST gate, conditional predicate, evidence
requirement or cleanup requirement.

At meaningful checkpoints report exactly:
- COMPLETE since the previous checkpoint
- CURRENTLY RUNNING
- STILL OPEN/NEXT
- BLOCKED/HUMAN GATE
- Latest evidence path/result
