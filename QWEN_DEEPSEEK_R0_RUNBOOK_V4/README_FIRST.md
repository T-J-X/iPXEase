# PXEase R0 — Qwen Code + DeepSeek Runbook V4

This folder is designed to live at:

```text
/Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/
```

## What changed from V3

V4 fixes the operational issues found in the V3 review:

- exact **49-row** catalogue, including S08P/S08A/S08B, S14A/S14B and S19N;
- Pass 02 depends on the **actual active Q0 Human Gate**, not stale HG-Q0-START;
- Pass 12 uses **Auto-edit**, not classifier-driven Auto;
- Pass 00 creates a **Qwen execution lock** and every later pass compares it;
- every pass records and binds **Qwen CLI/execution identity**;
- one machine-readable **evidence-manifest.json** contract for every pass/rerun;
- Pass 13 is **pre-soak frozen-candidate qualification**, not premature
  S40–S44 closure;
- Pass 14 has explicit **HG-S39-BEGIN** and a resumable independent observer;
- Pass 15 runs **S40–S44 after S39**, then separately gates remote fetch, push,
  master integration and immutable tag/freeze before Section 19.1 completion;
- fixed DeepSeek dollar figures are not treated as stable truth.

## Do I attach the Markdown files to Qwen?

No. Launch Qwen from `/Users/terry/Documents/PXE`; each launcher tells it to
read the V4 starter prompt and exact pass file directly.

## One-time operator preparation

1. Copy this folder into the repository root.
2. Review `08_QWEN_PERMISSION_PROFILE_TEMPLATE.json`. It is optional and must
   not be installed blindly.
3. Do not modify authority documents just to fit this runbook.
4. Do not upgrade Qwen during the Pass 13–15 frozen lane.
5. Use one fresh Qwen session per pass and per major Human-Gate continuation.

## Standard preflight before every pass

```bash
cd /Users/terry/Documents/PXE
which qwen
qwen --version
```

Inside Qwen, use the pass-specified model/effort and inspect current
tools/skills/permissions. Record the execution identity in the evidence
manifest and compare it to the Pass 00 execution lock.

---

## PASS 00

**File:** `PASS_00_CURRENT_STATE_RECONCILIATION.md`  
**Model:** `deepseek-v4-flash`  
**Effort:** `high`

Start:

```bash
cd /Users/terry/Documents/PXE
which qwen
qwen --version
qwen --approval-mode=default
```

Inside Qwen:

```text
/model deepseek-v4-flash
/effort high
```

Then paste this exact launcher prompt:

```text
Read these two local files in full and treat them as the instructions for this session:

1. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/00_STARTER_PROMPT.md
2. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/PASS_00_CURRENT_STATE_RECONCILIATION.md

Then execute PASS 00 exactly as specified.

Before mutable work, revalidate current authority/repository/runtime/evidence
state, compare the Qwen execution identity to the Pass 00 execution lock, and
create the required V4 evidence-manifest.json.

Do not execute later passes in this session. Do not silently weaken, skip,
reorder, reinterpret or mark complete any Human Gate, MUST gate, conditional
predicate, evidence requirement or cleanup requirement.

At meaningful checkpoints report exactly:
- COMPLETE since the previous checkpoint
- CURRENTLY RUNNING
- STILL OPEN/NEXT
- BLOCKED/HUMAN GATE
- Latest evidence path/result
```

---

## PASS 01

**File:** `PASS_01_Q0_PREFLIGHT_AND_HUMAN_GATE.md`  
**Model:** `deepseek-v4-pro`  
**Effort:** `high`

Start:

```bash
cd /Users/terry/Documents/PXE
which qwen
qwen --version
QWEN_SANDBOX=false qwen --approval-mode=default
```

Inside Qwen:

```text
/model deepseek-v4-pro
/effort high
```

Then paste this exact launcher prompt:

