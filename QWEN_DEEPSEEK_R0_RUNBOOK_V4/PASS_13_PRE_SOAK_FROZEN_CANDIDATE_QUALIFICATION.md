# Pass 13 — Pre-Soak Frozen Candidate Qualification

**Model:** DeepSeek V4 Pro  
**Reasoning:** Max  
**Approval:** Default  
**Purpose:** establish the exact candidate eligible to enter S39; **do not close S40–S44**

```text
PXEase R0 — PASS 13: PRE-SOAK FROZEN CANDIDATE QUALIFICATION

Follow the V4 starter prompt and 09_FINAL_FREEZE_FLOW.md.

Prerequisite:
all applicable pre-S39 functional, physical, lifecycle, UI, runtime,
performance and conditional rows are accepted/closed exactly as the frozen
scope permits, and Pass 12 is clean at the exact intended source tip.

This pass creates ONE release-candidate identity for the soak.
It is a qualification/freeze pass, not the final S40-S44 audit.

Before building/installing:
- verify clean intended source state;
- verify no unresolved critical/high security finding;
- verify selected R0 distribution lane;
- verify dependency locks and generated project;
- verify exact authoritative Apple toolchain;
- verify Qwen CLI/execution identity;
- verify evidence storage capacity and redaction policy;
- verify current network topology/interface/address/ports;
- verify the current conditional/OUT rows are already closed correctly.

Build/package/install the selected candidate using the current release process.

Prove enough pre-soak confidence to freeze it:
- current-tip source regression still clean;
- package/install succeeds;
- installed app/helper pair and receipt are coherent;
- launch/idle truth is correct;
- no unexpected listener before Start;
- bounded lifecycle smoke;
- release/content/SBOM/license/source-offer checks appropriate to lane;
- generated config/profile identities are known;
- candidate can execute the canonical S39 observer/scenarios;
- prior accepted functional evidence is identity-compatible or is rerun when
  authority requires exact installed-candidate proof before soak.

Before freezing, run a non-closing final-audit readiness rehearsal:
- docs/claims false-claim scan;
- release identity consistency;
- a clean local/fresh-worktree build rehearsal where safe;
- cleanup/uninstall-plan review;
- remote-state read-only review without claiming synchronization.
Label these PRECHECK/SUBSET only. They reduce the chance of wasting a 24-hour
soak but do not close S40-S44.

Create immutable:
  <evidence-root>/candidate-freeze.json

candidate-freeze.json must contain at minimum:
- freeze_id and UTC;
- source repository/branch/full commit;
- normalized clean-working-tree proof;
- generated-project/config identity;
- both dependency-lock identities;
- package filename + SHA-256;
- installed app path + CDHash/designated requirement where applicable;
- installed helper path + CDHash/designated requirement where applicable;
- receipt identity/version;
- schema/data version;
- exact Xcode/Swift/SDK/host OS build;
- qwen executable/version/provider/model/effort/approval/sandbox/settings
  fingerprints/extensions/MCP/hooks/skills;
- network topology/interface/address/ports;
- S39 scenario-set/observer identity;
- media/source hashes or stable immutable lease identities;
- evidence root;
- rollback candidate identity;
- exact fields whose change invalidates S39.

Also bind the same fields into evidence-manifest.json.

STRICT:
- Do NOT mark S40, S41, S42, S43 or S44 PASS here.
- Do NOT start S39 automatically.
- Do NOT fetch/push/merge/tag merely to make the candidate look final.
- Do NOT modify source after candidate-freeze.json is accepted.
- If any frozen field changes, invalidate this freeze and issue a new freeze_id.

Exit only as:
A. FROZEN_CANDIDATE_READY_FOR_HG_S39_BEGIN
or
B. BLOCKED/HUMAN_GATE with exact blocker.

Report the path and SHA-256 of candidate-freeze.json.
```
