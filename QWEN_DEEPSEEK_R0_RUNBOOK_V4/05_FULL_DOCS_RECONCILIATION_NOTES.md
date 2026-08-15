# Full Docs Reconciliation Notes — V4

V4 is reconciled against the supplied `Docs.zip` and the canonical completion
plan, including the current execution-scope amendment.

## V4 corrections

### 1. The canonical catalogue is 49 named rows

The `S00–S44` wording is shorthand only. The actual catalogue has 49 independent
rows because:
- S08 is replaced by S08P/S08A/S08B;
- S14 is replaced by S14A/S14B;
- S19N is an additional mandatory row.

There is no aggregate S08 or S14 to mark complete.

### 2. Final ordering is freeze → S39 → S40–S44 → Section 19.1

The canonical Slice T requires a frozen candidate before S39, then the final
installed/fresh-clone/release/docs/cleanup audit after the soak.

V4 therefore changes the tail:
- Pass 13: pre-soak candidate qualification/freeze only;
- Pass 14: S39 only;
- Pass 15: post-soak S40–S44, remote/freeze/tag, Section 19.1.

### 3. S39 requires an explicit Human Gate

The owner must explicitly permit the 24-hour soak to remain running.
The gate is not implicit in running Pass 14.

### 4. The soak must be resumable without a 24-hour chat session

The actual observer/harness runs independently of the Qwen conversation.
Pass 14 writes a durable freeze/control record, verifies the observer, and a
fresh Pass 14 continuation session later adjudicates the exact same run.

### 5. Qwen execution identity is evidence

Every pass captures Qwen executable/version, model/provider/effort, approval
mode, sandbox state, settings that affect execution, extensions, MCPs, hooks,
and skills. A Qwen upgrade during the frozen-candidate lane invalidates any
affected reproducibility assumption unless explicitly requalified.

### 6. Auto mode removed from current-tip qualification

Pass 12 uses Auto-edit, not classifier-driven Auto. Shell commands remain
manually approved.

### 7. Remote operations are separate Human Gates

The first synchronization fetch, first push/change of push scope,
merge/integration into master, and release tag creation/push are individually
gated according to authority. Passing tests does not authorize Git publication.

### 8. Every pass has one evidence-manifest contract

All passes must emit the same machine-readable schema with source/candidate/
tooling/command/artifact/cleanup/redaction/Human-Gate information.

### 9. Physical and conditional rows remain unchanged

- S31/S32 are MUST representative physical IPv4 rows.
- S33 is conditional on exact physical-disk approval.
- S34 is conditional on S30 plus firmware approval.
- S30 closes only by qualifying the predicate or by the exact authority-
  approved fail-closed Unsupported decision when its predicate is false.

### 10. Runtime values are dynamic

Interface, address, HTTP port, installed candidate, source tip, generated
profile eligibility and test counts are revalidated every time. Historical
8080/9090/9091 or old hashes are never copied forward as current truth.