```text
Read these two local files in full and treat them as the instructions for this session:

1. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/00_STARTER_PROMPT.md
2. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/PASS_01_Q0_PREFLIGHT_AND_HUMAN_GATE.md

Then execute PASS 01 exactly as specified.

Before mutable work, revalidate current authority/repository/runtime/evidence
state, compare the Qwen execution identity to the Pass 00 execution lock, and
create the required V4 evidence-manifest.json.

Do not execute later passes in this session. Do not silently weaken, skip,
reorder, reinterpret or mark complete any Human Gate, MUST gate, conditional
predicate, evidence requirement or cleanup requirement.

At meaningful checkpoints report exactly:
- COMPLETE since the previous checkpoint
- CURRENTLY RUNNING
- STILL OPEN/NEXT
- BLOCKED/HUMAN GATE
- Latest evidence path/result
```

---

## PASS 02

**File:** `PASS_02_Q0_SEABIOS_PRODUCT_TRANSACTION.md`  
**Model:** `deepseek-v4-pro`  
**Effort:** `max`

Start:

```bash
cd /Users/terry/Documents/PXE
which qwen
qwen --version
QWEN_SANDBOX=false qwen --approval-mode=default
```

Inside Qwen:

```text
/model deepseek-v4-pro
/effort max
```

Then paste this exact launcher prompt:

```text
Read these two local files in full and treat them as the instructions for this session:

1. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/00_STARTER_PROMPT.md
2. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/PASS_02_Q0_SEABIOS_PRODUCT_TRANSACTION.md

Then execute PASS 02 exactly as specified.

Before mutable work, revalidate current authority/repository/runtime/evidence
state, compare the Qwen execution identity to the Pass 00 execution lock, and
create the required V4 evidence-manifest.json.

Do not execute later passes in this session. Do not silently weaken, skip,
reorder, reinterpret or mark complete any Human Gate, MUST gate, conditional
predicate, evidence requirement or cleanup requirement.

At meaningful checkpoints report exactly:
- COMPLETE since the previous checkpoint
- CURRENTLY RUNNING
- STILL OPEN/NEXT
- BLOCKED/HUMAN GATE
- Latest evidence path/result
```

---

## PASS 03

**File:** `PASS_03_Q0_UEFI_AND_Q1_LINUX_MANUAL.md`  
**Model:** `deepseek-v4-pro`  
**Effort:** `max`

Start:

```bash
cd /Users/terry/Documents/PXE
which qwen
qwen --version
QWEN_SANDBOX=false qwen --approval-mode=default
```

Inside Qwen:

```text
/model deepseek-v4-pro
/effort max
```

Then paste this exact launcher prompt:

```text
Read these two local files in full and treat them as the instructions for this session:

1. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/00_STARTER_PROMPT.md
2. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/PASS_03_Q0_UEFI_AND_Q1_LINUX_MANUAL.md

Then execute PASS 03 exactly as specified.

Before mutable work, revalidate current authority/repository/runtime/evidence
state, compare the Qwen execution identity to the Pass 00 execution lock, and
create the required V4 evidence-manifest.json.

Do not execute later passes in this session. Do not silently weaken, skip,
reorder, reinterpret or mark complete any Human Gate, MUST gate, conditional
predicate, evidence requirement or cleanup requirement.

At meaningful checkpoints report exactly:
- COMPLETE since the previous checkpoint
- CURRENTLY RUNNING
- STILL OPEN/NEXT
- BLOCKED/HUMAN GATE
- Latest evidence path/result
```

---

## PASS 04

**File:** `PASS_04_LINUX_ZERO_TOUCH_PXE_INSTALL.md`  
**Model:** `deepseek-v4-pro`  
**Effort:** `max`

Start:

```bash
cd /Users/terry/Documents/PXE
which qwen
qwen --version
QWEN_SANDBOX=false qwen --approval-mode=default
```

Inside Qwen:

```text
/model deepseek-v4-pro
/effort max
```

Then paste this exact launcher prompt:

