# PXEase R0 live Pass 11 handover — installed Build 116 UI/accessibility

Date: 2026-09-04

Predecessor: Pass 10 / S35 `PASS`

Pass 11 entry: `OPEN` — campaign started; not yet qualified.

Resume from the [2026-09-07 new-chat handover](PXEASE_R0_PASS_11_RESUME_HANDOVER_2026-09-07.md)
for the retained campaign, verified harness repairs, incomplete results and exact
next actions. The accepted Pass 10 candidate below has not changed.

## Accepted predecessor

Read these records before acting:

1. [`PASS10_FINAL_IDENTITY.env`](validation/PASS10_FINAL_IDENTITY.env)
2. [`PASS10_S35_FINAL_2026-09-04.md`](validation/PASS10_S35_FINAL_2026-09-04.md)
3. [`PASS10_RESULT_2026-09-02.md`](validation/PASS10_RESULT_2026-09-02.md)
4. [`PXEASE_R0_LIVE_PASS_10_BUILD_98_LIFECYCLE_AND_PROTECTED_SMB_HANDOVER_2026-08-30.md`](PXEASE_R0_LIVE_PASS_10_BUILD_98_LIFECYCLE_AND_PROTECTED_SMB_HANDOVER_2026-08-30.md)
5. [`PASS09_RESULT_2026-08-30.md`](validation/PASS09_RESULT_2026-08-30.md)
6. [`PASS09_CONTROL_LEDGER_2026-08-30.md`](validation/PASS09_CONTROL_LEDGER_2026-08-30.md)
7. [`PASS09_LIMITATIONS_2026-08-30.md`](validation/PASS09_LIMITATIONS_2026-08-30.md)
8. [`CODEX_LUNA_R0_RUNBOOK_V14/FIRST_PROMPTS/PASS_11_FIRST_PROMPT.md`](../CODEX_LUNA_R0_RUNBOOK_V14/FIRST_PROMPTS/PASS_11_FIRST_PROMPT.md)
9. [`CODEX_LUNA_R0_RUNBOOK_V10/PASS_11_UI_LIQUID_GLASS_ACCESSIBILITY.md`](../CODEX_LUNA_R0_RUNBOOK_V10/PASS_11_UI_LIQUID_GLASS_ACCESSIBILITY.md)

The accepted candidate is source commit
`3e9a4137aced4932595794f8ffd3b5a230b1c82a`, tree
`d6d8b8516738e54491c5171ceb2cb714f0f64b2a`, package SHA-256
`95ae0bed6c8e2fb274388c43568a1aa15b2923715c46d4fb53b5cc818b4cf1a8`,
installed receipt version 116, app arm64 CDHash
`98c38f30f95652e3cc6f9ffa486e25ff3a2e48f3`, and helper arm64 CDHash
`7d52d9190c01e86927da106f29ee29e50a7d3a40`.

## Entry procedure

1. Work on saved-checkout `master`; inventory and preserve concurrent work.
2. Create a fresh Pass 11 evidence root.
3. Independently verify the installed receipt, package hash, app/helper CDHashes,
   pair manifest and installed bytes before taking UI evidence.
4. Begin Offline. The GUI is currently quit while the persistent root runner is
   intentionally loaded; launch through the normal installed-app path.
5. Confirm the completed Pass 09 design in the installed candidate. Do not
   redesign it merely to repeat source work.

## Pass 11 scope

Exercise all nine routes and the final Pass 09 control ledger, including native
toolbar/window behavior, Settings/onboarding, Image Library, Network adaptive
layout, inspector/detail behavior, keyboard/focus, menus, selection/state
restoration, truthful empty/error/loading/Online/Offline states, light/dark,
high contrast, reduced motion/transparency, supported text scaling and bounded
window sizes. Run VoiceOver and accessibility inspection where the platform
permits and retain exact tooling limitations instead of inferring success.

If Online UI evidence is needed, run a fresh preflight before Start, use the
normal authenticated Start path, and Stop to clean Offline state afterward.
The Pass 10 server-start timings are evidence, not a Pass 12 performance target.

## Defect and exit boundary

For an installed-only defect, retain the failing evidence and fix the smallest
root cause. If packaged or installed bytes change, allocate a new candidate and
return through every affected Pass 10 lifecycle/protected-SMB row before
continuing Pass 11. Do not splice Build 116 screenshots into a repaired build.

Close only CP11 with exact installed screenshots, accessibility/tooling results,
control-ledger reconciliation, cleanup and a hashed evidence manifest. Pass 12
runtime/performance work starts only after that disposition.
