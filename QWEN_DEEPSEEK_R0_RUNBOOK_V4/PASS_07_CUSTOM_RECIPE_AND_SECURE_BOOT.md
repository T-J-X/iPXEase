# Pass 07 — S29 Custom Recipe and Conditional S30 Secure Boot

**Model:** DeepSeek V4 Pro  
**Reasoning:** High; Max if trust-chain diagnosis becomes cross-layer  
**Approval:** Default

```text
PXEase R0 — PASS 07: S29 CUSTOM RECIPE + CONDITIONAL S30 SECURE BOOT

Follow the V4 starter prompt and evidence-manifest contract and current ExecutionScopeRecord.

First determine from the current ledger/audit whether S29 or S30 is already
authoritatively closed. Do not repeat an accepted gate without reason.

S29 is a MUST:
qualify the bounded locally trusted custom recipe/boot model required by the
canonical plan.

Prove:
- recipe trust/provenance;
- immutable activation;
- exact bounded client path;
- asset identity;
- tamper/asset-change failure;
- rollback restoring the prior generation;
- no arbitrary root-shell product model;
- no source-media mutation.

Then evaluate the S30 predicate exactly.

S30 is CONDITIONAL:
when the frozen predicate is true, qualify each required exact signed
chain/trust-store variant in OVMF, including required tamper/unsigned/wrong-key,
db-absence/dbx/SBAT negatives.

Do not treat certificate expiry alone as revocation.

When the S30 predicate is false:
do NOT mark PASS and do NOT silently skip.
Produce only the exact authority-approved fail-closed Unsupported decision that
is permitted to close the conditional row.

Retain exact chain/firmware/trust-store identities and fresh evidence.

Do not make physical firmware changes in this pass.
```