```text
Read these two local files in full and treat them as the instructions for this session:

1. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/00_STARTER_PROMPT.md
2. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/PASS_04_LINUX_ZERO_TOUCH_PXE_INSTALL.md

Then execute PASS 04 exactly as specified.

Before mutable work, revalidate current authority/repository/runtime/evidence
state, compare the Qwen execution identity to the Pass 00 execution lock, and
create the required V4 evidence-manifest.json.

Do not execute later passes in this session. Do not silently weaken, skip,
reorder, reinterpret or mark complete any Human Gate, MUST gate, conditional
predicate, evidence requirement or cleanup requirement.

At meaningful checkpoints report exactly:
- COMPLETE since the previous checkpoint
- CURRENTLY RUNNING
- STILL OPEN/NEXT
- BLOCKED/HUMAN GATE
- Latest evidence path/result
```

---

## PASS 05

**File:** `PASS_05_WINDOWS_Q2_NETWORK_FOUNDATION.md`  
**Model:** `deepseek-v4-pro`  
**Effort:** `max`

Start:

```bash
cd /Users/terry/Documents/PXE
which qwen
qwen --version
QWEN_SANDBOX=false qwen --approval-mode=default
```

Inside Qwen:

```text
/model deepseek-v4-pro
/effort max
```

Then paste this exact launcher prompt:

```text
Read these two local files in full and treat them as the instructions for this session:

1. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/00_STARTER_PROMPT.md
2. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/PASS_05_WINDOWS_Q2_NETWORK_FOUNDATION.md

Then execute PASS 05 exactly as specified.

Before mutable work, revalidate current authority/repository/runtime/evidence
state, compare the Qwen execution identity to the Pass 00 execution lock, and
create the required V4 evidence-manifest.json.

Do not execute later passes in this session. Do not silently weaken, skip,
reorder, reinterpret or mark complete any Human Gate, MUST gate, conditional
predicate, evidence requirement or cleanup requirement.

At meaningful checkpoints report exactly:
- COMPLETE since the previous checkpoint
- CURRENTLY RUNNING
- STILL OPEN/NEXT
- BLOCKED/HUMAN GATE
- Latest evidence path/result
```

---

## PASS 06

**File:** `PASS_06_WINDOWS_ZERO_TOUCH_PXE_INSTALL.md`  
**Model:** `deepseek-v4-pro`  
**Effort:** `max`

Start:

```bash
cd /Users/terry/Documents/PXE
which qwen
qwen --version
QWEN_SANDBOX=false qwen --approval-mode=default
```

Inside Qwen:

```text
/model deepseek-v4-pro
/effort max
```

Then paste this exact launcher prompt:

```text
Read these two local files in full and treat them as the instructions for this session:

1. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/00_STARTER_PROMPT.md
2. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/PASS_06_WINDOWS_ZERO_TOUCH_PXE_INSTALL.md

Then execute PASS 06 exactly as specified.

Before mutable work, revalidate current authority/repository/runtime/evidence
state, compare the Qwen execution identity to the Pass 00 execution lock, and
create the required V4 evidence-manifest.json.

Do not execute later passes in this session. Do not silently weaken, skip,
reorder, reinterpret or mark complete any Human Gate, MUST gate, conditional
predicate, evidence requirement or cleanup requirement.

At meaningful checkpoints report exactly:
- COMPLETE since the previous checkpoint
- CURRENTLY RUNNING
- STILL OPEN/NEXT
- BLOCKED/HUMAN GATE
- Latest evidence path/result
```

---

## PASS 07

**File:** `PASS_07_CUSTOM_RECIPE_AND_SECURE_BOOT.md`  
**Model:** `deepseek-v4-pro`  
**Effort:** `high`

Start:

```bash
cd /Users/terry/Documents/PXE
which qwen
qwen --version
qwen --approval-mode=default
```

Inside Qwen:

```text
/model deepseek-v4-pro
/effort high
```

Then paste this exact launcher prompt:

```text
Read these two local files in full and treat them as the instructions for this session:

1. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/00_STARTER_PROMPT.md
2. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/PASS_07_CUSTOM_RECIPE_AND_SECURE_BOOT.md

Then execute PASS 07 exactly as specified.

Before mutable work, revalidate current authority/repository/runtime/evidence
state, compare the Qwen execution identity to the Pass 00 execution lock, and
create the required V4 evidence-manifest.json.

Do not execute later passes in this session. Do not silently weaken, skip,
reorder, reinterpret or mark complete any Human Gate, MUST gate, conditional
predicate, evidence requirement or cleanup requirement.

At meaningful checkpoints report exactly:
- COMPLETE since the previous checkpoint
- CURRENTLY RUNNING
- STILL OPEN/NEXT
- BLOCKED/HUMAN GATE
- Latest evidence path/result
```

