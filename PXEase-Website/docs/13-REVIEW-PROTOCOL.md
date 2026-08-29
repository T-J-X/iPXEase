# Review protocol

## Scope

This protocol applies first to every Markdown file in `PXEase-Website/`, then to implementation artifacts produced from it. A document is not considered reviewed because it was generated successfully.

## Planning-document review passes

Run the passes separately so one concern does not hide another.

### Pass 1: structure and completeness

- Every document has one purpose and a useful title.
- README links every plan document/workstream.
- No requested area is absent: modern framework, unique visual direction, scroll motion, login/account/key access, pricing, trial/download, business, latest dependencies/skills, MCPs/tools, parallel prompts, responsive/browser testing, 404/errors, heavy final audit.
- Work packets follow the required packet template and have dependencies/ownership/checks/done criteria.

### Pass 2: architecture and contract consistency

- One framework/runtime/database/auth/billing/licensing decision across all files.
- Routes, path ownership, packet IDs, waves, prices, versions, states, roles, and quality budgets agree.
- No parallel packet writes the same file in the same wave.
- Parallel-start fixtures and canonical imports comply with doc 15; no consumer duplicates an upstream source of truth.
- Source-of-truth and trust boundaries remain Paddle/Keygen/Auth/DB as defined.
- Native app work remains a deferred contract, not a hidden browser-app scope expansion.

### Pass 3: security, privacy, and product truth

- No prompt encourages exposing secrets, production writes, unsafe installers, or unverified claims.
- ASVS Level 2, object authorisation, fresh auth, webhooks, idempotency, key masking, logs, release signatures, retention, and vendor outage behaviour are covered.
- Native capability and screenshots remain evidence-gated.
- Pricing/legal language is precise and does not promise unapproved support or “uncrackable” DRM.

### Pass 4: execution/prompt quality

- Each starter prompt is copy-ready and can operate mostly unattended.
- It contains tailored product context, exact scope, owned/forbidden paths, required reading, applicable skills, tools, MCP least privilege, internet/version rules, validation, stop conditions, and handoff.
- No prompt depends on hidden conversation context.
- No prompt tells a worker to edit shared files or guess missing credentials.
- Audit prompts are read-only except their unique report file.

### Pass 5: prose and link quality

- Apply the latest Vercel writing guidelines and web-interface guidance where relevant.
- Clear UK English, active voice, concrete nouns, no AI filler, hype, repetition, or vague “seamless/revolutionary” copy.
- Markdown lint/spelling/links pass.
- Relative repository links resolve; external sources return an acceptable status or are documented as account-gated.
- Tables remain readable and code fences balanced.

### Pass 6: adversarial reader

Read as:

1. a busy owner copying a starter prompt;
2. a worker trying to determine exact authority;
3. a security reviewer looking for trust-boundary gaps;
4. an integrator looking for merge conflicts;
5. a customer looking for misleading price/feature language;
6. a mobile/assistive-technology user looking for forgotten states.

Revise material confusion; do not merely record it.

## Evidence ledger

After each review cycle, record:

- file count and SHA-256 aggregate or commit;
- lint/spelling/link/cross-reference results;
- search checks for stale terms/versions/prices/packet IDs;
- issues fixed and deliberate exceptions;
- reviewer/date.

The initial plan review can be reported in the final task handoff. Implementation adds `docs/reviews/PLAN-REVIEW-LEDGER.md` when the website repository is scaffolded.

## Implementation review sequence

Use the repeated eight-stage sequence in [Quality, responsive, and launch gates](09-QUALITY-RESPONSIVE-AND-LAUNCH-GATES.md). Specialist reviewers are read-only; W28 owns fixes and reruns affected evidence.

## Finding format

```text
Location: path:line or nearest symbol
Category: regression | security | privacy | accessibility | responsive | performance | reliability | contract | content
Severity: critical | high | medium | low
Confidence: high | medium | low
Issue:
Impact:
Evidence/reproduction:
Recommended fix:
Gate affected:
```

Do not report formatting preferences as defects. Prioritise correctness, security, privacy, accessibility, reliable commerce/licensing, compatibility, performance, and truthful user experience.

## Completion standard

- Every Markdown file receives all six relevant planning passes.
- No broken internal link, duplicate packet ID, overlapping same-wave ownership, conflicting price/version, or unresolved critical security inconsistency.
- External links are checked close to handoff.
- Starter prompts are complete enough that the owner does not need to restate the product or babysit normal implementation decisions.
