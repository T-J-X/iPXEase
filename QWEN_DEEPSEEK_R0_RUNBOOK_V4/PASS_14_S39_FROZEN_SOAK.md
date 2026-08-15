# Pass 14 — S39 Frozen 24-Hour Soak

**Model:** DeepSeek V4 Flash  
**Reasoning:** High  
**Approval:** Default  
**Human Gate:** required before the interval begins

```text
PXEase R0 — PASS 14: S39 FROZEN 24-HOUR SOAK

Follow the V4 starter prompt and 09_FINAL_FREEZE_FLOW.md.

Use only the exact candidate-freeze.json accepted by Pass 13.

PHASE A — PRE-SOAK REVALIDATION

Re-read every frozen identity and prove it still matches:
- source/working tree;
- package;
- installed app/helper/receipt;
- config/schema/locks;
- Apple toolchain/host;
- Qwen execution identity where relevant to the observer;
- topology/interface/address/ports;
- scenario set/media;
- evidence root.

If any authority-defined frozen field changed:
STOP. Mark the candidate freeze INVALIDATED. Do not begin S39.

Create:
  <evidence-root>/soak-control.json

Record:
- freeze_id;
- exact start eligibility checks;
- planned start/end UTC;
- canonical scenario schedule;
- canonical observer command/path/hash/version;
- observer output locations;
- expected heartbeat cadence;
- resource budgets/alert thresholds;
- abort conditions;
- cleanup/containment command/path;
- how a later Qwen session resumes/adjudicates this exact run.

HUMAN GATE — HG-S39-BEGIN

Before starting the 24-hour interval, present:
- exact frozen candidate/freeze_id;
- exact observer/scenarios;
- exact host/topology;
- what remains running for the interval;
- resource/network exposure;
- abort/cleanup method;
- worst plausible risk;
- planned evidence paths.

Ask Terry for permission to allow this exact soak to remain running.
Do not infer approval from the fact Pass 14 was launched.

Only after explicit approval:
- record approval UTC/evidence in soak-control.json and evidence-manifest.json;
- start the canonical observer/harness;
- verify its PID/process identity, output path and first healthy heartbeat;
- prove it is observing the frozen candidate, not a substitute.

The observer must run independently of the Qwen conversation. Do not depend on
keeping one interactive model session open for 24 hours.

PHASE B — INTERVAL RULES

Run the exact authority-defined S39 scenarios for the full uninterrupted
interval.

During S39 do NOT:
- edit source;
- rebuild/reinstall;
- change candidate/package/helper/config/locks;
- upgrade/downgrade execution tooling on the soak path;
- change scenario set/media/topology except where the frozen scenario itself
  explicitly requires an authorized transition;
- restart/substitute the candidate outside the scenario contract;
- contaminate observer state;
- hide an abort or observer gap.

Allowed work during the interval is only read-only review/evidence work or
isolated post-R0 planning that cannot affect the soak host, repo tip, services,
media or network.

Any authority-defined candidate churn, unexpected restart, identity mismatch,
observer gap/contamination, invalid interruption or relevant topology/tool
change invalidates S39 and requires a new Pass 13 freeze plus full 24 hours.

PHASE C — RESUME AND ADJUDICATE

A fresh Pass 14 session may resume after the planned interval. It must:
- read the same candidate-freeze.json and soak-control.json;
- revalidate freeze_id;
- verify the actual elapsed interval from retained timestamps/heartbeats;
- verify every scheduled scenario marker;
- verify bounded CPU/memory/disk/resources;
- verify truthful state/recovery;
- verify no leak/orphan/stale journal/session;
- perform only the S39-specific cleanup/observer shutdown defined by authority;
- validate evidence manifest and redaction scan.

S39 PASS closes only S39.

Do not run S40-S44 here.
Do not perform remote synchronization/tagging here.
Do not declare R0 COMPLETE.

Exit:
A. S39_PASS_READY_FOR_PASS_15
B. S39_FAIL
C. S39_INCONCLUSIVE
D. HUMAN_GATE/BLOCKED
with exact evidence path and freeze_id.
```