---

## PASS 08

**File:** `PASS_08_PHYSICAL_IPV4_QUALIFICATION.md`  
**Model:** `deepseek-v4-pro`  
**Effort:** `max`

Start:

```bash
cd /Users/terry/Documents/PXE
which qwen
qwen --version
QWEN_SANDBOX=false qwen --approval-mode=default
```

Inside Qwen:

```text
/model deepseek-v4-pro
/effort max
```

Then paste this exact launcher prompt:

```text
Read these two local files in full and treat them as the instructions for this session:

1. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/00_STARTER_PROMPT.md
2. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/PASS_08_PHYSICAL_IPV4_QUALIFICATION.md

Then execute PASS 08 exactly as specified.

Before mutable work, revalidate current authority/repository/runtime/evidence
state, compare the Qwen execution identity to the Pass 00 execution lock, and
create the required V4 evidence-manifest.json.

Do not execute later passes in this session. Do not silently weaken, skip,
reorder, reinterpret or mark complete any Human Gate, MUST gate, conditional
predicate, evidence requirement or cleanup requirement.

At meaningful checkpoints report exactly:
- COMPLETE since the previous checkpoint
- CURRENTLY RUNNING
- STILL OPEN/NEXT
- BLOCKED/HUMAN GATE
- Latest evidence path/result
```

---

## PASS 09

**File:** `PASS_09_PRIVILEGED_HELPER_AND_APP_LIFECYCLE.md`  
**Model:** `deepseek-v4-pro`  
**Effort:** `max`

Start:

```bash
cd /Users/terry/Documents/PXE
which qwen
qwen --version
QWEN_SANDBOX=false qwen --approval-mode=default
```

Inside Qwen:

```text
/model deepseek-v4-pro
/effort max
```

Then paste this exact launcher prompt:

```text
Read these two local files in full and treat them as the instructions for this session:

1. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/00_STARTER_PROMPT.md
2. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/PASS_09_PRIVILEGED_HELPER_AND_APP_LIFECYCLE.md

Then execute PASS 09 exactly as specified.

Before mutable work, revalidate current authority/repository/runtime/evidence
state, compare the Qwen execution identity to the Pass 00 execution lock, and
create the required V4 evidence-manifest.json.

Do not execute later passes in this session. Do not silently weaken, skip,
reorder, reinterpret or mark complete any Human Gate, MUST gate, conditional
predicate, evidence requirement or cleanup requirement.

At meaningful checkpoints report exactly:
- COMPLETE since the previous checkpoint
- CURRENTLY RUNNING
- STILL OPEN/NEXT
- BLOCKED/HUMAN GATE
- Latest evidence path/result
```

---

## PASS 10

**File:** `PASS_10_UI_LIQUID_GLASS_ACCESSIBILITY.md`  
**Model:** `deepseek-v4-pro`  
**Effort:** `high`

Start:

```bash
cd /Users/terry/Documents/PXE
which qwen
qwen --version
qwen --approval-mode=auto-edit
```

Inside Qwen:

```text
/model deepseek-v4-pro
/effort high
```

Then paste this exact launcher prompt:

```text
Read these two local files in full and treat them as the instructions for this session:

1. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/00_STARTER_PROMPT.md
2. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/PASS_10_UI_LIQUID_GLASS_ACCESSIBILITY.md

Then execute PASS 10 exactly as specified.

Before mutable work, revalidate current authority/repository/runtime/evidence
state, compare the Qwen execution identity to the Pass 00 execution lock, and
create the required V4 evidence-manifest.json.

Do not execute later passes in this session. Do not silently weaken, skip,
reorder, reinterpret or mark complete any Human Gate, MUST gate, conditional
predicate, evidence requirement or cleanup requirement.

At meaningful checkpoints report exactly:
- COMPLETE since the previous checkpoint
- CURRENTLY RUNNING
- STILL OPEN/NEXT
- BLOCKED/HUMAN GATE
- Latest evidence path/result
```

---

## PASS 11

**File:** `PASS_11_RUNTIME_AND_PERFORMANCE.md`  
**Model:** `deepseek-v4-pro`  
**Effort:** `high`

Start:

```bash
cd /Users/terry/Documents/PXE
which qwen
qwen --version
qwen --approval-mode=default
```

Inside Qwen:

```text
/model deepseek-v4-pro
/effort high
```

Then paste this exact launcher prompt:

```text
Read these two local files in full and treat them as the instructions for this session:

1. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/00_STARTER_PROMPT.md
2. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/PASS_11_RUNTIME_AND_PERFORMANCE.md

Then execute PASS 11 exactly as specified.

Before mutable work, revalidate current authority/repository/runtime/evidence
state, compare the Qwen execution identity to the Pass 00 execution lock, and
create the required V4 evidence-manifest.json.

Do not execute later passes in this session. Do not silently weaken, skip,
reorder, reinterpret or mark complete any Human Gate, MUST gate, conditional
predicate, evidence requirement or cleanup requirement.

At meaningful checkpoints report exactly:
- COMPLETE since the previous checkpoint
- CURRENTLY RUNNING
- STILL OPEN/NEXT
- BLOCKED/HUMAN GATE
- Latest evidence path/result
```

---

## PASS 12

**File:** `PASS_12_CLEAN_CURRENT_TIP_QUALIFICATION.md`  
**Model:** `deepseek-v4-flash`  
**Effort:** `high`

Start:

```bash
cd /Users/terry/Documents/PXE
which qwen
qwen --version
qwen --approval-mode=auto-edit
```

Inside Qwen:

```text
/model deepseek-v4-flash
/effort high
```

Then paste this exact launcher prompt:

```text
Read these two local files in full and treat them as the instructions for this session:

1. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/00_STARTER_PROMPT.md
2. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/PASS_12_CLEAN_CURRENT_TIP_QUALIFICATION.md

Then execute PASS 12 exactly as specified.

Before mutable work, revalidate current authority/repository/runtime/evidence
state, compare the Qwen execution identity to the Pass 00 execution lock, and
create the required V4 evidence-manifest.json.

Do not execute later passes in this session. Do not silently weaken, skip,
reorder, reinterpret or mark complete any Human Gate, MUST gate, conditional
predicate, evidence requirement or cleanup requirement.

At meaningful checkpoints report exactly:
- COMPLETE since the previous checkpoint
- CURRENTLY RUNNING
- STILL OPEN/NEXT
- BLOCKED/HUMAN GATE
- Latest evidence path/result
```

---

## PASS 13

**File:** `PASS_13_PRE_SOAK_FROZEN_CANDIDATE_QUALIFICATION.md`  
**Model:** `deepseek-v4-pro`  
**Effort:** `max`

Start:

```bash
cd /Users/terry/Documents/PXE
which qwen
qwen --version
QWEN_SANDBOX=false qwen --approval-mode=default
```

Inside Qwen:

```text
/model deepseek-v4-pro
/effort max
```

Then paste this exact launcher prompt:

```text
Read these two local files in full and treat them as the instructions for this session:

1. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/00_STARTER_PROMPT.md
2. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/PASS_13_PRE_SOAK_FROZEN_CANDIDATE_QUALIFICATION.md

Then execute PASS 13 exactly as specified.

Before mutable work, revalidate current authority/repository/runtime/evidence
state, compare the Qwen execution identity to the Pass 00 execution lock, and
create the required V4 evidence-manifest.json.

Do not execute later passes in this session. Do not silently weaken, skip,
reorder, reinterpret or mark complete any Human Gate, MUST gate, conditional
predicate, evidence requirement or cleanup requirement.

At meaningful checkpoints report exactly:
- COMPLETE since the previous checkpoint
- CURRENTLY RUNNING
- STILL OPEN/NEXT
- BLOCKED/HUMAN GATE
- Latest evidence path/result
```

---

## PASS 14

**File:** `PASS_14_S39_FROZEN_SOAK.md`  
**Model:** `deepseek-v4-flash`  
**Effort:** `high`

Start:

```bash
cd /Users/terry/Documents/PXE
which qwen
qwen --version
qwen --approval-mode=default
```

Inside Qwen:

```text
/model deepseek-v4-flash
/effort high
```

Then paste this exact launcher prompt:

```text
Read these two local files in full and treat them as the instructions for this session:

1. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/00_STARTER_PROMPT.md
2. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/PASS_14_S39_FROZEN_SOAK.md

Then execute PASS 14 exactly as specified.

Before mutable work, revalidate current authority/repository/runtime/evidence
state, compare the Qwen execution identity to the Pass 00 execution lock, and
create the required V4 evidence-manifest.json.

Do not execute later passes in this session. Do not silently weaken, skip,
reorder, reinterpret or mark complete any Human Gate, MUST gate, conditional
predicate, evidence requirement or cleanup requirement.

At meaningful checkpoints report exactly:
- COMPLETE since the previous checkpoint
- CURRENTLY RUNNING
- STILL OPEN/NEXT
- BLOCKED/HUMAN GATE
- Latest evidence path/result
```

---

## PASS 15

**File:** `PASS_15_POST_SOAK_FINAL_AUDIT_AND_FREEZE.md`  
**Model:** `deepseek-v4-pro`  
**Effort:** `max`

Start:

```bash
cd /Users/terry/Documents/PXE
which qwen
qwen --version
QWEN_SANDBOX=false qwen --approval-mode=default
```

Inside Qwen:

```text
/model deepseek-v4-pro
/effort max
```

Then paste this exact launcher prompt:

```text
Read these two local files in full and treat them as the instructions for this session:

1. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/00_STARTER_PROMPT.md
2. /Users/terry/Documents/PXE/QWEN_DEEPSEEK_R0_RUNBOOK_V4/PASS_15_POST_SOAK_FINAL_AUDIT_AND_FREEZE.md

Then execute PASS 15 exactly as specified.

Before mutable work, revalidate current authority/repository/runtime/evidence
state, compare the Qwen execution identity to the Pass 00 execution lock, and
create the required V4 evidence-manifest.json.

Do not execute later passes in this session. Do not silently weaken, skip,
reorder, reinterpret or mark complete any Human Gate, MUST gate, conditional
predicate, evidence requirement or cleanup requirement.

At meaningful checkpoints report exactly:
- COMPLETE since the previous checkpoint
- CURRENTLY RUNNING
- STILL OPEN/NEXT
- BLOCKED/HUMAN GATE
- Latest evidence path/result
```

---

## Final-lane invariant

Do not alter this order:

```text
Pass 12 clean current tip
  -> Pass 13 frozen candidate
  -> HG-S39-BEGIN
  -> Pass 14 S39 24-hour soak
  -> Pass 15 S40-S44
  -> HG remote fetch
  -> HG push if needed
  -> HG integrate/master if needed
  -> S41 fresh clone of synchronized commit
  -> complete 49-row + Section 19.1 pre-tag check
  -> HG tag/freeze
  -> final Section 19.1
  -> R0 COMPLETE or R0 STILL OPEN
```

Passing S39 alone is never R0 completion. Passing the source test suite alone
is never R0 completion. A non-executed conditional is never PASS.

## Upstream tooling notes used when producing V4

As checked on 2026-08-15, Qwen Code documents `plan`, `default`, `auto-edit`,
`auto` and `yolo` approval modes; Auto uses an LLM classifier while Auto-edit
keeps shell commands behind confirmation. Qwen also documents `qwen --version`
and fine-grained `permissions.allow/ask/deny`. DeepSeek documents the
`deepseek-v4-flash` and `deepseek-v4-pro` model IDs, with Pro supporting high/
max effort.

These tools evolve. Pass 00 pins the actually validated local execution
environment instead of assuming a future CLI behaves identically.
